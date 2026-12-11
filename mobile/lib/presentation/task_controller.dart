import 'dart:async';

import 'package:flutter/material.dart';

import '../data/app_settings_store.dart';
import '../data/notification_service.dart';
import '../data/remote_task_datasource.dart';
import '../data/voice_input_service.dart';
import '../domain/task.dart';
import '../domain/task_repository.dart';
import '../domain/task_use_cases.dart';
import 'l10n.dart';
import 'sync_coordinator.dart';

export 'sync_coordinator.dart' show SyncState;

class TaskController extends ChangeNotifier {
  TaskController({
    required TaskUseCases useCases,
    required AppSettingsStore settingsStore,
    required NotificationService notificationService,
    VoiceInputService? voiceInputService,
    ReminderBannerCallback? onReminderBanner,
  })  : _useCases = useCases,
        _settingsStore = settingsStore,
        _notifications = notificationService,
        _voiceInput = voiceInputService ?? VoiceInputService(),
        _onReminderBanner = onReminderBanner {
    _sync = SyncCoordinator(
      useCases: _useCases,
      baseUrlProvider: () => _settings.syncBaseUrl,
      authTokenProvider: () => _settings.authSession?.token,
      stringsProvider: () => strings,
      onRemoteDataPulled: reloadTasks,
      onUnauthorized: _handleSessionExpired,
      onStateChanged: _safeNotify,
    );
  }

  final TaskUseCases _useCases;
  final AppSettingsStore _settingsStore;
  final NotificationService _notifications;
  final VoiceInputService _voiceInput;
  final ReminderBannerCallback? _onReminderBanner;
  late final SyncCoordinator _sync;

  VoiceInputService get voiceInput => _voiceInput;

  AppSettings _settings = const AppSettings();
  TaskScope _scope = TaskScope.today;
  List<TaskItem> _tasks = const [];
  bool _isLoading = true;
  bool _isAuthBusy = false;
  String? _authErrorMessage;
  bool _canScheduleExactAlarms = true;
  bool _disposed = false;

  AppSettings get settings => _settings;
  AppStrings get strings => AppStrings(_settings.localeCode);
  TaskScope get scope => _scope;
  List<TaskItem> get tasks => _tasks;
  bool get isLoading => _isLoading;
  bool get isAuthenticated => _settings.isAuthenticated;
  String? get currentUsername => _settings.authSession?.username;
  bool get isAuthBusy => _isAuthBusy;
  String? get authErrorMessage => _authErrorMessage;
  bool get isSyncing => _sync.isSyncing;
  SyncState get syncState => _sync.state;
  int get pendingSyncCount => _sync.pendingCount;
  String? get lastSyncedAt => _sync.lastSyncedAt;
  String? get statusMessage => _sync.statusMessage;
  bool get canScheduleExactAlarms => _canScheduleExactAlarms;
  String get webNotificationPermission =>
      _notifications.webNotificationPermission;
  String get todayDate => _useCases.todayDateStr();

  bool get hasCompletedTasks => _tasks.any((t) => t.isDone);

  ReminderContentConfig get _reminderContent => ReminderContentConfig(
        doneLabel: strings.notifDone,
        snoozeLabel: strings.notifSnooze,
        formatBody: strings.reminderBody,
      );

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
    await _notifications.initialize(
      _handleNotificationAction,
      onReminderBanner: _onReminderBanner,
      onReminderFired: _markReminderFired,
    );
    _canScheduleExactAlarms = await _notifications.hasExactAlarmPermission();

