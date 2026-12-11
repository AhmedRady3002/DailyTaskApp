/**
 * Explicit column projections for active list views and delta sync queries.
 * Avoids SELECT * and aligns with composite indexes in 0001_init.sql.
 */
export const ACTIVE_TASK_COLUMNS = [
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
].join(', ');

export const SYNC_TASK_COLUMNS = `${ACTIVE_TASK_COLUMNS}, server_updated_at, deleted_at`;

const SQL = {
  ROLLOVER_OVERDUE: `
    UPDATE tasks
    SET due_date = ?1,
        reminder_at = NULL,
        reminder_fired = 0,
        updated_at = ?2,
        server_updated_at = ?2
    WHERE deleted_at IS NULL
      AND is_done = 0
      AND due_date < ?1
  `,
  LIST_BY_DATE: `
    SELECT ${ACTIVE_TASK_COLUMNS}
    FROM tasks
    WHERE deleted_at IS NULL
      AND due_date = ?1
    ORDER BY is_done ASC, is_starred DESC, sort_order ASC, created_at ASC
  `,
  LIST_UPCOMING: `
    SELECT ${ACTIVE_TASK_COLUMNS}
    FROM tasks
    WHERE deleted_at IS NULL
      AND due_date > ?1
    ORDER BY due_date ASC, is_done ASC, is_starred DESC, sort_order ASC, created_at ASC
  `,
  GET_ACTIVE_BY_ID: `
    SELECT ${SYNC_TASK_COLUMNS}
    FROM tasks
    WHERE id = ?1
      AND deleted_at IS NULL
  `,
  GET_ANY_BY_ID: `
    SELECT ${SYNC_TASK_COLUMNS}
    FROM tasks
    WHERE id = ?1
  `,
  INSERT_TASK: `
    INSERT INTO tasks (
      id, title, is_done, is_starred, due_date, origin_date,
      repeat_rule, reminder_at, reminder_fired, sort_order,
      done_at, created_at, updated_at, server_updated_at, deleted_at
    ) VALUES (
      ?1, ?2, ?3, ?4, ?5, ?6,
      ?7, ?8, ?9,
      COALESCE(?10, COALESCE((SELECT MAX(sort_order) FROM tasks WHERE deleted_at IS NULL AND due_date = ?5), -1) + 1),
      ?11, ?12, ?13, ?14, ?15
    )
  `,
  TOGGLE_DONE_GUARDED: `
    UPDATE tasks
    SET is_done = ?1,
        done_at = ?2,
        updated_at = ?3,
        server_updated_at = ?3
    WHERE id = ?4
      AND deleted_at IS NULL
      AND is_done = ?5
  `,
  MARK_DONE_IF_OPEN: `
    UPDATE tasks
    SET is_done = 1,
        done_at = ?1,
        updated_at = ?2,
        server_updated_at = ?2
    WHERE id = ?3
      AND deleted_at IS NULL
      AND is_done = 0
  `,
  INSERT_NEXT_IF_PREV_CHANGED: `
    INSERT INTO tasks (
      id, title, is_done, is_starred, due_date, origin_date,
      repeat_rule, reminder_at, reminder_fired, sort_order,
      done_at, created_at, updated_at, server_updated_at, deleted_at
    )
    SELECT
      ?1, ?2, ?3, ?4, ?5, ?6,
      ?7, ?8, ?9,
      COALESCE(?10, COALESCE((SELECT MAX(sort_order) FROM tasks WHERE deleted_at IS NULL AND due_date = ?5), -1) + 1),
      ?11, ?12, ?13, ?14, ?15
    WHERE changes() = 1
  `,
  SOFT_DELETE: `
    UPDATE tasks
    SET deleted_at = ?1,
        updated_at = ?1,
        server_updated_at = ?1
    WHERE id = ?2
      AND deleted_at IS NULL
  `,
  RESTORE: `
    UPDATE tasks
    SET deleted_at = NULL,
        updated_at = ?1,
        server_updated_at = ?1
    WHERE id = ?2
      AND deleted_at IS NOT NULL
  `,
  CLEAR_COMPLETED_FOR_DATE: `
    UPDATE tasks
    SET deleted_at = ?1,
        updated_at = ?1,
        server_updated_at = ?1
    WHERE deleted_at IS NULL
      AND due_date = ?2
      AND is_done = 1
  `,
  CLEAR_ALL_COMPLETED: `
    UPDATE tasks
    SET deleted_at = ?1,
        updated_at = ?1,
        server_updated_at = ?1
    WHERE deleted_at IS NULL
      AND is_done = 1
  `,
  REORDER_ONE: `
    UPDATE tasks
    SET sort_order = ?1,
        updated_at = ?2,
        server_updated_at = ?2
    WHERE id = ?3
      AND deleted_at IS NULL
  `,
  LIST_CHANGES_SINCE: `
    SELECT ${SYNC_TASK_COLUMNS}
    FROM tasks
    WHERE (server_updated_at, id) > (?1, ?2)
    ORDER BY server_updated_at ASC, id ASC
    LIMIT ?3
  `,
  UPSERT_SYNC_LWW: `
    INSERT INTO tasks (
      id, title, is_done, is_starred, due_date, origin_date,
      repeat_rule, reminder_at, reminder_fired, sort_order,
      done_at, created_at, updated_at, server_updated_at, deleted_at
    ) VALUES (
      ?1, ?2, ?3, ?4, ?5, ?6,
      ?7, ?8, ?9, ?10,
      ?11, ?12, ?13, ?14, ?15
    )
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
      server_updated_at = excluded.server_updated_at,
      deleted_at = excluded.deleted_at
    WHERE excluded.updated_at >= tasks.updated_at
  `,
};

