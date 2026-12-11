import {
  REPEAT_RULES,
  TASK_SCOPES,
  VALID_REPEAT_RULES,
  VALID_TASK_SCOPES,
  ValidationError,
  isValidDateStr,
} from '../models/task.js';

const MAX_TITLE_LENGTH = 2500;
const MAX_ID_LENGTH = 100;
const MAX_SYNC_BATCH = 500;

function assertNonEmptyId(id, label = 'id') {
  if (typeof id !== 'string' || id.trim().length === 0 || id.length > MAX_ID_LENGTH) {
    throw new ValidationError(`Invalid ${label}`);
  }
  return id.trim();
}

function assertValidTitle(title) {
  if (typeof title !== 'string' || title.trim().length === 0) {
    throw new ValidationError('title must be a non-empty string');
  }
  if (title.trim().length > MAX_TITLE_LENGTH) {
    throw new ValidationError(`title cannot exceed ${MAX_TITLE_LENGTH} characters`);
  }
  return title.trim();
}

/**
 * Validates and normalizes an ISO 8601 timestamp to canonical UTC `.toISOString()`.
 */
function parseIsoTimestamp(raw, errorMessage) {
  const parsedMs = Date.parse(raw);
  if (Number.isNaN(parsedMs)) {
    throw new ValidationError(errorMessage);
  }
  return new Date(parsedMs).toISOString();
}

function normalizeOptionalIsoTimestamp(value, fieldName) {
  if (value === null || value === undefined) return null;
  if (typeof value !== 'string') {
    throw new ValidationError(`${fieldName} must be a valid ISO timestamp or null`);
  }
  return parseIsoTimestamp(
    value,
    `${fieldName} must be a valid ISO timestamp or null`
  );
}

function normalizeOptionalSinceCursor(value) {
  if (value === null || value === undefined || value === '') return '';
  if (typeof value !== 'string') {
    throw new ValidationError('since must be a valid ISO timestamp');
  }
  const sepIdx = value.indexOf('|');
  if (sepIdx !== -1) {
    const iso = parseIsoTimestamp(
      value.slice(0, sepIdx),
      'since must be a valid ISO timestamp'
    );
    const id = assertNonEmptyId(value.slice(sepIdx + 1), 'since cursor id');
    return `${iso}|${id}`;
  }
  return parseIsoTimestamp(value, 'since must be a valid ISO timestamp');
}

function assertRepeatRule(value) {
  if (value === undefined) return REPEAT_RULES.NONE;
  if (!VALID_REPEAT_RULES.has(value)) {
    throw new ValidationError('repeatRule must be one of: none, daily, weekdays');
  }
  return value;
}

export function validateListTasksQuery(searchParams) {
  const scope = searchParams.get('scope') || TASK_SCOPES.TODAY;
  if (!VALID_TASK_SCOPES.has(scope)) {
    throw new ValidationError('scope must be one of: today, upcoming, date');
  }

  const date = searchParams.get('date');
  if (date !== null && !isValidDateStr(date)) {
    throw new ValidationError('date must be in YYYY-MM-DD format');
  }
  if (scope === TASK_SCOPES.DATE && !date) {
    throw new ValidationError('date is required when scope=date');
  }

  return { scope, date: date || undefined };
}

