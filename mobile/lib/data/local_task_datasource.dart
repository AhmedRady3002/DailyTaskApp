import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../domain/task.dart';
import 'local_task_store.dart';

/// Local SQLite datasource with composite indexes matching D1 and explicit
/// transactions for compound operations.
class SqliteTaskDatasource implements LocalTaskStore {
  SqliteTaskDatasource({Database? databaseOverride})
      : _dbOverride = databaseOverride;

  final Database? _dbOverride;
  Database? _db;
  Future<Database>? _openingDb;

  static const _activeColumns = <String>[
    'id',
    'title',
    'is_done',
    'is_starred',
    'due_date',
    'origin_date',
    'repeat_rule',
    'reminder_at',
    'reminder_fired',
    'sort_order',
    'done_at',
    'created_at',
    'updated_at',
    'deleted_at',
  ];

  Future<Database> get database {
    if (_dbOverride != null) return Future.value(_dbOverride);
    if (_db != null) return Future.value(_db);
    return _openingDb ??= _openDatabase();
  }

  Future<Database> _openDatabase() async {
    try {
      final dbPath = p.join(await getDatabasesPath(), 'daily_tasks.db');
      _db = await openDatabase(
        dbPath,
        version: 1,
        onCreate: (db, version) async {
          await db.execute('''
            CREATE TABLE tasks (
              id TEXT PRIMARY KEY,
              title TEXT NOT NULL,
              is_done INTEGER NOT NULL DEFAULT 0 CHECK (is_done IN (0, 1)),
              is_starred INTEGER NOT NULL DEFAULT 0 CHECK (is_starred IN (0, 1)),
              due_date TEXT NOT NULL,
              origin_date TEXT NOT NULL,
              repeat_rule TEXT NOT NULL DEFAULT 'none' CHECK (repeat_rule IN ('none', 'daily', 'weekdays')),
              reminder_at TEXT,
              reminder_fired INTEGER NOT NULL DEFAULT 0 CHECK (reminder_fired IN (0, 1)),
              sort_order INTEGER NOT NULL DEFAULT 0,
              done_at TEXT,
              created_at TEXT NOT NULL,
              updated_at TEXT NOT NULL,
              deleted_at TEXT,
              is_dirty INTEGER NOT NULL DEFAULT 1 CHECK (is_dirty IN (0, 1))
            )
          ''');

          await db.execute('''
            CREATE INDEX idx_tasks_active_due_sort
              ON tasks (deleted_at, due_date, is_done, is_starred DESC, sort_order ASC, created_at ASC)
          ''');

          await db.execute('''
            CREATE INDEX idx_tasks_rollover
              ON tasks (deleted_at, is_done, due_date)
          ''');

          await db.execute('''
            CREATE INDEX idx_tasks_sync_updated
              ON tasks (updated_at ASC, id ASC)
          ''');

          await db.execute('''
            CREATE INDEX idx_tasks_dirty
              ON tasks (is_dirty, updated_at ASC)
          ''');

          await db.execute('''
            CREATE TABLE sync_state (
              key TEXT PRIMARY KEY,
              value TEXT NOT NULL
            )
          ''');
        },
      );
      return _db!;
    } finally {
      _openingDb = null;
    }
  }

  TaskItem _mapRow(Map<String, Object?> row) {
    return TaskItem(
      id: row['id']! as String,
      title: row['title']! as String,
      isDone: (row['is_done']! as int) == 1,
      isStarred: (row['is_starred']! as int) == 1,
      dueDate: row['due_date']! as String,
      originDate: row['origin_date']! as String,
      repeatRule: RepeatRule.fromWire(row['repeat_rule'] as String?),
      reminderAt: row['reminder_at'] as String?,
      reminderFired: (row['reminder_fired']! as int) == 1,
      sortOrder: (row['sort_order'] as int?) ?? 0,
      doneAt: row['done_at'] as String?,
      createdAt: row['created_at']! as String,
      updatedAt: row['updated_at']! as String,
      deletedAt: row['deleted_at'] as String?,
    );
  }

  Map<String, Object?> _toValues(TaskItem task, {required bool isDirty}) {
    return {
      'id': task.id,
      'title': task.title,
      'is_done': task.isDone ? 1 : 0,
      'is_starred': task.isStarred ? 1 : 0,
      'due_date': task.dueDate,
      'origin_date': task.originDate,
      'repeat_rule': task.repeatRule.wireValue,
      'reminder_at': task.reminderAt,
      'reminder_fired': task.reminderFired ? 1 : 0,
      'sort_order': task.sortOrder,
      'done_at': task.doneAt,
      'created_at': task.createdAt,
      'updated_at': task.updatedAt,
      'deleted_at': task.deletedAt,
      'is_dirty': isDirty ? 1 : 0,
    };
  }

