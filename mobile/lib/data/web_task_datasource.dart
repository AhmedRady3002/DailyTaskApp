import 'dart:async';
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/task.dart';
import 'local_task_store.dart';

class _StoredTaskRecord {
  const _StoredTaskRecord({
    required this.task,
    required this.isDirty,
  });

  final TaskItem task;
  final bool isDirty;

  Map<String, dynamic> toJson() => {
        'task': task.toJson(),
        'isDirty': isDirty,
      };

  factory _StoredTaskRecord.fromJson(Map<String, dynamic> json) {
    return _StoredTaskRecord(
      task: TaskItem.fromJson(json['task'] as Map<String, dynamic>),
      isDirty: json['isDirty'] == true,
    );
  }
}

/// SharedPreferences-backed LocalTaskStore for Flutter Web (Safari / browser)
/// where sqflite is unsupported. All read-modify-write operations are serialized
/// so background sync never overwrites concurrent UI edits.
class WebTaskDatasource implements LocalTaskStore {
  static const _kRecordsKey = 'daily_tasks_web_records_v1';
  static const _kLastSyncKey = 'daily_tasks_web_last_sync_v1';

  Future<void> _opQueue = Future<void>.value();

  Future<T> _synchronized<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _opQueue = _opQueue.then((_) async {
      try {
        completer.complete(await action());
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  Future<Map<String, _StoredTaskRecord>> _readAll() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kRecordsKey);
    if (raw == null || raw.isEmpty) return {};

    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    return decoded.map(
      (id, val) => MapEntry(
        id,
        _StoredTaskRecord.fromJson(val as Map<String, dynamic>),
      ),
    );
  }

  Future<void> _writeAll(Map<String, _StoredTaskRecord> records) async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = jsonEncode(
      records.map((id, rec) => MapEntry(id, rec.toJson())),
    );
    await prefs.setString(_kRecordsKey, encoded);
  }

  int _compareTodayOrder(TaskItem a, TaskItem b) {
    if (a.isDone != b.isDone) return a.isDone ? 1 : -1;
    if (a.isStarred != b.isStarred) return a.isStarred ? -1 : 1;
    final orderCmp = a.sortOrder.compareTo(b.sortOrder);
    if (orderCmp != 0) return orderCmp;
    return a.createdAt.compareTo(b.createdAt);
  }

  @override
  Future<List<TaskItem>> rolloverAndListToday(
    String todayDate,
    String nowIso,
  ) {
    return _synchronized(() async {
      final records = await _readAll();
      var mutated = false;

      for (final entry in records.entries.toList()) {
        final t = entry.value.task;
        if (!t.isDeleted && !t.isDone && t.dueDate.compareTo(todayDate) < 0) {
          records[entry.key] = _StoredTaskRecord(
            task: t.copyWith(
              dueDate: todayDate,
              clearReminder: true,
              reminderFired: false,
              updatedAt: nowIso,
            ),
            isDirty: true,
          );
          mutated = true;
        }
      }

      if (mutated) {
        await _writeAll(records);
      }

      final result = records.values
          .map((r) => r.task)
          .where((t) => !t.isDeleted && t.dueDate == todayDate)
          .toList()
        ..sort(_compareTodayOrder);
      return result;
    });
  }

  @override
  Future<List<TaskItem>> listUpcoming(String todayDate) {
    return _synchronized(() async {
      final records = await _readAll();
      final result = records.values
          .map((r) => r.task)
          .where((t) => !t.isDeleted && t.dueDate.compareTo(todayDate) > 0)
          .toList()
        ..sort((a, b) {
          final dateCmp = a.dueDate.compareTo(b.dueDate);
          if (dateCmp != 0) return dateCmp;
          return _compareTodayOrder(a, b);
        });
      return result;
    });
  }

  @override
  Future<TaskItem?> getById(String id) {
    return _synchronized(() async {
      final records = await _readAll();
      final rec = records[id];
      if (rec == null || rec.task.isDeleted) return null;
      return rec.task;
    });
  }

  @override
  Future<TaskItem> insertTask(TaskItem task) {
    return _synchronized(() async {
      final records = await _readAll();
      var maxOrder = -1;
      for (final r in records.values) {
        if (!r.task.isDeleted &&
            r.task.dueDate == task.dueDate &&
            r.task.sortOrder > maxOrder) {
          maxOrder = r.task.sortOrder;
        }
      }
      final withOrder = task.copyWith(sortOrder: maxOrder + 1);
      records[withOrder.id] = _StoredTaskRecord(task: withOrder, isDirty: true);
      await _writeAll(records);
      return withOrder;
    });
  }

  @override
  Future<TaskItem> updateTask(TaskItem task) {
    return _synchronized(() async {
      final records = await _readAll();
      records[task.id] = _StoredTaskRecord(task: task, isDirty: true);
      await _writeAll(records);
      return task;
    });
  }