    if (isAuthenticated) {
      await reloadTasks();
      _isLoading = false;
      _safeNotify();
      await _sync.start();
    } else {
      _tasks = const [];
      _isLoading = false;
      _safeNotify();
    }
  }

  Future<void> onAppResumed() async {
    if (_disposed || !isAuthenticated) return;
    _canScheduleExactAlarms = await _notifications.hasExactAlarmPermission();
    await reloadTasks();
    await _sync.syncNow();
  }

  void clearAuthError() {
    if (_authErrorMessage != null) {
      _authErrorMessage = null;
      _safeNotify();
    }
  }

  Future<bool> login({
    required String username,
    required String password,
  }) {
    return _authenticate(
      () => _useCases.loginAccount(
        baseUrl: _settings.syncBaseUrl,
        username: username.trim(),
        password: password,
      ),
    );
  }

  Future<bool> register({
    required String username,
    required String password,
  }) {
    return _authenticate(
      () => _useCases.registerAccount(
        baseUrl: _settings.syncBaseUrl,
        username: username.trim(),
        password: password,
      ),
    );
  }

  Future<bool> _authenticate(Future<AuthSession> Function() request) async {
    if (_disposed || _isAuthBusy) return false;
    _isAuthBusy = true;
    _authErrorMessage = null;
    _safeNotify();

    try {
      final session = await request();
      if (_disposed) return false;

      if (_settings.lastOwnerUserId != session.userId) {
        await _notifications.cancelAll();
        await _useCases.clearAllLocalData();
      }

      _settings = _settings.copyWith(
        authSession: session,
        lastOwnerUserId: session.userId,
      );
      await _settingsStore.save(_settings);

      await reloadTasks();
      _isAuthBusy = false;
      _safeNotify();
      await _sync.start();
      return true;
    } on RemoteNetworkException {
      _authErrorMessage = strings.authNetworkError;
    } on RemoteSyncException catch (err) {
      if (err.code == 'USERNAME_TAKEN') {
        _authErrorMessage = strings.usernameTakenError;
      } else if (err.statusCode == 401) {
        _authErrorMessage = strings.invalidCredentialsError;
      } else if (err.code == 'VALIDATION_ERROR') {
        _authErrorMessage = err.message;
      } else {
        _authErrorMessage = strings.authGenericError;
      }
    } on FormatException catch (err) {
      debugPrint('Malformed auth response: $err');
      _authErrorMessage = strings.authGenericError;
    }

    _isAuthBusy = false;
    _safeNotify();
    return false;
  }

  Future<void> logout() async {
    if (_disposed) return;
    final token = _settings.authSession?.token;
    _sync.stop();

    if (token != null && token.isNotEmpty) {
      try {
        await _useCases.logoutAccount(
          baseUrl: _settings.syncBaseUrl,
          authToken: token,
        );
      } on RemoteNetworkException catch (err) {
        debugPrint('Offline during logout: $err');
      } on RemoteSyncException catch (err) {
        debugPrint('Remote logout skipped: $err');
      }
    }

    await _notifications.cancelAll();
    await _useCases.clearAllLocalData();

    _settings = _settings.copyWith(
      clearAuthSession: true,
      clearLastOwnerUserId: true,
    );
    await _settingsStore.save(_settings);
    _tasks = const [];
    _authErrorMessage = null;
    _safeNotify();
  }

  Future<void> _handleSessionExpired() async {
    if (_disposed || !isAuthenticated) return;
    _sync.stop();
    _settings = _settings.copyWith(clearAuthSession: true);
    await _settingsStore.save(_settings);
    _authErrorMessage = strings.sessionExpiredError;
    _safeNotify();
  }

  Future<void> _markReminderFired(String taskId) async {
    if (!isAuthenticated) return;
    final task = await _useCases.getTaskById(taskId);
    if (task == null || task.reminderFired) return;

    _sync.recordLocalMutation();
    await _useCases.updateTask(task, reminderFired: true);
    await reloadTasks();
    _sync.scheduleAutoSync();
  }

  Future<void> _handleNotificationAction(
    String taskId,
    String? actionId,
  ) async {
    if (!isAuthenticated) return;
    final task = await _useCases.getTaskById(taskId);
    if (task == null) return;

    if (actionId == NotificationService.actionDone) {
      if (!task.isDone) {
        await toggleDone(task);
      }
      return;
    }

    if (actionId == NotificationService.actionSnooze10) {
      final snoozedAt = DateTime.now()
          .add(const Duration(minutes: 10))
          .toUtc()
          .toIso8601String();
      await editTask(task, reminderAt: snoozedAt);
    }
  }

  Future<void> setScope(TaskScope nextScope) async {
    if (_scope == nextScope) return;
    _scope = nextScope;
    await reloadTasks();
  }

  Future<void> reloadTasks() async {
    if (!isAuthenticated) {
      _tasks = const [];
      _isLoading = false;
      _safeNotify();
      return;
    }
    _tasks = await _useCases.loadTasks(_scope);
    if (_disposed) return;
    await _sync.refreshPendingCount();
    if (_disposed) return;
    if (_settings.remindersEnabled) {
      await _notifications.syncAllReminders(_tasks, _reminderContent);
    }
    _isLoading = false;
    _safeNotify();
  }

  Future<void> addTask({
    required String title,
    String? dueDate,
    bool isStarred = false,
    RepeatRule repeatRule = RepeatRule.none,
    String? reminderAt,
  }) async {
    _sync.recordLocalMutation();
    final created = await _useCases.createTask(
      title: title,
      dueDate: dueDate,
      isStarred: isStarred,
      repeatRule: repeatRule,
      reminderAt: reminderAt,
    );
    await _scheduleSingleReminder(created);
    await reloadTasks();
    _sync.scheduleAutoSync();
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
    _sync.recordLocalMutation();
    final updated = await _useCases.updateTask(
      existing,
      title: title,
      isStarred: isStarred,
      dueDate: dueDate,
      repeatRule: repeatRule,
      reminderAt: reminderAt,
      clearReminder: clearReminder,
    );
    await _scheduleSingleReminder(updated);
    await reloadTasks();
    _sync.scheduleAutoSync();
  }

  Future<void> toggleStar(TaskItem task) async {
    await editTask(task, isStarred: !task.isStarred);
  }

  Future<void> toggleDone(TaskItem task) async {
    _sync.recordLocalMutation();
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
    await _scheduleSingleReminder(result.task);
    if (result.spawnedTask != null) {
      await _scheduleSingleReminder(result.spawnedTask!);
    }
    await reloadTasks();
    _sync.scheduleAutoSync();
  }

  Future<void> deleteTask(TaskItem task) async {
    _sync.recordLocalMutation();
    _tasks = _tasks.where((t) => t.id != task.id).toList();
    _safeNotify();

    await _useCases.deleteTask(task.id);
    await _notifications.cancelTaskReminder(task.id);
    await reloadTasks();
    _sync.scheduleAutoSync();
  }

  Future<void> restoreTask(String id) async {
    _sync.recordLocalMutation();
    final restored = await _useCases.restoreTask(id);
    if (restored != null) {
      await _scheduleSingleReminder(restored);
    }
    await reloadTasks();
    _sync.scheduleAutoSync();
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

    _sync.recordLocalMutation();
    final list = List<TaskItem>.from(_tasks);
    final item = list.removeAt(oldIndex);
    list.insert(targetIndex, item);

    _tasks = list;
    _safeNotify();

    await _useCases.reorderTasks(list.map((t) => t.id).toList());
    await reloadTasks();
    _sync.scheduleAutoSync();
  }

  Future<void> clearCompleted() async {
    _sync.recordLocalMutation();
    final completedIds = _tasks.where((t) => t.isDone).map((t) => t.id).toList();
    _tasks = _tasks.where((t) => !t.isDone).toList();
    _safeNotify();

    final dueDate =
        _scope == TaskScope.today ? _useCases.todayDateStr() : null;
    for (final id in completedIds) {
      await _notifications.cancelTaskReminder(id);
    }
    await _useCases.clearCompleted(dueDate: dueDate);
    await reloadTasks();
    _sync.scheduleAutoSync();
  }

  Future<void> updateSettings(AppSettings next) async {
    final remindersChanged =
        next.remindersEnabled != _settings.remindersEnabled;

    _settings = next;
    await _settingsStore.save(next);
    _safeNotify();

    if (remindersChanged) {
      if (!next.remindersEnabled) {
        await _notifications.cancelAll();
      } else {
        await _notifications.prepareUserGestureForReminders();
        await _notifications.syncAllReminders(_tasks, _reminderContent);
      }
    }
  }

  Future<void> syncNow() => _sync.syncNow();

  void prepareForReminders() {
    unawaited(_notifications.prepareUserGestureForReminders());
  }

  Future<void> sendTestNotification() async {
    await _notifications.showTestNotification(
      title: strings.testNotificationTitle,
      body: strings.testNotificationBody,
      doneLabel: strings.notifDone,
      snoozeLabel: strings.notifSnooze,
    );
  }

  Future<void> requestExactAlarmSettings() async {
    await _notifications.requestExactAlarmSettings();
    _canScheduleExactAlarms = await _notifications.hasExactAlarmPermission();
    _safeNotify();
  }

  Future<void> _scheduleSingleReminder(TaskItem task) async {
    if (_disposed || !_settings.remindersEnabled || !isAuthenticated) return;
    await _notifications.scheduleTaskReminder(task, _reminderContent);
  }

  @override
  void dispose() {
    _disposed = true;
    _sync.dispose();
    _notifications.disposeTimers();
    super.dispose();
  }
}
