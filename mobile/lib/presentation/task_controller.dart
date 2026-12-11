import 'dart:async';

import 'package:flutter/material.dart';

import '../data/app_settings_store.dart';
import '../data/notification_service.dart';
import '../domain/task.dart';
import '../domain/task_use_cases.dart';
import 'l10n.dart';
import 'sync_coordinator.dart';

export 'sync_coordinator.dart' show SyncState;

class TaskController extends ChangeNotifier {
  TaskController({
    required TaskUseCases useCases,
    required AppSettingsStore settingsStore,
    required NotificationService notificationService,
    ReminderBannerCallback? onReminderBanner,
  })  : _useCases = useCases,
        _settingsStore = settingsStore,
        _notifications = notificationService,
        _onReminderBanner = onReminderBanner {
    _sync = SyncCoordinator(
      useCases: _useCases,
      baseUrlProvider: () => _settings.syncBaseUrl,
      stringsProvider: () => strings,
      onRemoteDataPulled: reloadTasks,
      onStateChanged: _safeNotify,
    );
  }

  final TaskUseCases _useCases;
  final AppSettingsStore _settingsStore;
  final NotificationService _notifications;
  final ReminderBannerCallback? _onReminderBanner;
  late final SyncCoordinator _sync;

  AppSettings _settings = const AppSettings();
  TaskScope _scope = TaskScope.today;
  List<TaskItem> _tasks = const [];
  bool _isLoading = true;
  bool _canScheduleExactAlarms = true;
  bool _disposed = false;

  AppSettings get settings => _settings;
  AppStrings get strings => AppStrings(_settings.localeCode);
  TaskScope get scope => _scope;
  List<TaskItem> get tasks => _tasks;
  bool get isLoading => _isLoading;
  bool get isSyncing => _sync.isSyncing;
  SyncState get syncState => _sync.state;
  int get pendingSyncCount => _sync.pendingCount;
  String? get lastSyncedAt => _sync.lastSyncedAt;
  String? get statusMessage => _sync.statusMessage;
  bool get canScheduleExactAlarms => _canScheduleExactAlarms;
  String get webNotificationPermission =>
      _notifications.webNotificationPermission;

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

    await reloadTasks();
    _isLoading = false;
    _safeNotify();

    await _sync.start();
  }

  Future<void> onAppResumed() async {
    if (_disposed) return;
    _canScheduleExactAlarms = await _notifications.hasExactAlarmPermission();
    await reloadTasks();
    await _sync.syncNow();
  }

  Future<void> _markReminderFired(String taskId) async {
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
    if (_disposed || !_settings.remindersEnabled) return;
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