  /// Atomically rolls over incomplete overdue tasks to todayDate and returns today's list.
  @override
  Future<List<TaskItem>> rolloverAndListToday(
    String todayDate,
    String nowIso,
  ) async {
    final db = await database;
    return db.transaction((txn) async {
      await txn.rawUpdate(
        '''
        UPDATE tasks
        SET due_date = ?,
            reminder_at = NULL,
            reminder_fired = 0,
            updated_at = ?,
            is_dirty = 1
        WHERE deleted_at IS NULL
          AND is_done = 0
          AND due_date < ?
        ''',
        [todayDate, nowIso, todayDate],
      );

      final rows = await txn.query(
        'tasks',
        columns: _activeColumns,
        where: 'deleted_at IS NULL AND due_date = ?',
        whereArgs: [todayDate],
        orderBy: 'is_done ASC, is_starred DESC, sort_order ASC, created_at ASC',
      );
      return rows.map(_mapRow).toList();
    });
  }

  @override
  Future<List<TaskItem>> listUpcoming(String todayDate) async {
    final db = await database;
    final rows = await db.query(
      'tasks',
      columns: _activeColumns,
      where: 'deleted_at IS NULL AND due_date > ?',
      whereArgs: [todayDate],
      orderBy:
          'due_date ASC, is_done ASC, is_starred DESC, sort_order ASC, created_at ASC',
    );
    return rows.map(_mapRow).toList();
  }

