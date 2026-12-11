import 'task.dart';
import 'task_repository.dart';

typedef IdGenerator = String Function();
typedef NowProvider = DateTime Function();

/// Pure domain use cases encapsulating all task rules without UI/DB/HTTP coupling.
class TaskUseCases {
  TaskUseCases({
    required this.repository,
    required this.generateId,
    NowProvider? nowProvider,
  }) : _now = nowProvider ?? DateTime.now;

  final TaskRepository repository;
  final IdGenerator generateId;
  final NowProvider _now;

  String todayDateStr() => TaskDateMath.formatDate(_now());

  Future<List<TaskItem>> loadTasks(TaskScope scope, {String? todayDate}) {
    final today = todayDate ?? todayDateStr();
    return switch (scope) {
      TaskScope.today => repository.loadTodayTasks(today),
      TaskScope.upcoming => repository.loadUpcomingTasks(today),
    };
  }

  Future<TaskItem?> getTaskById(String id) {
    return repository.getTaskById(id);
  }

  Future<TaskItem> createTask({
    required String title,
    String? dueDate,
    bool isStarred = false,
    RepeatRule repeatRule = RepeatRule.none,
    String? reminderAt,
  }) {
    final trimmed = title.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('Task title cannot be empty');
    }

    final nowIso = _now().toUtc().toIso8601String();
    final targetDate = dueDate ?? todayDateStr();

    final task = TaskItem(
      id: generateId(),
      title: trimmed,
      isDone: false,
      isStarred: isStarred,
      dueDate: targetDate,
      originDate: targetDate,
      repeatRule: repeatRule,
      reminderAt: reminderAt,
      reminderFired: false,
      sortOrder: 0,
      doneAt: null,
      createdAt: nowIso,
      updatedAt: nowIso,
      deletedAt: null,
    );

    return repository.createTask(task);
  }

  Future<TaskItem> updateTask(
    TaskItem existing, {
    String? title,
    bool? isStarred,
    String? dueDate,
    RepeatRule? repeatRule,
    String? reminderAt,
    bool clearReminder = false,
    bool? reminderFired,
  }) {
    final nextTitle = title != null ? title.trim() : existing.title;
    if (nextTitle.isEmpty) {
      throw ArgumentError('Task title cannot be empty');
    }

    final nowIso = _now().toUtc().toIso8601String();
    final updated = existing.copyWith(
      title: nextTitle,
      isStarred: isStarred,
      dueDate: dueDate,
      repeatRule: repeatRule,
      reminderAt: reminderAt,
      clearReminder: clearReminder,
      reminderFired: reminderFired ??
          (dueDate != null && dueDate != existing.dueDate ? false : null),
      updatedAt: nowIso,
    );

    return repository.updateTask(updated);
  }

  Future<ToggleTaskResult> toggleTask(TaskItem existing, {String? todayDate}) {
    final nowIso = _now().toUtc().toIso8601String();
    final today = todayDate ?? todayDateStr();
    final nextIsDone = !existing.isDone;

    TaskItem? nextOccurrence;
    if (nextIsDone && existing.repeatRule != RepeatRule.none) {
      final nextDue = TaskDateMath.computeNextRepeatDate(
        existing.dueDate,
        existing.repeatRule,
        referenceToday: today,
      );
      if (nextDue != null) {
        nextOccurrence = TaskItem(
          id: generateId(),
          title: existing.title,
          isDone: false,
          isStarred: existing.isStarred,
          dueDate: nextDue,
          originDate: nextDue,
          repeatRule: existing.repeatRule,
          reminderAt: TaskDateMath.shiftReminderToDate(
            existing.reminderAt,
            existing.dueDate,
            nextDue,
          ),
          reminderFired: false,
          sortOrder: existing.sortOrder,
          doneAt: null,
          createdAt: nowIso,
          updatedAt: nowIso,
          deletedAt: null,
        );
      }
    }

    return repository.toggleTask(
      existing,
      todayDate: today,
      nextOccurrence: nextOccurrence,
      nowIso: nowIso,
    );
  }

  Future<void> deleteTask(String id) {
    return repository.softDeleteTask(id, _now().toUtc().toIso8601String());
  }

  Future<TaskItem?> restoreTask(String id) {
    return repository.restoreTask(id, _now().toUtc().toIso8601String());
  }

  Future<void> reorderTasks(List<String> orderedIds) {
    if (orderedIds.isEmpty) return Future.value();
    return repository.reorderTasks(orderedIds, _now().toUtc().toIso8601String());
  }

  Future<int> clearCompleted({String? dueDate}) {
    return repository.clearCompleted(
      dueDate: dueDate,
      nowIso: _now().toUtc().toIso8601String(),
    );
  }

  Future<SyncSummary> syncWithServer({
    required String baseUrl,
    required String authToken,
  }) {
    return repository.syncWithServer(
      baseUrl: baseUrl,
      authToken: authToken,
    );
  }

  Future<AuthSession> registerAccount({
    required String baseUrl,
    required String username,
    required String password,
  }) {
    return repository.registerAccount(
      baseUrl: baseUrl,
      username: username,
      password: password,
    );
  }

  Future<AuthSession> loginAccount({
    required String baseUrl,
    required String username,
    required String password,
  }) {
    return repository.loginAccount(
      baseUrl: baseUrl,
      username: username,
      password: password,
    );
  }

  Future<void> logoutAccount({
    required String baseUrl,
    required String authToken,
  }) {
    return repository.logoutAccount(
      baseUrl: baseUrl,
      authToken: authToken,
    );
  }

  Future<void> clearAllLocalData() {
    return repository.clearAllLocalData();
  }

  Future<int> getPendingSyncCount() {
    return repository.getPendingSyncCount();
  }

  Future<String> getLastSyncAt() {
    return repository.getLastSyncAt();
  }
}