export function validateCreateTaskBody(body) {
  if (!body || typeof body !== 'object' || Array.isArray(body)) {
    throw new ValidationError('Request body must be a JSON object');
  }

  const title = assertValidTitle(body.title);
  const id = body.id !== undefined ? assertNonEmptyId(body.id, 'id') : undefined;

  if (body.dueDate !== undefined && !isValidDateStr(body.dueDate)) {
    throw new ValidationError('dueDate must be in YYYY-MM-DD format');
  }
  if (body.originDate !== undefined && !isValidDateStr(body.originDate)) {
    throw new ValidationError('originDate must be in YYYY-MM-DD format');
  }
  if (body.todayDate !== undefined && !isValidDateStr(body.todayDate)) {
    throw new ValidationError('todayDate must be in YYYY-MM-DD format');
  }
  if (
    body.sortOrder !== undefined &&
    body.sortOrder !== null &&
    !Number.isInteger(body.sortOrder)
  ) {
    throw new ValidationError('sortOrder must be an integer');
  }

  return {
    id,
    title,
    isStarred: Boolean(body.isStarred),
    isDone: Boolean(body.isDone),
    dueDate: body.dueDate,
    originDate: body.originDate,
    todayDate: body.todayDate,
    repeatRule: assertRepeatRule(body.repeatRule),
    reminderAt: normalizeOptionalIsoTimestamp(body.reminderAt, 'reminderAt'),
    reminderFired: Boolean(body.reminderFired),
    sortOrder: body.sortOrder ?? undefined,
  };
}

export function validatePatchTaskBody(body) {
  if (!body || typeof body !== 'object' || Array.isArray(body)) {
    throw new ValidationError('Request body must be a JSON object');
  }

  const patch = {};

  if (body.title !== undefined) {
    patch.title = assertValidTitle(body.title);
  }
  if (body.isStarred !== undefined) {
    if (typeof body.isStarred !== 'boolean') {
      throw new ValidationError('isStarred must be a boolean');
    }
    patch.isStarred = body.isStarred;
  }
  if (body.dueDate !== undefined) {
    if (!isValidDateStr(body.dueDate)) {
      throw new ValidationError('dueDate must be in YYYY-MM-DD format');
    }
    patch.dueDate = body.dueDate;
  }
  if (body.repeatRule !== undefined) {
    patch.repeatRule = assertRepeatRule(body.repeatRule);
  }
  if (body.reminderAt !== undefined) {
    patch.reminderAt = normalizeOptionalIsoTimestamp(body.reminderAt, 'reminderAt');
  }
  if (body.reminderFired !== undefined) {
    if (typeof body.reminderFired !== 'boolean') {
      throw new ValidationError('reminderFired must be a boolean');
    }
    patch.reminderFired = body.reminderFired;
  }
  if (body.sortOrder !== undefined) {
    if (!Number.isInteger(body.sortOrder)) {
      throw new ValidationError('sortOrder must be an integer');
    }
    patch.sortOrder = body.sortOrder;
  }

  if (Object.keys(patch).length === 0) {
    throw new ValidationError('At least one updatable field must be provided');
  }

  return patch;
}

export function validateToggleBody(body) {
  if (body === undefined || body === null) {
    return {};
  }
  if (typeof body !== 'object' || Array.isArray(body)) {
    throw new ValidationError('Request body must be a JSON object');
  }
  if (body.date !== undefined && !isValidDateStr(body.date)) {
    throw new ValidationError('date must be in YYYY-MM-DD format');
  }
  return { todayDate: body.date };
}

export function validateReorderBody(body) {
  if (!body || typeof body !== 'object' || !Array.isArray(body.ids)) {
    throw new ValidationError('ids must be a non-empty array');
  }
  if (body.ids.length === 0 || body.ids.length > MAX_SYNC_BATCH) {
    throw new ValidationError(`ids length must be between 1 and ${MAX_SYNC_BATCH}`);
  }

  const seen = new Set();
  const ids = body.ids.map((rawId) => {
    const id = assertNonEmptyId(rawId, 'task id');
    if (seen.has(id)) {
      throw new ValidationError(`Duplicate task id in reorder: ${id}`);
    }
    seen.add(id);
    return id;
  });

  return { ids };
}

export function validateClearCompletedBody(body) {
  if (body === undefined || body === null) {
    return {};
  }
  if (typeof body !== 'object' || Array.isArray(body)) {
    throw new ValidationError('Request body must be a JSON object');
  }
  if (body.date !== undefined && body.date !== null && !isValidDateStr(body.date)) {
    throw new ValidationError('date must be in YYYY-MM-DD format');
  }
  return { dueDate: body.date || undefined };
}

