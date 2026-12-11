import 'dart:async';

import 'package:flutter/material.dart';

import '../data/app_settings_store.dart';
import '../data/notification_service.dart';
import '../data/platform_bridge.dart';
import '../data/remote_task_datasource.dart';
import '../domain/task.dart';
import '../domain/task_use_cases.dart';
import 'l10n.dart';

enum SyncState {
  idle,
  syncing,
  synced,
  offline,
  error,
}

class TaskController extends ChangeNotifier {
  TaskController({
    required TaskUseCases useCases,
    required AppSettingsStore settingsStore,
    required NotificationService notificationService,
    ReminderBannerCallback? onWebReminder,
  })  : _useCases = useCases,
        _settingsStore = settingsStore,
        _notifications = notificationService,
        _onWebReminder = onWebReminder;

  final TaskUseCases _useCases;
  final AppSettingsStore _settingsStore;
  final NotificationService _notifications;
  final ReminderBannerCallback? _onWebReminder;

  AppSettings _settings = const AppSettings();
  TaskScope _scope = TaskScope.today;
  List<TaskItem> _tasks = const [];
  bool _isLoading = true;
  bool _isSyncing = false;
  bool _syncQueuedWhileBusy = false;
  int _mutationEpoch = 0;
  SyncState _syncState = SyncState.idle;
  int _pendingSyncCount = 0;
  String? _lastSyncedAt;
  String? _statusMessage;

  Timer? _autoSyncDebounce;
  Timer? _retrySyncTimer;
  Timer? _periodicSyncTimer;
  int _retryAttempt = 0;
  VoidCallbackFn? _removeOnlineListener;
  bool _disposed = false;

  AppSettings get settings => _settings;
  AppStrings get strings => AppStrings(_settings.localeCode);
  TaskScope get scope => _scope;
  List<TaskItem> get tasks => _tasks;
  bool get isLoading => _isLoading;
  bool get isSyncing => _isSyncing;
  SyncState get syncState => _syncState;
  int get pendingSyncCount => _pendingSyncCount;
  String? get lastSyncedAt => _lastSyncedAt;
  String? get statusMessage => _statusMessage;

  bool get hasCompletedTasks => _tasks.any((t) => t.isDone);

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  int _compareTasksForScope(TaskItem a, TaskItem b) {
    if (_scope == TaskScope.upcoming) {
      final dateCmp = a.dueDate.compareTo(b.dueDate);
      if (dateCmp != 0) return dateCmp;
    }
    if (a.isDone != b.isDone) return a.isDone ? 1 : -1;
    if (a.isStarred != b.isStarred) return a.isStarred ? -1 : 1;
    final orderCmp = a.sortOrder.compareTo(b.sortOrder);
    if (orderCmp != 0) return orderCmp;
    return a.createdAt.compareTo(b.createdAt);
  }

  Future<void> initialize() async {
    _isLoading = true;
    _safeNotify();

    _settings = await _settingsStore.load();
    _removeOnlineListener ??= registerOnlineListener(() {
      if (_settings.hasSyncConfigured) {
        syncNow(silent: true);
      }
    });

    try {
      await _notifications.initialize(
        _handleNotificationAction,
        onWebReminder: _onWebReminder,
      );
    } catch (_) {}

    await refresh(showLoader: false);
    _isLoading = false;
    _safeNotify();

    if (_settings.hasSyncConfigured) {
      final storedLastSync = await _useCases.getLastSyncAt();
      if (storedLastSync.isNotEmpty) {
        _lastSyncedAt = storedLastSync;
        _syncState = _pendingSyncCount > 0 ? SyncState.offline : SyncState.synced;
        _safeNotify();
      }
      _ensurePeriodicSyncTimer();
      unawaited(syncNow(silent: true));
    }
  }

  void _ensurePeriodicSyncTimer() {
    if (_periodicSyncTimer != null || !_settings.hasSyncConfigured) return;
    _periodicSyncTimer = Timer.periodic(
      const Duration(seconds: 60),
      (_) {
        if (_settings.hasSyncConfigured && !_isSyncing) {
          syncNow(silent: true);
        }
      },
    );
  }

