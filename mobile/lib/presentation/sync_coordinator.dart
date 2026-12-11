import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/platform_bridge.dart';
import '../data/remote_task_datasource.dart';
import '../domain/task_use_cases.dart';
import 'l10n.dart';

enum SyncState {
  idle,
  syncing,
  synced,
  offline,
  error,
}

/// Manages debounced background sync, offline retry backoff, periodic polling,
/// and browser online reconnection independently of UI task list state.
class SyncCoordinator {
  SyncCoordinator({
    required TaskUseCases useCases,
    required String Function() baseUrlProvider,
    required String? Function() authTokenProvider,
    required AppStrings Function() stringsProvider,
    required Future<void> Function() onRemoteDataPulled,
    required Future<void> Function() onUnauthorized,
    required VoidCallback onStateChanged,
  })  : _useCases = useCases,
        _baseUrlProvider = baseUrlProvider,
        _authTokenProvider = authTokenProvider,
        _stringsProvider = stringsProvider,
        _onRemoteDataPulled = onRemoteDataPulled,
        _onUnauthorized = onUnauthorized,
        _onStateChanged = onStateChanged;

  final TaskUseCases _useCases;
  final String Function() _baseUrlProvider;
  final String? Function() _authTokenProvider;
  final AppStrings Function() _stringsProvider;
  final Future<void> Function() _onRemoteDataPulled;
  final Future<void> Function() _onUnauthorized;
  final VoidCallback _onStateChanged;

  bool _isSyncing = false;
  bool _syncQueuedWhileBusy = false;
  int _mutationEpoch = 0;
  SyncState _state = SyncState.idle;
  int _pendingCount = 0;
  String? _lastSyncedAt;
  String? _statusMessage;

  Timer? _autoSyncDebounce;
  Timer? _retryTimer;
  Timer? _periodicTimer;
  int _retryAttempt = 0;
  VoidCallbackFn? _removeOnlineListener;
  bool _disposed = false;

  bool get isSyncing => _isSyncing;
  SyncState get state => _state;
  int get pendingCount => _pendingCount;
  String? get lastSyncedAt => _lastSyncedAt;
  String? get statusMessage => _statusMessage;

  bool get _hasAuthToken {
    final token = _authTokenProvider();
    return token != null && token.isNotEmpty;
  }

  void recordLocalMutation() {
    _mutationEpoch++;
  }

  Future<void> refreshPendingCount() async {
    _pendingCount = await _useCases.getPendingSyncCount();
  }

  Future<void> start() async {
    if (_disposed || !_hasAuthToken) return;

    _removeOnlineListener ??= registerOnlineListener(() {
      if (_hasAuthToken) {
        unawaited(syncNow());
      }
    });

    final storedLastSync = await _useCases.getLastSyncAt();
    if (_disposed || !_hasAuthToken) return;
    if (storedLastSync.isNotEmpty) {
      _lastSyncedAt = storedLastSync;
      _state = _pendingCount > 0 ? SyncState.offline : SyncState.synced;
      _notify();
    }

    _ensurePeriodicTimer();
    unawaited(syncNow());
  }

  void stop() {
    _autoSyncDebounce?.cancel();
    _autoSyncDebounce = null;
    _retryTimer?.cancel();
    _retryTimer = null;
    _periodicTimer?.cancel();
    _periodicTimer = null;
    _syncQueuedWhileBusy = false;
    _retryAttempt = 0;
    _pendingCount = 0;
    _lastSyncedAt = null;
    _statusMessage = null;
    _state = SyncState.idle;
  }

  void scheduleAutoSync() {
    if (_disposed || !_hasAuthToken) return;
    _autoSyncDebounce?.cancel();
    _autoSyncDebounce = Timer(const Duration(milliseconds: 600), () {
      if (!_disposed && _hasAuthToken) {
        unawaited(syncNow());
      }
    });
  }

  Future<void> syncNow() async {
    if (_disposed || !_hasAuthToken) return;
    if (_isSyncing) {
      _syncQueuedWhileBusy = true;
      return;
    }

    final token = _authTokenProvider();
    if (token == null || token.isEmpty) return;

    final startEpoch = _mutationEpoch;
    final strings = _stringsProvider();
    _isSyncing = true;
    _state = SyncState.syncing;
    _statusMessage = strings.syncInProgress;
    _notify();

    try {
      final summary = await _useCases.syncWithServer(
        baseUrl: _baseUrlProvider(),
        authToken: token,
      );
      _retryAttempt = 0;
      _retryTimer?.cancel();
      _retryTimer = null;
      _state = SyncState.synced;
      _lastSyncedAt = summary.syncedAt;
      _statusMessage = strings.syncDone;

      if (_mutationEpoch == startEpoch) {
        await _onRemoteDataPulled();
      } else {
        _syncQueuedWhileBusy = true;
      }
    } on RemoteNetworkException {
      await _markOffline(strings.syncOfflineQueued);
    } on RemoteSyncException catch (err) {
      await _handleHttpSyncError(err, strings);
    } catch (err, stack) {
      debugPrint('Unexpected sync error: $err\n$stack');
      _state = SyncState.error;
      _statusMessage = strings.syncErrorGeneric;
      _pendingCount = await _useCases.getPendingSyncCount();
    } finally {
      _isSyncing = false;
      _notify();
      if (_syncQueuedWhileBusy && !_disposed && _hasAuthToken) {
        _syncQueuedWhileBusy = false;
        unawaited(syncNow());
      } else {
        _syncQueuedWhileBusy = false;
      }
    }
  }

  Future<void> _handleHttpSyncError(
    RemoteSyncException err,
    AppStrings strings,
  ) async {
    if (err.isAuthError) {
      _syncQueuedWhileBusy = false;
      await _onUnauthorized();
      return;
    }
    if ((err.statusCode ?? 0) >= 500) {
      await _markOffline(strings.syncOfflineQueued);
      return;
    }
    _state = SyncState.error;
    _statusMessage = strings.syncErrorGeneric;
    _pendingCount = await _useCases.getPendingSyncCount();
  }

  Future<void> _markOffline(String message) async {
    _state = SyncState.offline;
    _statusMessage = message;
    _pendingCount = await _useCases.getPendingSyncCount();
    _scheduleRetry();
  }

  void _ensurePeriodicTimer() {
    if (_disposed || _periodicTimer != null) return;
    _periodicTimer = Timer.periodic(
      const Duration(seconds: 60),
      (_) {
        if (!_disposed && !_isSyncing && _hasAuthToken) {
          unawaited(syncNow());
        }
      },
    );
  }

  void _scheduleRetry() {
    if (_disposed || !_hasAuthToken) return;
    _retryTimer?.cancel();
    const backoffSeconds = [5, 15, 30, 60];
    final idx = _retryAttempt < backoffSeconds.length
        ? _retryAttempt
        : backoffSeconds.length - 1;
    _retryAttempt++;

    _retryTimer = Timer(Duration(seconds: backoffSeconds[idx]), () {
      if (!_disposed && !_isSyncing && _hasAuthToken) {
        unawaited(syncNow());
      }
    });
  }

  void _notify() {
    if (!_disposed) {
      _onStateChanged();
    }
  }

  void dispose() {
    _disposed = true;
    stop();
    _removeOnlineListener?.call();
    _removeOnlineListener = null;
  }
}