  @override
  Future<TaskItem?> getById(String id) async {
    final db = await database;
    final rows = await db.query(
      'tasks',
      columns: _activeColumns,
      where: 'id = ? AND deleted_at IS NULL',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return _mapRow(rows.first);
  }

  @override
  Future<TaskItem> insertTask(TaskItem task) async {
    final db = await database;
    return db.transaction((txn) async {
      final maxRows = await txn.rawQuery(
        '''
        SELECT COALESCE(MAX(sort_order), -1) + 1 AS next_order
        FROM tasks
        WHERE deleted_at IS NULL AND due_date = ?
        ''',
        [task.dueDate],
      );
      final nextOrder = (maxRows.first['next_order'] as int?) ?? 0;
      final withOrder = task.copyWith(sortOrder: nextOrder);
      await txn.insert(
        'tasks',
        _toValues(withOrder, isDirty: true),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      return withOrder;
    });
  }

  @override
  Future<TaskItem> updateTask(TaskItem task) async {
    final db = await database;
    await db.update(
      'tasks',
      _toValues(task, isDirty: true),
      where: 'id = ?',
      whereArgs: [task.id],
    );
    return task;
  }

  /// Atomically toggles completion and inserts the next recurring occurrence if provided.
  @override
  Future<({TaskItem updated, TaskItem? spawned})> toggleTask(
    TaskItem existing, {
    required bool nextIsDone,
    required String? doneAt,
    required String nowIso,
    TaskItem? nextOccurrence,
  }) async {
    final db = await database;
    return db.transaction((txn) async {
      final updated = existing.copyWith(
        isDone: nextIsDone,
        doneAt: doneAt,
        clearDoneAt: !nextIsDone,
        updatedAt: nowIso,
      );

      final changed = await txn.update(
        'tasks',
        {
          'is_done': nextIsDone ? 1 : 0,
          'done_at': doneAt,
          'updated_at': nowIso,
          'is_dirty': 1,
        },
        where: 'id = ? AND deleted_at IS NULL AND is_done = ?',
        whereArgs: [existing.id, existing.isDone ? 1 : 0],
      );

      TaskItem? spawned;
      if (changed == 1) {
        if (nextOccurrence != null) {
          await txn.insert(
            'tasks',
            _toValues(nextOccurrence, isDirty: true),
            conflictAlgorithm: ConflictAlgorithm.abort,
          );
          spawned = nextOccurrence;
        }
        return (updated: updated, spawned: spawned);
      }

      final rows = await txn.query(
        'tasks',
        columns: _activeColumns,
        where: 'id = ? AND deleted_at IS NULL',
        whereArgs: [existing.id],
        limit: 1,
      );
      if (rows.isNotEmpty) {
        return (updated: _mapRow(rows.first), spawned: null);
      }
      return (updated: existing, spawned: null);
    });
  }

  @override
  Future<void> softDelete(String id, String nowIso) async {
    final db = await database;
    await db.update(
      'tasks',
      {
        'deleted_at': nowIso,
        'updated_at': nowIso,
        'is_dirty': 1,
      },
      where: 'id = ? AND deleted_at IS NULL',
      whereArgs: [id],
    );
  }

  @override
  Future<TaskItem?> restore(String id, String nowIso) async {
    final db = await database;
    return db.transaction((txn) async {
      final count = await txn.update(
        'tasks',
        {
          'deleted_at': null,
          'updated_at': nowIso,
          'is_dirty': 1,
        },
        where: 'id = ? AND deleted_at IS NOT NULL',
        whereArgs: [id],
      );
      if (count == 0) return null;

      final rows = await txn.query(
        'tasks',
        columns: _activeColumns,
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );
      if (rows.isEmpty) return null;
      return _mapRow(rows.first);
    });
  }

  @override
  Future<void> reorderTasks(List<String> orderedIds, String nowIso) async {
    final db = await database;
    await db.transaction((txn) async {
      final batch = txn.batch();
      for (var i = 0; i < orderedIds.length; i++) {
        batch.update(
          'tasks',
          {
            'sort_order': i,
            'updated_at': nowIso,
            'is_dirty': 1,
          },
          where: 'id = ? AND deleted_at IS NULL',
          whereArgs: [orderedIds[i]],
        );
      }
      await batch.commit(noResult: true);
    });
  }

  @override
  Future<int> clearCompleted({String? dueDate, required String nowIso}) async {
    final db = await database;
    if (dueDate != null) {
      return db.update(
        'tasks',
        {
          'deleted_at': nowIso,
          'updated_at': nowIso,
          'is_dirty': 1,
        },
        where: 'deleted_at IS NULL AND due_date = ? AND is_done = 1',
        whereArgs: [dueDate],
      );
    }
    return db.update(
      'tasks',
      {
        'deleted_at': nowIso,
        'updated_at': nowIso,
        'is_dirty': 1,
      },
      where: 'deleted_at IS NULL AND is_done = 1',
    );
  }

  @override
  Future<List<TaskItem>> getDirtyTasks() async {
    final db = await database;
    final rows = await db.query(
      'tasks',
      columns: _activeColumns,
      where: 'is_dirty = 1',
      orderBy: 'updated_at ASC',
      limit: 500,
    );
    return rows.map(_mapRow).toList();
  }

  @override
  Future<int> getDirtyCount() async {
    final db = await database;
    final rows = await db.rawQuery(
      'SELECT COUNT(*) AS cnt FROM tasks WHERE is_dirty = 1',
    );
    if (rows.isEmpty) return 0;
    return (rows.first['cnt'] as int?) ?? 0;
  }

  @override
  Future<String> getLastSyncAt() async {
    final db = await database;
    final rows = await db.query(
      'sync_state',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: ['last_sync_at'],
      limit: 1,
    );
    if (rows.isEmpty) return '';
    return rows.first['value']! as String;
  }

  /// Atomically marks pushed tasks clean ONLY when their local `updated_at`
  /// still matches the snapshot captured before the network request, upserts
  /// server delta rows (LWW), and records the server sync cursor.
  @override
  Future<void> applySyncResult({
    required List<TaskSyncVersion> pushedVersions,
    required List<TaskItem> pulledTasks,
    required String serverTime,
  }) async {
    final db = await database;
    await db.transaction((txn) async {
      final batch = txn.batch();

      for (final version in pushedVersions) {
        batch.rawUpdate(
          'UPDATE tasks SET is_dirty = 0 WHERE id = ? AND updated_at = ?',
          [version.id, version.updatedAt],
        );
      }

      for (final remote in pulledTasks) {
        batch.rawInsert(
          '''
          INSERT INTO tasks (
            id, title, is_done, is_starred, due_date, origin_date,
            repeat_rule, reminder_at, reminder_fired, sort_order,
            done_at, created_at, updated_at, deleted_at, is_dirty
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0)
          ON CONFLICT(id) DO UPDATE SET
            title = excluded.title,
            is_done = excluded.is_done,
            is_starred = excluded.is_starred,
            due_date = excluded.due_date,
            origin_date = excluded.origin_date,
            repeat_rule = excluded.repeat_rule,
            reminder_at = excluded.reminder_at,
            reminder_fired = excluded.reminder_fired,
            sort_order = excluded.sort_order,
            done_at = excluded.done_at,
            updated_at = excluded.updated_at,
            deleted_at = excluded.deleted_at,
            is_dirty = 0
          WHERE excluded.updated_at >= tasks.updated_at
          ''',
          [
            remote.id,
            remote.title,
            remote.isDone ? 1 : 0,
            remote.isStarred ? 1 : 0,
            remote.dueDate,
            remote.originDate,
            remote.repeatRule.wireValue,
            remote.reminderAt,
            remote.reminderFired ? 1 : 0,
            remote.sortOrder,
            remote.doneAt,
            remote.createdAt,
            remote.updatedAt,
            remote.deletedAt,
          ],
        );
      }

      batch.insert(
        'sync_state',
        {'key': 'last_sync_at', 'value': serverTime},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

      await batch.commit(noResult: true);
    });
  }

  @override
  Future<void> clearAllData() async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete('tasks');
      await txn.delete('sync_state');
    });
  }
}
