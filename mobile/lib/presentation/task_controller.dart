import 'package:flutter/material.dart';

import '../data/app_settings_store.dart';
import '../data/notification_service.dart';
import '../domain/task.dart';
import '../domain/task_use_cases.dart';
import 'l10n.dart';

class TaskController extends ChangeNotifier {
  TaskController({
    required TaskUseCases useCases,
    required AppSettingsStore settingsStore,
    required NotificationService notificationService,
  })  : _useCases = useCases,
        _settingsStore = settingsStore,
        _notifications = notificationService;

  final TaskUseCases _useCases;
  final AppSettingsStore _settingsStore;
  final NotificationService _notifications;

  AppSettings _settings = const AppSettings();
  TaskScope _scope = TaskScope.today;
  List<TaskItem> _tasks = const [];
  bool _isLoading = true;
  bool _isSyncing = false;
  String? _statusMessage;

  AppSettings get settings => _settings;
  AppStrings get strings => AppStrings(_settings.localeCode);
  TaskScope get scope => _scope;
  List<TaskItem> get tasks => _tasks;
  bool get isLoading => _isLoading;
  bool get isSyncing => _isSyncing;
  String? get statusMessage => _statusMessage;

  bool get hasCompletedTasks => _tasks.any((t) => t.isDone);

  Future<void> initialize() async {
    _isLoading = true;
    notifyListeners();

    _settings = await _settingsStore.load();
    await _notifications.initialize(_handleNotificationAction);
    await refresh();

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
      final updated = await _useCases.updateTask(
        task,
        reminderAt: snoozedAt,
        reminderFired: false,
      );
      await _syncReminderForTask(updated);
      await refresh();
    }
  }

  Future<void> setScope(TaskScope nextScope) async {
    if (_scope == nextScope) return;
    _scope = nextScope;
    await refresh();
  }

  Future<void> refresh() async {
    _isLoading = true;
    notifyListeners();
    try {
      _tasks = await _useCases.loadTasks(_scope);
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> addTask({
    required String title,
    String? dueDate,
    bool isStarred = false,
    RepeatRule repeatRule = RepeatRule.none,
    String? reminderAt,
  }) async {
    final created = await _useCases.createTask(
      title: title,
      dueDate: dueDate,
      isStarred: isStarred,
      repeatRule: repeatRule,
      reminderAt: reminderAt,
    );
    await _syncReminderForTask(created);
    await refresh();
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
    await refresh();
  }

  Future<void> toggleStar(TaskItem task) async {
    await editTask(task, isStarred: !task.isStarred);
  }

  Future<void> toggleDone(TaskItem task) async {
    final result = await _useCases.toggleTask(task);
    await _syncReminderForTask(result.task);
    if (result.spawnedTask != null) {
      await _syncReminderForTask(result.spawnedTask!);
    }
    await refresh();
  }

  Future<void> deleteTask(TaskItem task) async {
    await _useCases.deleteTask(task.id);
    await _notifications.cancelTaskReminder(task.id);
    await refresh();
  }

  Future<void> restoreTask(String id) async {
    final restored = await _useCases.restoreTask(id);
    if (restored != null) {
      await _syncReminderForTask(restored);
    }
    await refresh();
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

    final list = List<TaskItem>.from(_tasks);
    final item = list.removeAt(oldIndex);
    list.insert(targetIndex, item);

    _tasks = list;
    notifyListeners();

    await _useCases.reorderTasks(list.map((t) => t.id).toList());
    await refresh();
  }

  Future<void> clearCompleted() async {
    final dueDate =
        _scope == TaskScope.today ? _useCases.todayDateStr() : null;
    for (final t in _tasks.where((t) => t.isDone)) {
      await _notifications.cancelTaskReminder(t.id);
    }
    await _useCases.clearCompleted(dueDate: dueDate);
    await refresh();
  }

  Future<void> updateSettings(AppSettings next) async {
    final remindersChanged =
        next.remindersEnabled != _settings.remindersEnabled;
    _settings = next;
    await _settingsStore.save(next);
    notifyListeners();

    if (remindersChanged) {
      if (!next.remindersEnabled) {
        await _notifications.cancelAll();
      } else {
        for (final t in _tasks) {
          await _syncReminderForTask(t);
        }
      }
    }
  }

  Future<void> syncNow({bool silent = false}) async {
    if (!_settings.hasSyncConfigured || _isSyncing) return;
    _isSyncing = true;
    _statusMessage = null;
    notifyListeners();

    try {
      await _useCases.syncWithServer(
        baseUrl: _settings.syncBaseUrl,
        apiToken: _settings.syncApiToken,
      );
      await refresh();
      if (!silent) {
        _statusMessage = strings.syncDone;
      }
    } catch (err) {
      if (!silent) {
        _statusMessage = err.toString();
      }
    } finally {
      _isSyncing = false;
      notifyListeners();
    }
  }

  Future<void> _syncReminderForTask(TaskItem task) async {
    if (!_settings.remindersEnabled) return;
    await _notifications.scheduleTaskReminder(
      task,
      doneLabel: strings.notifDone,
      snoozeLabel: strings.notifSnooze,
    );
  }
}