const PATCH_COLUMN_MAP = Object.freeze({
  title: 'title',
  isStarred: 'is_starred',
  dueDate: 'due_date',
  repeatRule: 'repeat_rule',
  reminderAt: 'reminder_at',
  reminderFired: 'reminder_fired',
  sortOrder: 'sort_order',
});

function parseSinceCursor(sinceCursor) {
  if (!sinceCursor) return { sinceIso: '', sinceId: '' };
  const sepIdx = sinceCursor.indexOf('|');
  if (sepIdx === -1) {
    return { sinceIso: sinceCursor, sinceId: '' };
  }
  return {
    sinceIso: sinceCursor.slice(0, sepIdx),
    sinceId: sinceCursor.slice(sepIdx + 1),
  };
}

function bindTaskInsert(stmt, task, serverUpdatedAt) {
  return stmt.bind(
    task.id,
    task.title,
    task.isDone ? 1 : 0,
    task.isStarred ? 1 : 0,
    task.dueDate,
    task.originDate,
    task.repeatRule,
    task.reminderAt ?? null,
    task.reminderFired ? 1 : 0,
    task.sortOrder ?? null,
    task.doneAt ?? null,
    task.createdAt,
    task.updatedAt,
    serverUpdatedAt,
    task.deletedAt ?? null
  );
}

/**
 * Pure SQL repository over Cloudflare D1.
 * Contains zero HTTP concepts and zero business rules.
 */
