import 'task.dart';

class AuthSession {
  const AuthSession({
    required this.token,
    required this.userId,
    required this.username,
  });

  final String token;
  final String userId;
  final String username;
}

class ToggleTaskResult {
  const ToggleTaskResult({
    required this.task,
    this.spawnedTask,
  });

  final TaskItem task;
  final TaskItem? spawnedTask;
}

class SyncSummary {
  const SyncSummary({
    required this.pushedCount,
    required this.pulledCount,
    required this.syncedAt,
  });

  final int pushedCount;
  final int pulledCount;
  final String syncedAt;
}

abstract class TaskRepository {
  Future<List<TaskItem>> loadTodayTasks(String todayDate);

  Future<List<TaskItem>> loadUpcomingTasks(String todayDate);

  Future<TaskItem?> getTaskById(String id);

  Future<TaskItem> createTask(TaskItem task);

  Future<TaskItem> updateTask(TaskItem task);

  Future<ToggleTaskResult> toggleTask(
    TaskItem existing, {
    required String todayDate,
    TaskItem? nextOccurrence,
    required String nowIso,
  });

  Future<void> softDeleteTask(String id, String nowIso);

  Future<TaskItem?> restoreTask(String id, String nowIso);

  Future<void> reorderTasks(List<String> orderedIds, String nowIso);

  Future<int> clearCompleted({String? dueDate, required String nowIso});

  Future<SyncSummary> syncWithServer({
    required String baseUrl,
    required String authToken,
  });

  Future<AuthSession> registerAccount({
    required String baseUrl,
    required String username,
    required String password,
  });

  Future<AuthSession> loginAccount({
    required String baseUrl,
    required String username,
    required String password,
  });

  Future<void> logoutAccount({
    required String baseUrl,
    required String authToken,
  });

  Future<void> clearAllLocalData();

  Future<int> getPendingSyncCount() async => 0;

  Future<String> getLastSyncAt() async => '';
}