  @override
  Future<({TaskItem updated, TaskItem? spawned})> toggleTask(
    TaskItem existing, {
    required bool nextIsDone,
    required String? doneAt,
    required String nowIso,
    TaskItem? nextOccurrence,
  }) {
    return _synchronized(() async {
      final records = await _readAll();
      final current = records[existing.id]?.task ?? existing;

      final updated = current.copyWith(
        isDone: nextIsDone,
        doneAt: doneAt,
        clearDoneAt: !nextIsDone,
        updatedAt: nowIso,
      );

      TaskItem? spawned;
      if (!current.isDeleted && current.isDone == existing.isDone) {
        records[existing.id] = _StoredTaskRecord(task: updated, isDirty: true);
        if (nextOccurrence != null) {
          records[nextOccurrence.id] =
              _StoredTaskRecord(task: nextOccurrence, isDirty: true);
          spawned = nextOccurrence;
        }
        await _writeAll(records);
        return (updated: updated, spawned: spawned);
      }

      return (updated: current, spawned: null);
    });
  }

  @override
  Future<void> softDelete(String id, String nowIso) {
    return _synchronized(() async {
      final records = await _readAll();
      final existing = records[id];
      if (existing != null && !existing.task.isDeleted) {
        records[id] = _StoredTaskRecord(
          task: existing.task.copyWith(deletedAt: nowIso, updatedAt: nowIso),
          isDirty: true,
        );
        await _writeAll(records);
      }
    });
  }

  @override
  Future<TaskItem?> restore(String id, String nowIso) {
    return _synchronized(() async {
      final records = await _readAll();
      final existing = records[id];
      if (existing == null || !existing.task.isDeleted) return null;

      final restored = existing.task.copyWith(
        clearDeletedAt: true,
        updatedAt: nowIso,
      );
      records[id] = _StoredTaskRecord(task: restored, isDirty: true);
      await _writeAll(records);
      return restored;
    });
  }

  @override
  Future<void> reorderTasks(List<String> orderedIds, String nowIso) {
    return _synchronized(() async {
      final records = await _readAll();
      for (var i = 0; i < orderedIds.length; i++) {
        final existing = records[orderedIds[i]];
        if (existing != null && !existing.task.isDeleted) {
          records[orderedIds[i]] = _StoredTaskRecord(
            task: existing.task.copyWith(sortOrder: i, updatedAt: nowIso),
            isDirty: true,
          );
        }
      }
      await _writeAll(records);
    });
  }

  @override
  Future<int> clearCompleted({String? dueDate, required String nowIso}) {
    return _synchronized(() async {
      final records = await _readAll();
      var count = 0;
      for (final entry in records.entries.toList()) {
        final t = entry.value.task;
        if (!t.isDeleted &&
            t.isDone &&
            (dueDate == null || t.dueDate == dueDate)) {
          records[entry.key] = _StoredTaskRecord(
            task: t.copyWith(deletedAt: nowIso, updatedAt: nowIso),
            isDirty: true,
          );
          count++;
        }
      }
      if (count > 0) {
        await _writeAll(records);
      }
      return count;
    });
  }

  @override
  Future<List<TaskItem>> getDirtyTasks() {
    return _synchronized(() async {
      final records = await _readAll();
      final dirty = records.values
          .where((r) => r.isDirty)
          .map((r) => r.task)
          .toList()
        ..sort((a, b) => a.updatedAt.compareTo(b.updatedAt));
      return dirty.take(500).toList();
    });
  }

  @override
  Future<int> getDirtyCount() {
    return _synchronized(() async {
      final records = await _readAll();
      return records.values.where((r) => r.isDirty).length;
    });
  }

  @override
  Future<String> getLastSyncAt() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_kLastSyncKey) ?? '';
  }

  @override
  Future<void> applySyncResult({
    required List<TaskSyncVersion> pushedVersions,
    required List<TaskItem> pulledTasks,
    required String serverTime,
  }) {
    return _synchronized(() async {
      final records = await _readAll();

      for (final version in pushedVersions) {
        final existing = records[version.id];
        if (existing != null && existing.task.updatedAt == version.updatedAt) {
          records[version.id] = _StoredTaskRecord(
            task: existing.task,
            isDirty: false,
          );
        }
      }

      for (final remote in pulledTasks) {
        final existing = records[remote.id];
        if (existing == null ||
            remote.updatedAt.compareTo(existing.task.updatedAt) >= 0) {
          records[remote.id] = _StoredTaskRecord(task: remote, isDirty: false);
        }
      }

      await _writeAll(records);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kLastSyncKey, serverTime);
    });
  }

  @override
  Future<void> clearAllData() {
    return _synchronized(() async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_kRecordsKey);
      await prefs.remove(_kLastSyncKey);
    });
  }
}
