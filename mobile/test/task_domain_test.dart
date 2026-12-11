import 'package:daily_tasks_app/data/remote_task_datasource.dart';
import 'package:daily_tasks_app/data/sync_task_repository.dart';
import 'package:daily_tasks_app/data/web_task_datasource.dart';
import 'package:daily_tasks_app/domain/task.dart';
import 'package:daily_tasks_app/domain/task_use_cases.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('TaskDateMath', () {
    test('computes daily and weekdays next occurrence accurately', () {
      // 2026-04-10 is Friday
      expect(
        TaskDateMath.computeNextRepeatDate('2026-04-10', RepeatRule.daily),
        '2026-04-11',
      );
      expect(
        TaskDateMath.computeNextRepeatDate('2026-04-10', RepeatRule.weekdays),
        '2026-04-13',
      );
    });

    test('shifts reminder timestamp by day delta without skipping a day across UTC midnight', () {
      // 01:00 AM UTC+2 on 2026-04-10 is 2026-04-09T23:00:00.000Z.
      final shiftedDaily = TaskDateMath.shiftReminderToDate(
        '2026-04-09T23:00:00.000Z',
        '2026-04-10',
        '2026-04-11',
      );
      expect(shiftedDaily, '2026-04-10T23:00:00.000Z');

      final shiftedWeekday = TaskDateMath.shiftReminderToDate(
        '2026-04-09T23:00:00.000Z',
        '2026-04-10',
        '2026-04-13',
      );
      expect(shiftedWeekday, '2026-04-12T23:00:00.000Z');
    });
  });

  group('TaskUseCases with WebTaskDatasource', () {
    late TaskUseCases useCases;
    var seq = 1;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      seq = 1;
      final repository = SyncTaskRepository(
        local: WebTaskDatasource(),
        remote: RemoteTaskDatasource(),
      );
      useCases = TaskUseCases(
        repository: repository,
        generateId: () => 'id-${seq++}',
        nowProvider: () => DateTime.utc(2026, 4, 10, 9, 0),
      );
    });

    test('rolls over overdue incomplete tasks and hides future tasks from today',
        () async {
      await useCases.createTask(title: 'Overdue', dueDate: '2026-04-09');
      await useCases.createTask(title: 'Future', dueDate: '2026-04-12');

      final today = await useCases.loadTasks(TaskScope.today);
      expect(today.map((t) => t.title), ['Overdue']);
      expect(today.first.isRolledOver, isTrue);

      final upcoming = await useCases.loadTasks(TaskScope.upcoming);
      expect(upcoming.map((t) => t.title), ['Future']);
    });

    test('completing a recurring task spawns next occurrence with shifted reminder',
        () async {
      final task = await useCases.createTask(
        title: 'Standup',
        dueDate: '2026-04-10',
        repeatRule: RepeatRule.weekdays,
        isStarred: true,
        reminderAt: '2026-04-09T23:00:00.000Z',
      );

      final result = await useCases.toggleTask(task);
      expect(result.task.isDone, isTrue);
      expect(result.spawnedTask, isNotNull);
      expect(result.spawnedTask!.dueDate, '2026-04-13');
      expect(result.spawnedTask!.isStarred, isTrue);
      expect(result.spawnedTask!.reminderAt, '2026-04-12T23:00:00.000Z');
    });

    test('soft delete hides task from active lookup and restore brings it back',
        () async {
      final task = await useCases.createTask(title: 'Call manager');
      expect((await useCases.getTaskById(task.id))?.id, task.id);

      await useCases.deleteTask(task.id);
      expect(await useCases.getTaskById(task.id), isNull);
      expect(await useCases.loadTasks(TaskScope.today), isEmpty);

      final restored = await useCases.restoreTask(task.id);
      expect(restored, isNotNull);
      expect(restored!.title, 'Call manager');
      expect((await useCases.loadTasks(TaskScope.today)).length, 1);
    });

    test('rejects empty task titles', () {
      expect(
        () => useCases.createTask(title: '   '),
        throwsArgumentError,
      );
    });
  });
}