export function validatePullSyncQuery(searchParams) {
  const since = normalizeOptionalSinceCursor(searchParams.get('since'));

  const rawLimit = searchParams.get('limit');
  let limit = MAX_SYNC_BATCH;
  if (rawLimit !== null) {
    const parsed = Number(rawLimit);
    if (!Number.isInteger(parsed) || parsed < 1 || parsed > 1000) {
      throw new ValidationError('limit must be an integer between 1 and 1000');
    }
    limit = parsed;
  }

  return { since, limit };
}

export function validatePushSyncBody(body) {
  if (!body || typeof body !== 'object' || Array.isArray(body)) {
    throw new ValidationError('Request body must be a JSON object');
  }

  const since = normalizeOptionalSinceCursor(body.since ?? '');

  if (!Array.isArray(body.changes)) {
    throw new ValidationError('changes must be an array');
  }
  if (body.changes.length > MAX_SYNC_BATCH) {
    throw new ValidationError(`changes cannot exceed ${MAX_SYNC_BATCH} items`);
  }

  const changes = body.changes.map((item, idx) => {
    if (!item || typeof item !== 'object' || Array.isArray(item)) {
      throw new ValidationError(`changes[${idx}] must be an object`);
    }
    const id = assertNonEmptyId(item.id, `changes[${idx}].id`);
    const title = assertValidTitle(item.title);
    if (!isValidDateStr(item.dueDate)) {
      throw new ValidationError(`changes[${idx}].dueDate must be YYYY-MM-DD`);
    }
    if (item.originDate !== undefined && !isValidDateStr(item.originDate)) {
      throw new ValidationError(`changes[${idx}].originDate must be YYYY-MM-DD`);
    }

    return {
      id,
      title,
      isDone: Boolean(item.isDone),
      isStarred: Boolean(item.isStarred),
      dueDate: item.dueDate,
      originDate: item.originDate || item.dueDate,
      repeatRule: assertRepeatRule(item.repeatRule),
      reminderAt: normalizeOptionalIsoTimestamp(
        item.reminderAt,
        `changes[${idx}].reminderAt`
      ),
      reminderFired: Boolean(item.reminderFired),
      sortOrder: Number.isInteger(item.sortOrder) ? item.sortOrder : 0,
      doneAt: normalizeOptionalIsoTimestamp(item.doneAt, `changes[${idx}].doneAt`),
      createdAt: normalizeOptionalIsoTimestamp(
        item.createdAt,
        `changes[${idx}].createdAt`
      ),
      updatedAt: normalizeOptionalIsoTimestamp(
        item.updatedAt,
        `changes[${idx}].updatedAt`
      ),
      deletedAt: normalizeOptionalIsoTimestamp(
        item.deletedAt,
        `changes[${idx}].deletedAt`
      ),
    };
  });

  return { since, changes };
}

export function validateAuthCredentialsBody(body) {
  if (!body || typeof body !== 'object' || Array.isArray(body)) {
    throw new ValidationError('Request body must be a JSON object');
  }

  if (typeof body.username !== 'string') {
    throw new ValidationError('username must be a string');
  }
  const username = body.username.trim();
  if (username.length < 3 || username.length > 32 || /\s/.test(username)) {
    throw new ValidationError(
      'username must be 3 to 32 non-whitespace characters'
    );
  }

  if (typeof body.password !== 'string') {
    throw new ValidationError('password must be a string');
  }
  if (body.password.length < 6 || body.password.length > 128) {
    throw new ValidationError('password must be between 6 and 128 characters');
  }

  return {
    username,
    password: body.password,
  };
}

export function validateTaskIdParam(rawId) {
  let decoded;
  try {
    decoded = decodeURIComponent(rawId);
  } catch {
    throw new ValidationError('Invalid task id encoding');
  }
  return assertNonEmptyId(decoded, 'task id');
}
