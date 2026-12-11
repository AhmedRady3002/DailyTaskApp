export const REPEAT_RULES = Object.freeze({
  NONE: 'none',
  DAILY: 'daily',
  WEEKDAYS: 'weekdays',
});

export const VALID_REPEAT_RULES = new Set(Object.values(REPEAT_RULES));

export const TASK_SCOPES = Object.freeze({
  TODAY: 'today',
  UPCOMING: 'upcoming',
  DATE: 'date',
});

export const VALID_TASK_SCOPES = new Set(Object.values(TASK_SCOPES));

export class AppError extends Error {
  constructor(message, status = 500, code = 'INTERNAL_ERROR') {
    super(message);
    this.name = this.constructor.name;
    this.status = status;
    this.code = code;
  }
}

export class ValidationError extends AppError {
  constructor(message) {
    super(message, 400, 'VALIDATION_ERROR');
  }
}

export class NotFoundError extends AppError {
  constructor(message = 'Task not found') {
    super(message, 404, 'NOT_FOUND');
  }
}

export class UnauthorizedError extends AppError {
  constructor(message = 'Unauthorized') {
    super(message, 401, 'UNAUTHORIZED');
  }
}

export class ConflictError extends AppError {
  constructor(message = 'Conflict', code = 'CONFLICT') {
    super(message, 409, code);
  }
}

const DATE_PATTERN = /^(\d{4})-(\d{2})-(\d{2})$/;
const MS_PER_DAY = 86_400_000;

/**
 * Validates strict YYYY-MM-DD calendar dates (rejects e.g. 2026-02-30).
 */
export function isValidDateStr(value) {
  if (typeof value !== 'string') return false;
  const match = DATE_PATTERN.exec(value);
  if (!match) return false;

  const year = Number(match[1]);
  const month = Number(match[2]);
  const day = Number(match[3]);
  const utc = new Date(Date.UTC(year, month - 1, day));

  return (
    utc.getUTCFullYear() === year &&
    utc.getUTCMonth() === month - 1 &&
    utc.getUTCDate() === day
  );
}

/**
 * Formats a Date into YYYY-MM-DD using UTC fields.
 */
export function formatDateUtc(date) {
  const year = String(date.getUTCFullYear()).padStart(4, '0');
  const month = String(date.getUTCMonth() + 1).padStart(2, '0');
  const day = String(date.getUTCDate()).padStart(2, '0');
  return `${year}-${month}-${day}`;
}

/**
 * Parses a valid YYYY-MM-DD string into a UTC midnight Date.
 */
export function parseDateUtc(dateStr) {
  if (!isValidDateStr(dateStr)) {
    throw new ValidationError(`Invalid date format: ${dateStr}`);
  }
  const [year, month, day] = dateStr.split('-').map(Number);
  return new Date(Date.UTC(year, month - 1, day));
}

/**
 * Adds signed days to a YYYY-MM-DD string using UTC calendar math.
 */
export function addDaysToDateStr(dateStr, days) {
  const date = parseDateUtc(dateStr);
  date.setUTCDate(date.getUTCDate() + days);
  return formatDateUtc(date);
}

/**
 * Computes the next due date for a recurring task.
 * 'weekdays' schedules Monday-Friday (skipping Saturday=6 and Sunday=0).
 */
export function computeNextRepeatDate(currentDueDate, repeatRule, referenceDateStr) {
  if (repeatRule === REPEAT_RULES.NONE) {
    return null;
  }

  const baseDate =
    referenceDateStr && currentDueDate < referenceDateStr
      ? referenceDateStr
      : currentDueDate;

  if (repeatRule === REPEAT_RULES.DAILY) {
    return addDaysToDateStr(baseDate, 1);
  }

  if (repeatRule === REPEAT_RULES.WEEKDAYS) {
    let candidate = addDaysToDateStr(baseDate, 1);
    while (true) {
      const dayOfWeek = parseDateUtc(candidate).getUTCDay();
      if (dayOfWeek !== 0 && dayOfWeek !== 6) {
        return candidate;
      }
      candidate = addDaysToDateStr(candidate, 1);
    }
  }

  throw new ValidationError(`Unsupported repeat rule: ${repeatRule}`);
}

/**
 * Shifts an ISO reminder timestamp by the exact day delta between currentDueDate
 * and targetDateStr so local times near UTC midnight never skip an extra day.
 */
export function shiftReminderToDate(reminderAt, currentDueDate, targetDateStr) {
  if (!reminderAt) return null;
  const parsedMs = Date.parse(reminderAt);
  if (Number.isNaN(parsedMs)) return null;

  const deltaDays = Math.round(
    (parseDateUtc(targetDateStr).getTime() - parseDateUtc(currentDueDate).getTime()) /
      MS_PER_DAY
  );
  return new Date(parsedMs + deltaDays * MS_PER_DAY).toISOString();
}

/**
 * Maps a raw SQLite/D1 row to an API Task DTO.
 */
export function mapRowToTask(row) {
  if (!row) return null;

  const task = {
    id: row.id,
    title: row.title,
    isDone: Boolean(row.is_done),
    isStarred: Boolean(row.is_starred),
    dueDate: row.due_date,
    originDate: row.origin_date,
    repeatRule: row.repeat_rule,
    reminderAt: row.reminder_at ?? null,
    reminderFired: Boolean(row.reminder_fired),
    sortOrder: Number(row.sort_order ?? 0),
    doneAt: row.done_at ?? null,
    createdAt: row.created_at,
    updatedAt: row.updated_at,
  };

  if ('server_updated_at' in row) {
    task.serverUpdatedAt = row.server_updated_at;
  }

  if ('deleted_at' in row) {
    task.deletedAt = row.deleted_at ?? null;
  }

  return task;
}