export function createTaskRepository(db) {
  return {
    SQL,

    /**
     * Atomically rolls over incomplete overdue tasks to todayDate and lists today's tasks.
     */
    async rolloverAndListToday({ todayDate, nowIso }) {
      const rolloverStmt = db.prepare(SQL.ROLLOVER_OVERDUE).bind(todayDate, nowIso);
      const listStmt = db.prepare(SQL.LIST_BY_DATE).bind(todayDate);

      const [rolloverResult, listResult] = await db.batch([rolloverStmt, listStmt]);
      return {
        rolledOverCount: rolloverResult?.meta?.changes ?? 0,
        rows: listResult?.results ?? [],
      };
    },

    async listByDate(dueDate) {
      const result = await db.prepare(SQL.LIST_BY_DATE).bind(dueDate).all();
      return result?.results ?? [];
    },

    async listUpcoming(afterDate) {
      const result = await db.prepare(SQL.LIST_UPCOMING).bind(afterDate).all();
      return result?.results ?? [];
    },

    async getById(id, { includeDeleted = false } = {}) {
      const query = includeDeleted ? SQL.GET_ANY_BY_ID : SQL.GET_ACTIVE_BY_ID;
      return db.prepare(query).bind(id).first();
    },

    async insertTask(task) {
      const insertStmt = bindTaskInsert(
        db.prepare(SQL.INSERT_TASK),
        task,
        task.serverUpdatedAt || task.updatedAt
      );
      const fetchStmt = db.prepare(SQL.GET_ACTIVE_BY_ID).bind(task.id);
      const [, fetchResult] = await db.batch([insertStmt, fetchStmt]);
      return fetchResult?.results?.[0] ?? null;
    },

    async updateTaskFields(id, fields, nowIso) {
      const setClauses = [];
      const values = [];

      for (const [key, column] of Object.entries(PATCH_COLUMN_MAP)) {
        if (fields[key] === undefined) continue;
        setClauses.push(`${column} = ?`);
        if (key === 'isStarred' || key === 'reminderFired') {
          values.push(fields[key] ? 1 : 0);
        } else {
          values.push(fields[key]);
        }
      }

      if (setClauses.length === 0) {
        return this.getById(id);
      }

      setClauses.push('updated_at = ?', 'server_updated_at = ?');
      values.push(nowIso, nowIso, id);

      const updateSql = `
        UPDATE tasks
        SET ${setClauses.join(', ')}
        WHERE id = ?
          AND deleted_at IS NULL
      `;

      const updateStmt = db.prepare(updateSql).bind(...values);
      const fetchStmt = db.prepare(SQL.GET_ACTIVE_BY_ID).bind(id);
      const [updateResult, fetchResult] = await db.batch([updateStmt, fetchStmt]);

      if ((updateResult?.meta?.changes ?? 0) === 0) {
        return null;
      }
      return fetchResult?.results?.[0] ?? null;
    },

    async toggleTaskDone(id, { expectedIsDone, isDone, doneAt, nowIso }) {
      const updateStmt = db
        .prepare(SQL.TOGGLE_DONE_GUARDED)
        .bind(isDone ? 1 : 0, doneAt ?? null, nowIso, id, expectedIsDone ? 1 : 0);
      const fetchStmt = db.prepare(SQL.GET_ACTIVE_BY_ID).bind(id);
      const [updateResult, fetchResult] = await db.batch([updateStmt, fetchStmt]);

      return {
        updatedChanges: updateResult?.meta?.changes ?? 0,
        row: fetchResult?.results?.[0] ?? null,
      };
    },

    /**
     * Atomically marks an open recurring task done (guarded by is_done = 0)
     * and inserts its next occurrence ONLY if the update modified 1 row.
     */
    async completeRecurringAndSpawnNext({ currentId, doneAt, nowIso, nextTask }) {
      const markDoneStmt = db
        .prepare(SQL.MARK_DONE_IF_OPEN)
        .bind(doneAt, nowIso, currentId);
      const insertNextStmt = bindTaskInsert(
        db.prepare(SQL.INSERT_NEXT_IF_PREV_CHANGED),
        nextTask,
        nowIso
      );
      const fetchCurrentStmt = db.prepare(SQL.GET_ACTIVE_BY_ID).bind(currentId);
      const fetchNextStmt = db.prepare(SQL.GET_ACTIVE_BY_ID).bind(nextTask.id);

      const [doneRes, insertRes, currentRes, nextRes] = await db.batch([
        markDoneStmt,
        insertNextStmt,
        fetchCurrentStmt,
        fetchNextStmt,
      ]);

      return {
        updatedChanges: doneRes?.meta?.changes ?? 0,
        insertedChanges: insertRes?.meta?.changes ?? 0,
        currentRow: currentRes?.results?.[0] ?? null,
        nextRow: nextRes?.results?.[0] ?? null,
      };
    },

    async softDelete(id, nowIso) {
      const res = await db.prepare(SQL.SOFT_DELETE).bind(nowIso, id).run();
      return res?.meta?.changes ?? 0;
    },

    async restore(id, nowIso) {
      const restoreStmt = db.prepare(SQL.RESTORE).bind(nowIso, id);
      const fetchStmt = db.prepare(SQL.GET_ACTIVE_BY_ID).bind(id);
      const [restoreRes, fetchRes] = await db.batch([restoreStmt, fetchStmt]);

      if ((restoreRes?.meta?.changes ?? 0) === 0) {
        return null;
      }
      return fetchRes?.results?.[0] ?? null;
    },

    async clearCompleted({ dueDate, nowIso }) {
      const stmt = dueDate
        ? db.prepare(SQL.CLEAR_COMPLETED_FOR_DATE).bind(nowIso, dueDate)
        : db.prepare(SQL.CLEAR_ALL_COMPLETED).bind(nowIso);
      const res = await stmt.run();
      return res?.meta?.changes ?? 0;
    },

    async reorderTasks(orderedIds, nowIso) {
      if (orderedIds.length === 0) return 0;

      const baseStmt = db.prepare(SQL.REORDER_ONE);
      const statements = orderedIds.map((id, index) =>
        baseStmt.bind(index, nowIso, id)
      );
      const results = await db.batch(statements);
      return results.reduce((sum, r) => sum + (r?.meta?.changes ?? 0), 0);
    },

    async listChangesSince(sinceCursor, limit = 500) {
      const { sinceIso, sinceId } = parseSinceCursor(sinceCursor);
      const result = await db
        .prepare(SQL.LIST_CHANGES_SINCE)
        .bind(sinceIso, sinceId, limit)
        .all();
      return result?.results ?? [];
    },

    /**
     * Atomically applies a batch of client sync changes with Last-Write-Wins semantics
     * on client `updated_at`, stamping `server_updated_at` with `serverNowIso`
     * so offline edits always propagate to other devices polling by server cursor.
     */
    async applySyncBatch({ changes, sinceCursor, serverNowIso, limit = 500 }) {
      const baseUpsert = db.prepare(SQL.UPSERT_SYNC_LWW);
      const statements = changes.map((task) =>
        baseUpsert.bind(
          task.id,
          task.title,
          task.isDone ? 1 : 0,
          task.isStarred ? 1 : 0,
          task.dueDate,
          task.originDate,
          task.repeatRule,
          task.reminderAt ?? null,
          task.reminderFired ? 1 : 0,
          task.sortOrder ?? 0,
          task.doneAt ?? null,
          task.createdAt,
          task.updatedAt,
          serverNowIso,
          task.deletedAt ?? null
        )
      );

      const { sinceIso: cursorIso, sinceId } = parseSinceCursor(sinceCursor);
      statements.push(
        db.prepare(SQL.LIST_CHANGES_SINCE).bind(cursorIso, sinceId, limit)
      );

      const results = await db.batch(statements);
      const deltaResult = results[results.length - 1];
      const appliedCount = results
        .slice(0, -1)
        .reduce((sum, r) => sum + (r?.meta?.changes ?? 0), 0);

      return {
        appliedCount,
        rows: deltaResult?.results ?? [],
      };
    },
  };
}
