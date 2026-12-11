import '../domain/task.dart';
import '../domain/task_repository.dart';
import 'local_task_store.dart';
import 'remote_task_datasource.dart';

/// Offline-first repository backed by LocalTaskStore (SQLite on mobile,
/// SharedPreferences on Web) and delta-synced with Cloudflare D1.
class SyncTaskRepository implements TaskRepository {
  SyncTaskRepository({
    required LocalTaskStore local,
    required RemoteTaskDatasource remote,
  })  : _local = local,
        _remote = remote;

  final LocalTaskStore _local;
  final RemoteTaskDatasource _remote;

  @override
  Future<List<TaskItem>> loadTodayTasks(String todayDate) {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    return _local.rolloverAndListToday(todayDate, nowIso);
  }

  @override
  Future<List<TaskItem>> loadUpcomingTasks(String todayDate) {
    return _local.listUpcoming(todayDate);
  }

  @override
  Future<TaskItem?> getTaskById(String id) {
    return _local.getById(id);
  }

  @override
  Future<TaskItem> createTask(TaskItem task) {
    return _local.insertTask(task);
  }

  @override
  Future<TaskItem> updateTask(TaskItem task) {
    return _local.updateTask(task);
  }

  @override
  Future<ToggleTaskResult> toggleTask(
    TaskItem existing, {
    required String todayDate,
    TaskItem? nextOccurrence,
    required String nowIso,
  }) async {
    final nextIsDone = !existing.isDone;
    final result = await _local.toggleTask(
      existing,
      nextIsDone: nextIsDone,
      doneAt: nextIsDone ? nowIso : null,
      nowIso: nowIso,
      nextOccurrence: nextOccurrence,
    );
    return ToggleTaskResult(
      task: result.updated,
      spawnedTask: result.spawned,
    );
  }

  @override
  Future<void> softDeleteTask(String id, String nowIso) {
    return _local.softDelete(id, nowIso);
  }

  @override
  Future<TaskItem?> restoreTask(String id, String nowIso) {
    return _local.restore(id, nowIso);
  }

  @override
  Future<void> reorderTasks(List<String> orderedIds, String nowIso) {
    return _local.reorderTasks(orderedIds, nowIso);
  }

  @override
  Future<int> clearCompleted({String? dueDate, required String nowIso}) {
    return _local.clearCompleted(dueDate: dueDate, nowIso: nowIso);
  }

  @override
  Future<SyncSummary> syncWithServer({
    required String baseUrl,
    required String authToken,
  }) async {
    final dirtyTasks = await _local.getDirtyTasks();
    final pushedVersions = dirtyTasks
        .map((t) => TaskSyncVersion(id: t.id, updatedAt: t.updatedAt))
        .toList();
    final since = await _local.getLastSyncAt();

    final remoteResult = await _remote.pushAndPullSync(
      baseUrl: baseUrl,
      authToken: authToken,
      since: since,
      changes: dirtyTasks,
    );

    await _local.applySyncResult(
      pushedVersions: pushedVersions,
      pulledTasks: remoteResult.tasks,
      serverTime: remoteResult.syncCursor,
    );

    return SyncSummary(
      pushedCount: dirtyTasks.length,
      pulledCount: remoteResult.tasks.length,
      syncedAt: remoteResult.syncCursor,
    );
  }

  @override
  Future<AuthSession> registerAccount({
    required String baseUrl,
    required String username,
    required String password,
  }) {
    return _remote.register(
      baseUrl: baseUrl,
      username: username,
      password: password,
    );
  }

  @override
  Future<AuthSession> loginAccount({
    required String baseUrl,
    required String username,
    required String password,
  }) {
    return _remote.login(
      baseUrl: baseUrl,
      username: username,
      password: password,
    );
  }

  @override
  Future<void> logoutAccount({
    required String baseUrl,
    required String authToken,
  }) {
    return _remote.logout(baseUrl: baseUrl, authToken: authToken);
  }

  @override
  Future<void> clearAllLocalData() {
    return _local.clearAllData();
  }

  @override
  Future<int> getPendingSyncCount() {
    return _local.getDirtyCount();
  }

  @override
  Future<String> getLastSyncAt() {
    return _local.getLastSyncAt();
  }
}