  void _stopSyncTimers() {
    _autoSyncDebounce?.cancel();
    _autoSyncDebounce = null;
    _retrySyncTimer?.cancel();
    _retrySyncTimer = null;
    _periodicSyncTimer?.cancel();
    _periodicSyncTimer = null;
    _retryAttempt = 0;
  }

  Future<void> onAppResumed() async {
    if (_disposed) return;
    await refresh(showLoader: false);
    if (_settings.hasSyncConfigured) {
      await syncNow(silent: true);
    }
  }

  Future<void> _handleNotificationAction(
    String taskId,
    String? actionId,
  ) async {
    final task = await _useCases.getTaskById(taskId);
    if (task == null) return;

    if (actionId == NotificationService.actionDone) {
      if (!task.isDone) {
        await toggleDone(task);
      }
    } else if (actionId == NotificationService.actionSnooze10) {
      final snoozedAt = DateTime.now()
          .add(const Duration(minutes: 10))
          .toUtc()
          .toIso8601String();
      _mutationEpoch++;
      final updated = await _useCases.updateTask(
        task,
        reminderAt: snoozedAt,
        reminderFired: false,
      );
      await _syncReminderForTask(updated);
      await refresh(showLoader: false);
      _scheduleAutoSync();
    }
  }

  Future<void> setScope(TaskScope nextScope) async {
    if (_scope == nextScope) return;
    _scope = nextScope;
    await refresh(showLoader: false);
  }

  Future<void> refresh({bool showLoader = false}) async {
    if (showLoader) {
      _isLoading = true;
      _safeNotify();
    }
    try {
      _tasks = await _useCases.loadTasks(_scope);
      _pendingSyncCount = await _useCases.getPendingSyncCount();
      if (_settings.remindersEnabled) {
        await _syncAllReminders(_tasks);
      }
    } finally {
      _isLoading = false;
      _safeNotify();
    }
  }

  Future<void> addTask({
    required String title,
    String? dueDate,
    bool isStarred = false,
    RepeatRule repeatRule = RepeatRule.none,
    String? reminderAt,
  }) async {
    _mutationEpoch++;
    final created = await _useCases.createTask(
      title: title,
      dueDate: dueDate,
      isStarred: isStarred,
      repeatRule: repeatRule,
      reminderAt: reminderAt,
    );
    await _syncReminderForTask(created);
    await refresh(showLoader: false);
    _scheduleAutoSync();
  }

  Future<void> editTask(
    TaskItem existing, {
    String? title,
    bool? isStarred,
    String? dueDate,
    RepeatRule? repeatRule,
    String? reminderAt,
    bool clearReminder = false,
  }) async {
    _mutationEpoch++;
    final updated = await _useCases.updateTask(
      existing,
      title: title,
      isStarred: isStarred,
      dueDate: dueDate,
      repeatRule: repeatRule,
      reminderAt: reminderAt,
      clearReminder: clearReminder,
    );
    await _syncReminderForTask(updated);
    await refresh(showLoader: false);
    _scheduleAutoSync();
  }

  Future<void> toggleStar(TaskItem task) async {
    await editTask(task, isStarred: !task.isStarred);
  }

  Future<void> toggleDone(TaskItem task) async {
    _mutationEpoch++;
    final optimisticList = _tasks.map((t) {
      if (t.id == task.id) {
        return t.copyWith(isDone: !t.isDone);
      }
      return t;
    }).toList()
      ..sort(_compareTasksForScope);
    _tasks = optimisticList;
    _safeNotify();

    final result = await _useCases.toggleTask(task);
    await _syncReminderForTask(result.task);
    if (result.spawnedTask != null) {
      await _syncReminderForTask(result.spawnedTask!);
    }
    await refresh(showLoader: false);
    _scheduleAutoSync();
  }

  Future<void> deleteTask(TaskItem task) async {
    _mutationEpoch++;
    _tasks = _tasks.where((t) => t.id != task.id).toList();
    _safeNotify();

    await _useCases.deleteTask(task.id);
    await _safeCancelReminder(task.id);
    await refresh(showLoader: false);
    _scheduleAutoSync();
  }

