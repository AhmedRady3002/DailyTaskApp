import '../domain/task.dart';

class TaskSyncVersion {
  const TaskSyncVersion({
    required this.id,
    required this.updatedAt,
  });

  final String id;
  final String updatedAt;
}

/// Abstract local storage contract implemented by SqliteTaskDatasource on
/// mobile/desktop and WebTaskDatasource on Flutter Web.
abstract class LocalTaskStore {
  Future<List<TaskItem>> rolloverAndListToday(String todayDate, String nowIso);

  Future<List<TaskItem>> listUpcoming(String todayDate);

  Future<TaskItem?> getById(String id);

  Future<TaskItem> insertTask(TaskItem task);

  Future<TaskItem> updateTask(TaskItem task);

  Future<({TaskItem updated, TaskItem? spawned})> toggleTask(
    TaskItem existing, {
    required bool nextIsDone,
    required String? doneAt,
    required String nowIso,
    TaskItem? nextOccurrence,
  });

  Future<void> softDelete(String id, String nowIso);

  Future<TaskItem?> restore(String id, String nowIso);

  Future<void> reorderTasks(List<String> orderedIds, String nowIso);

  Future<int> clearCompleted({String? dueDate, required String nowIso});

  Future<List<TaskItem>> getDirtyTasks();

  Future<int> getDirtyCount();

  Future<String> getLastSyncAt();

  Future<void> applySyncResult({
    required List<TaskSyncVersion> pushedVersions,
    required List<TaskItem> pulledTasks,
    required String serverTime,
  });

  Future<void> clearAllData();
}
