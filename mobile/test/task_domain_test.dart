import 'package:daily_tasks_app/domain/task.dart';
import 'package:daily_tasks_app/domain/task_repository.dart';
import 'package:daily_tasks_app/domain/task_use_cases.dart';
import 'package:flutter_test/flutter_test.dart';

class _InMemoryTaskRepository implements TaskRepository {
  final Map<String, TaskItem> _store = {};

  @override
  Future<TaskItem> createTask(TaskItem task) async {
    _store[task.id] = task;
    return task;
  }

  @override
  Future<TaskItem?> getTaskById(String id) async {
    final task = _store[id];
    if (task == null || task.isDeleted) return null;
    return task;
  }

  @override
  Future<List<TaskItem>> loadTodayTasks(String todayDate) async {
    for (final entry in _store.entries.toList()) {
      final t = entry.value;
      if (!t.isDeleted && !t.isDone && t.dueDate.compareTo(todayDate) < 0) {
        _store[entry.key] = t.copyWith(
          dueDate: todayDate,
          clearReminder: true,
          reminderFired: false,
        );
      }
    }
    final list = _store.values
        .where((t) => !t.isDeleted && t.dueDate == todayDate)
        .toList();
    list.sort((a, b) {
      if (a.isDone != b.isDone) return a.isDone ? 1 : -1;
      if (a.isStarred != b.isStarred) return a.isStarred ? -1 : 1;
      return a.sortOrder.compareTo(b.sortOrder);
    });
    return list;
  }

  @override
  Future<List<TaskItem>> loadUpcomingTasks(String todayDate) async {
    final list = _store.values
        .where((t) => !t.isDeleted && t.dueDate.compareTo(todayDate) > 0)
        .toList();
    list.sort((a, b) => a.dueDate.compareTo(b.dueDate));
    return list;
  }

  @override
  Future<TaskItem> updateTask(TaskItem task) async {
    _store[task.id] = task;
    return task;
  }

  @override
  Future<ToggleTaskResult> toggleTask(
    TaskItem existing, {
    required String todayDate,
    TaskItem? nextOccurrence,
    required String nowIso,
  }) async {
    final nextDone = !existing.isDone;
    final updated = existing.copyWith(
      isDone: nextDone,
      doneAt: nextDone ? nowIso : null,
      clearDoneAt: !nextDone,
      updatedAt: nowIso,
    );
    _store[existing.id] = updated;
    if (nextOccurrence != null) {
      _store[nextOccurrence.id] = nextOccurrence;
    }
    return ToggleTaskResult(task: updated, spawnedTask: nextOccurrence);
  }

  @override
  Future<void> softDeleteTask(String id, String nowIso) async {
    final existing = _store[id];
    if (existing != null && !existing.isDeleted) {
      _store[id] = existing.copyWith(deletedAt: nowIso, updatedAt: nowIso);
    }
  }

  @override
  Future<TaskItem?> restoreTask(String id, String nowIso) async {
    final existing = _store[id];
    if (existing == null || !existing.isDeleted) return null;
    final restored = existing.copyWith(clearDeletedAt: true, updatedAt: nowIso);
    _store[id] = restored;
    return restored;
  }

  @override
  Future<void> reorderTasks(List<String> orderedIds, String nowIso) async {
    for (var i = 0; i < orderedIds.length; i++) {
      final t = _store[orderedIds[i]];
      if (t != null) {
        _store[t.id] = t.copyWith(sortOrder: i, updatedAt: nowIso);
      }
    }
  }

  @override
  Future<int> clearCompleted({String? dueDate, required String nowIso}) async {
    var count = 0;
    for (final entry in _store.entries.toList()) {
      final t = entry.value;
      if (!t.isDeleted &&
          t.isDone &&
          (dueDate == null || t.dueDate == dueDate)) {
        _store[entry.key] = t.copyWith(deletedAt: nowIso, updatedAt: nowIso);
        count++;
      }
    }
    return count;
  }

  @override
  Future<SyncSummary> syncWithServer({
    required String baseUrl,
    String? apiToken,
  }) async {
    return SyncSummary(
      pushedCount: 0,
      pulledCount: 0,
      syncedAt: DateTime.now().toUtc().toIso8601String(),
    );
  }

  @override
  Future<int> getPendingSyncCount() async => 0;

  @override
  Future<String> getLastSyncAt() async => '';
}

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

  group('TaskUseCases', () {
    late _InMemoryTaskRepository repo;
    late TaskUseCases useCases;
    var seq = 1;

    setUp(() {
      seq = 1;
      repo = _InMemoryTaskRepository();
      useCases = TaskUseCases(
        repository: repo,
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

    test('soft delete and undo restore roundtrip preserves task', () async {
      final task = await useCases.createTask(title: 'Call manager');
      await useCases.deleteTask(task.id);
      expect(await useCases.loadTasks(TaskScope.today), isEmpty);

      final restored = await useCases.restoreTask(task.id);
      expect(restored, isNotNull);
      expect(restored!.title, 'Call manager');
      expect((await useCases.loadTasks(TaskScope.today)).length, 1);
    });

    test('getTaskById retrieves active task through use cases', () async {
      final task = await useCases.createTask(title: 'Review');
      final found = await useCases.getTaskById(task.id);
      expect(found?.id, task.id);
    });

    test('rejects empty task titles', () {
      expect(
        () => useCases.createTask(title: '   '),
        throwsArgumentError,
      );
    });
  });
}
