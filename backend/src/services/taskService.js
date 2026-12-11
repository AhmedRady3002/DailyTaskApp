import {
  NotFoundError,
  REPEAT_RULES,
  TASK_SCOPES,
  ValidationError,
  computeNextRepeatDate,
  formatDateUtc,
  mapRowToTask,
  shiftReminderToDate,
} from '../models/task.js';

/**
 * Business logic layer for DailyTasks scoped per authenticated userId.
 */
export function createTaskService({
  repository,
  clock = () => new Date(),
  idGenerator = () => crypto.randomUUID(),
}) {
  function currentIso() {
    return clock().toISOString();
  }

  function currentDateStr() {
    return formatDateUtc(clock());
  }

  function resolveSyncCursor(rows, limit, now) {
    if (rows.length >= limit && rows.length > 0) {
      const last = rows[rows.length - 1];
      return last.server_updated_at ? `${last.server_updated_at}|${last.id}` : now;
    }
    return now;
  }

  return {
    async getTasks(userId, { scope = TASK_SCOPES.TODAY, date } = {}) {
      const todayDate = date || currentDateStr();

      if (scope === TASK_SCOPES.TODAY) {
        const { rolledOverCount, rows } = await repository.rolloverAndListToday(
          userId,
          { todayDate, nowIso: currentIso() }
        );
        return {
          scope,
          date: todayDate,
          rolledOverCount,
          tasks: rows.map(mapRowToTask),
        };
      }

      if (scope === TASK_SCOPES.UPCOMING) {
        const rows = await repository.listUpcoming(userId, todayDate);
        return {
          scope,
          date: todayDate,
          rolledOverCount: 0,
          tasks: rows.map(mapRowToTask),
        };
      }

      if (scope === TASK_SCOPES.DATE) {
        if (!date) {
          throw new ValidationError('Query parameter "date" is required when scope=date');
        }
        const rows = await repository.listByDate(userId, date);
        return {
          scope,
          date,
          rolledOverCount: 0,
          tasks: rows.map(mapRowToTask),
        };
      }

      throw new ValidationError(`Unsupported scope: ${scope}`);
    },

    async createTask(userId, input) {
      const now = currentIso();
      const todayDate = input.todayDate || currentDateStr();
      const dueDate = input.dueDate || todayDate;

      const taskRecord = {
        id: input.id || idGenerator(),
        title: input.title.trim(),
        isDone: Boolean(input.isDone),
        isStarred: Boolean(input.isStarred),
        dueDate,
        originDate: input.originDate || dueDate,
        repeatRule: input.repeatRule || REPEAT_RULES.NONE,
        reminderAt: input.reminderAt ?? null,
        reminderFired: Boolean(input.reminderFired),
        sortOrder: input.sortOrder ?? null,
        doneAt: input.isDone ? now : null,
        createdAt: now,
        updatedAt: now,
        serverUpdatedAt: now,
        deletedAt: null,
      };

      const inserted = await repository.insertTask(userId, taskRecord);
      return mapRowToTask(inserted);
    },

    async updateTask(userId, id, patch) {
      const existing = await repository.getById(userId, id);
      if (!existing) {
        throw new NotFoundError(`Task "${id}" not found`);
      }

      const normalizedPatch = { ...patch };
      if (normalizedPatch.title !== undefined) {
        normalizedPatch.title = normalizedPatch.title.trim();
      }
      if (
        normalizedPatch.dueDate !== undefined &&
        normalizedPatch.dueDate !== existing.due_date &&
        normalizedPatch.reminderFired === undefined
      ) {
        normalizedPatch.reminderFired = false;
      }

      const updated = await repository.updateTaskFields(
        userId,
        id,
        normalizedPatch,
        currentIso()
      );
      if (!updated) {
        throw new NotFoundError(`Task "${id}" not found`);
      }
      return mapRowToTask(updated);
    },

    async toggleTask(userId, id, { todayDate } = {}) {
      const existing = await repository.getById(userId, id);
      if (!existing) {
        throw new NotFoundError(`Task "${id}" not found`);
      }

      const now = currentIso();
      const referenceDate = todayDate || currentDateStr();
      const existingIsDone = Boolean(existing.is_done);
      const nextIsDone = !existingIsDone;

      if (nextIsDone && existing.repeat_rule !== REPEAT_RULES.NONE) {
        const nextDueDate = computeNextRepeatDate(
          existing.due_date,
          existing.repeat_rule,
          referenceDate
        );
        const nextReminderAt = shiftReminderToDate(
          existing.reminder_at,
          existing.due_date,
          nextDueDate
        );

        const nextTask = {
          id: idGenerator(),
          title: existing.title,
          isDone: false,
          isStarred: Boolean(existing.is_starred),
          dueDate: nextDueDate,
          originDate: nextDueDate,
          repeatRule: existing.repeat_rule,
          reminderAt: nextReminderAt,
          reminderFired: false,
          sortOrder: existing.sort_order,
          doneAt: null,
          createdAt: now,
          updatedAt: now,
          serverUpdatedAt: now,
          deletedAt: null,
        };

        const { updatedChanges, currentRow, nextRow } =
          await repository.completeRecurringAndSpawnNext(userId, {
            currentId: id,
            doneAt: now,
            nowIso: now,
            nextTask,
          });

        if (!currentRow) {
          throw new NotFoundError(`Task "${id}" not found`);
        }

        return {
          task: mapRowToTask(currentRow),
          spawnedTask: updatedChanges === 1 && nextRow ? mapRowToTask(nextRow) : null,
        };
      }

      const { row } = await repository.toggleTaskDone(userId, id, {
        expectedIsDone: existingIsDone,
        isDone: nextIsDone,
        doneAt: nextIsDone ? now : null,
        nowIso: now,
      });

      if (!row) {
        throw new NotFoundError(`Task "${id}" not found`);
      }

      return {
        task: mapRowToTask(row),
        spawnedTask: null,
      };
    },

    async deleteTask(userId, id) {
      const now = currentIso();
      const changes = await repository.softDelete(userId, id, now);
      if (changes === 0) {
        throw new NotFoundError(`Task "${id}" not found`);
      }
      return { id, deletedAt: now };
    },

    async restoreTask(userId, id) {
      const restored = await repository.restore(userId, id, currentIso());
      if (!restored) {
        throw new NotFoundError(`Deleted task "${id}" not found`);
      }
      return mapRowToTask(restored);
    },

    async reorderTasks(userId, orderedIds) {
      const updatedCount = await repository.reorderTasks(
        userId,
        orderedIds,
        currentIso()
      );
      return { updatedCount };
    },

    async clearCompleted(userId, { dueDate } = {}) {
      const clearedCount = await repository.clearCompleted(userId, {
        dueDate: dueDate ?? null,
        nowIso: currentIso(),
      });
      return { clearedCount };
    },

    async pullSync(userId, { since = '', limit = 500 } = {}) {
      const now = currentIso();
      const rows = await repository.listChangesSince(userId, since, limit);
      return {
        serverTime: now,
        syncCursor: resolveSyncCursor(rows, limit, now),
        tasks: rows.map(mapRowToTask),
      };
    },

    async pushAndPullSync(userId, { since = '', changes = [], limit = 500 } = {}) {
      const now = currentIso();
      const normalized = changes.map((item) => ({
        id: item.id,
        title: item.title.trim(),
        isDone: Boolean(item.isDone),
        isStarred: Boolean(item.isStarred),
        dueDate: item.dueDate,
        originDate: item.originDate || item.dueDate,
        repeatRule: item.repeatRule || REPEAT_RULES.NONE,
        reminderAt: item.reminderAt ?? null,
        reminderFired: Boolean(item.reminderFired),
        sortOrder: Number.isInteger(item.sortOrder) ? item.sortOrder : 0,
        doneAt: item.doneAt ?? null,
        createdAt: item.createdAt || now,
        updatedAt: item.updatedAt || now,
        deletedAt: item.deletedAt ?? null,
      }));

      const { appliedCount, rows } = await repository.applySyncBatch(userId, {
        changes: normalized,
        sinceCursor: since,
        serverNowIso: now,
        limit,
      });

      return {
        serverTime: now,
        syncCursor: resolveSyncCursor(rows, limit, now),
        appliedCount,
        tasks: rows.map(mapRowToTask),
      };
    },
  };
}