  Future<void> restoreTask(String id) async {
    _mutationEpoch++;
    final restored = await _useCases.restoreTask(id);
    if (restored != null) {
      await _syncReminderForTask(restored);
    }
    await refresh(showLoader: false);
    _scheduleAutoSync();
  }

  /// Reorders tasks strictly within the dragged task's (isDone, isStarred) group
  /// so items never cross priority/completion sections and snap back.
  Future<void> reorderTasks(int oldIndex, int newIndex) async {
    if (_scope != TaskScope.today) return;
    if (oldIndex < 0 || oldIndex >= _tasks.length) return;

    final dragged = _tasks[oldIndex];
    if (dragged.isDone) return;

    var groupStart = oldIndex;
    while (groupStart > 0 &&
        !_tasks[groupStart - 1].isDone &&
        _tasks[groupStart - 1].isStarred == dragged.isStarred) {
      groupStart--;
    }

    var groupEnd = oldIndex;
    while (groupEnd + 1 < _tasks.length &&
        !_tasks[groupEnd + 1].isDone &&
        _tasks[groupEnd + 1].isStarred == dragged.isStarred) {
      groupEnd++;
    }

    var targetIndex = newIndex > oldIndex ? newIndex - 1 : newIndex;
    targetIndex = targetIndex.clamp(groupStart, groupEnd);
    if (targetIndex == oldIndex) return;

    _mutationEpoch++;
    final list = List<TaskItem>.from(_tasks);
    final item = list.removeAt(oldIndex);
    list.insert(targetIndex, item);

    _tasks = list;
    _safeNotify();

    await _useCases.reorderTasks(list.map((t) => t.id).toList());
    await refresh(showLoader: false);
    _scheduleAutoSync();
  }

  Future<void> clearCompleted() async {
    _mutationEpoch++;
    final completedIds = _tasks.where((t) => t.isDone).map((t) => t.id).toList();
    _tasks = _tasks.where((t) => !t.isDone).toList();
    _safeNotify();

    final dueDate =
        _scope == TaskScope.today ? _useCases.todayDateStr() : null;
    for (final id in completedIds) {
      await _safeCancelReminder(id);
    }
    await _useCases.clearCompleted(dueDate: dueDate);
    await refresh(showLoader: false);
    _scheduleAutoSync();
  }

  Future<void> updateSettings(AppSettings next) async {
    final remindersChanged =
        next.remindersEnabled != _settings.remindersEnabled;
    final syncChanged = next.syncBaseUrl != _settings.syncBaseUrl ||
        next.syncApiToken != _settings.syncApiToken;

    _settings = next;
    await _settingsStore.save(next);
    _safeNotify();

    if (remindersChanged) {
      if (!next.remindersEnabled) {
        try {
          await _notifications.cancelAll();
        } catch (_) {}
      } else {
        await _notifications.prepareUserGestureForReminders();
        await _syncAllReminders(_tasks);
      }
    }

    if (syncChanged) {
      if (next.hasSyncConfigured) {
        _ensurePeriodicSyncTimer();
        await syncNow(silent: false);
      } else {
        _stopSyncTimers();
        _syncState = SyncState.idle;
        _statusMessage = null;
        _safeNotify();
      }
    }
  }

  void _scheduleAutoSync() {
    if (_disposed || !_settings.hasSyncConfigured) return;
    _autoSyncDebounce?.cancel();
    _autoSyncDebounce = Timer(const Duration(milliseconds: 600), () {
      if (!_disposed && _settings.hasSyncConfigured) {
        syncNow(silent: true);
      }
    });
  }

  void _scheduleRetrySync() {
    if (_disposed || !_settings.hasSyncConfigured) return;
    _retrySyncTimer?.cancel();
    const backoffSeconds = [5, 15, 30, 60];
    final idx = _retryAttempt < backoffSeconds.length
        ? _retryAttempt
        : backoffSeconds.length - 1;
    final delay = Duration(seconds: backoffSeconds[idx]);
    _retryAttempt++;

    _retrySyncTimer = Timer(delay, () {
      if (!_disposed && _settings.hasSyncConfigured && !_isSyncing) {
        syncNow(silent: true);
      }
    });
  }

