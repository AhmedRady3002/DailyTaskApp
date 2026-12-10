import 'package:daily_tasks_app/data/app_settings_store.dart';
import 'package:daily_tasks_app/data/notification_service.dart';
import 'package:daily_tasks_app/domain/task.dart';
import 'package:daily_tasks_app/domain/task_repository.dart';
import 'package:daily_tasks_app/domain/task_use_cases.dart';
import 'package:daily_tasks_app/main.dart';
import 'package:daily_tasks_app/presentation/task_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoopNotificationService extends NotificationService {
  @override
  Future<void> initialize(NotificationActionHandler onAction) async {}

  @override
  Future<void> scheduleTaskReminder(
    TaskItem task, {
    required String doneLabel,
    required String snoozeLabel,
  }) async {}

  @override
  Future<void> cancelTaskReminder(String taskId) async {}

  @override
  Future<void> cancelAll() async {}
}

class _FakeTaskRepository implements TaskRepository {
  final List<TaskItem> items = [];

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
  Future<TaskItem> updateTask(TaskItem task) async => task;

  @override
  Future<ToggleTaskResult> toggleTask(
    TaskItem existing, {
    required String todayDate,
    TaskItem? nextOccurrence,
    required String nowIso,
  }) async =>
      ToggleTaskResult(task: existing.copyWith(isDone: !existing.isDone));

  @override
  Future<void> softDeleteTask(String id, String nowIso) async {}

  @override
  Future<TaskItem?> restoreTask(String id, String nowIso) async => null;

  @override
  Future<void> reorderTasks(List<String> orderedIds, String nowIso) async {}

  @override
  Future<int> clearCompleted({String? dueDate, required String nowIso}) async =>
      0;

  @override
  Future<SyncSummary> syncWithServer({
    required String baseUrl,
    String? apiToken,
  }) async =>
      const SyncSummary(pushedCount: 0, pulledCount: 0, syncedAt: '');
}

void main() {
  testWidgets('DailyTasksApp renders Arabic home screen and task list',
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
  });
}
