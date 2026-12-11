import 'package:daily_tasks_app/data/app_settings_store.dart';
import 'package:daily_tasks_app/data/notification_service.dart';
import 'package:daily_tasks_app/data/remote_task_datasource.dart';
import 'package:daily_tasks_app/domain/task.dart';
import 'package:daily_tasks_app/domain/task_repository.dart';
import 'package:daily_tasks_app/domain/task_use_cases.dart';
import 'package:daily_tasks_app/main.dart';
import 'package:daily_tasks_app/presentation/task_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoopNotificationService extends NotificationService {
  int scheduledCount = 0;
  int cancelledCount = 0;

  @override
  Future<void> initialize(
    NotificationActionHandler onAction, {
    ReminderBannerCallback? onReminderBanner,
    ReminderFiredCallback? onReminderFired,
  }) async {}

  @override
  Future<void> scheduleTaskReminder(
    TaskItem task,
    ReminderContentConfig content,
  ) async {
    scheduledCount++;
  }

  @override
  Future<void> syncAllReminders(
    List<TaskItem> tasks,
    ReminderContentConfig content,
  ) async {}

  @override
  Future<void> showTestNotification({
    required String title,
    required String body,
    required String doneLabel,
    required String snoozeLabel,
  }) async {}

  @override
  Future<void> cancelTaskReminder(String taskId) async {
    cancelledCount++;
  }

  @override
  Future<void> cancelAll() async {}
}

class _FakeTaskRepository implements TaskRepository {
  final List<TaskItem> items = [];
  bool failSyncOffline = false;
  bool failSyncFormat = false;
  int syncCalls = 0;

  @override
  Future<TaskItem> createTask(TaskItem task) async {
    items.add(task);
    return task;
  }

  @override
  Future<TaskItem?> getTaskById(String id) async {
    for (final t in items) {
      if (t.id == id && !t.isDeleted) return t;
    }
    return null;
  }

  @override
  Future<List<TaskItem>> loadTodayTasks(String todayDate) async =>
      items.where((t) => !t.isDeleted && t.dueDate == todayDate).toList();

  @override
  Future<List<TaskItem>> loadUpcomingTasks(String todayDate) async => items
      .where((t) => !t.isDeleted && t.dueDate.compareTo(todayDate) > 0)
      .toList();

  @override
  Future<TaskItem> updateTask(TaskItem task) async {
    final idx = items.indexWhere((t) => t.id == task.id);
    if (idx != -1) items[idx] = task;
    return task;
  }

  @override
  Future<ToggleTaskResult> toggleTask(
    TaskItem existing, {
    required String todayDate,
    TaskItem? nextOccurrence,
    required String nowIso,
  }) async {
    final next = existing.copyWith(isDone: !existing.isDone, updatedAt: nowIso);
    final idx = items.indexWhere((t) => t.id == existing.id);
    if (idx != -1) items[idx] = next;
    return ToggleTaskResult(task: next);
  }

  @override
  Future<void> softDeleteTask(String id, String nowIso) async {
    final idx = items.indexWhere((t) => t.id == id);
    if (idx != -1) {
      items[idx] = items[idx].copyWith(deletedAt: nowIso, updatedAt: nowIso);
    }
  }

  @override
  Future<TaskItem?> restoreTask(String id, String nowIso) async => null;

  @override
  Future<void> reorderTasks(List<String> orderedIds, String nowIso) async {}

  @override
  Future<int> clearCompleted({String? dueDate, required String nowIso}) async =>
      0;

  @override
  Future<SyncSummary> syncWithServer({required String baseUrl}) async {
    syncCalls++;
    if (failSyncFormat) {
      throw const FormatException('Malformed payload');
    }
    if (failSyncOffline) {
      throw const RemoteNetworkException('Network unreachable');
    }
    return const SyncSummary(
      pushedCount: 1,
      pulledCount: 0,
      syncedAt: '2026-04-10T09:05:00.000Z',
    );
  }

  @override
  Future<int> getPendingSyncCount() async => failSyncOffline ? 1 : 0;

  @override
  Future<String> getLastSyncAt() async => '';
}

void main() {
  testWidgets(
      'DailyTasksApp toggles and deletes task immediately without switching tabs',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final repo = _FakeTaskRepository();
    final useCases = TaskUseCases(
      repository: repo,
      generateId: () => 't-1',
      nowProvider: () => DateTime.utc(2026, 4, 10, 9, 0),
    );
    await useCases.createTask(title: 'مراجعة الخطة');

    final controller = TaskController(
      useCases: useCases,
      settingsStore: AppSettingsStore(),
      notificationService: _NoopNotificationService(),
    );
    await controller.initialize();

    await tester.pumpWidget(DailyTasksApp(controller: controller));
    await tester.pumpAndSettle();

    expect(find.text('المهام اليومية'), findsOneWidget);
    expect(find.text('مراجعة الخطة'), findsOneWidget);

    await tester.tap(find.byType(Checkbox).first);
    await tester.pumpAndSettle();
    expect(controller.tasks.first.isDone, isTrue);

    await tester.tap(find.byIcon(Icons.delete_outline_rounded).first);
    await tester.pumpAndSettle();
    expect(controller.tasks, isEmpty);
    expect(find.text('مراجعة الخطة'), findsNothing);

    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  test('TaskController classifies network errors as offline and data errors as error',
      () async {
    SharedPreferences.setMockInitialValues({});
    final repo = _FakeTaskRepository()..failSyncOffline = true;
    final useCases = TaskUseCases(
      repository: repo,
      generateId: () => 't-2',
      nowProvider: () => DateTime.utc(2026, 4, 10, 9, 0),
    );
    final controller = TaskController(
      useCases: useCases,
      settingsStore: AppSettingsStore(),
      notificationService: _NoopNotificationService(),
    );

    await controller.initialize();
    await controller.syncNow();
    expect(controller.syncState, SyncState.offline);
    expect(controller.pendingSyncCount, 1);

    repo.failSyncOffline = false;
    repo.failSyncFormat = true;
    await controller.syncNow();
    expect(controller.syncState, SyncState.error);

    repo.failSyncFormat = false;
    await controller.syncNow();
    expect(controller.syncState, SyncState.synced);
    expect(controller.pendingSyncCount, 0);

    controller.dispose();
  });
}