  Future<void> syncNow({bool silent = false}) async {
    if (_disposed) return;
    if (_isSyncing) {
      _syncQueuedWhileBusy = true;
      return;
    }

    if (!_settings.hasSyncConfigured) {
      if (!silent) {
        _syncState = SyncState.error;
        _statusMessage = strings.syncUrlRequired;
        _safeNotify();
      }
      return;
    }

    final startEpoch = _mutationEpoch;
    _isSyncing = true;
    _syncState = SyncState.syncing;
    if (!silent) {
      _statusMessage = strings.syncInProgress;
    }
    _safeNotify();

    try {
      final summary = await _useCases.syncWithServer(
        baseUrl: _settings.syncBaseUrl,
        apiToken: _settings.syncApiToken,
      );
      _retryAttempt = 0;
      _retrySyncTimer?.cancel();
      _retrySyncTimer = null;
      _syncState = SyncState.synced;
      _lastSyncedAt = summary.syncedAt;
      _statusMessage = strings.syncDone;
      if (_mutationEpoch == startEpoch) {
        await refresh(showLoader: false);
      } else {
        _syncQueuedWhileBusy = true;
      }
    } on RemoteSyncException catch (err) {
      if (err.isAuthError) {
        _syncState = SyncState.error;
        _statusMessage = strings.syncAuthError;
      } else if ((err.statusCode ?? 0) >= 400 && (err.statusCode ?? 0) < 500) {
        _syncState = SyncState.error;
        _statusMessage = strings.syncErrorGeneric;
      } else {
        _syncState = SyncState.offline;
        _statusMessage = strings.syncOfflineQueued;
        _scheduleRetrySync();
      }
      _pendingSyncCount = await _useCases.getPendingSyncCount();
    } catch (_) {
      _syncState = SyncState.offline;
      _statusMessage = strings.syncOfflineQueued;
      _pendingSyncCount = await _useCases.getPendingSyncCount();
      _scheduleRetrySync();
    } finally {
      _isSyncing = false;
      _safeNotify();
      if (_syncQueuedWhileBusy && !_disposed && _settings.hasSyncConfigured) {
        _syncQueuedWhileBusy = false;
        unawaited(syncNow(silent: true));
      } else {
        _syncQueuedWhileBusy = false;
      }
    }
  }

  Future<void> sendTestNotification() async {
    await _notifications.showTestNotification(
      title: strings.testNotificationTitle,
      body: strings.testNotificationBody,
      doneLabel: strings.notifDone,
      snoozeLabel: strings.notifSnooze,
    );
  }

  Future<bool> hasExactAlarmPermission() {
    return _notifications.hasExactAlarmPermission();
  }

  Future<void> requestExactAlarmSettings() {
    return _notifications.requestExactAlarmSettings();
  }

  Future<void> _syncReminderForTask(TaskItem task) async {
    if (!_settings.remindersEnabled) return;
    try {
      await _notifications.scheduleTaskReminder(
        task,
        doneLabel: strings.notifDone,
        snoozeLabel: strings.notifSnooze,
      );
    } catch (_) {}
  }

  Future<void> _syncAllReminders(List<TaskItem> taskList) async {
    if (!_settings.remindersEnabled) return;
    try {
      await _notifications.syncAllReminders(
        taskList,
        doneLabel: strings.notifDone,
        snoozeLabel: strings.notifSnooze,
      );
    } catch (_) {}
  }

  Future<void> _safeCancelReminder(String taskId) async {
    try {
      await _notifications.cancelTaskReminder(taskId);
    } catch (_) {}
  }

  @override
  void dispose() {
    _disposed = true;
    _stopSyncTimers();
    _notifications.disposeTimers();
    _removeOnlineListener?.call();
    _removeOnlineListener = null;
    super.dispose();
  }
}
