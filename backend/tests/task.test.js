import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { DatabaseSync } from 'node:sqlite';

import { createApp } from '../src/app.js';
import { createTaskRepository } from '../src/repositories/taskRepository.js';
import {
  REPEAT_RULES,
  computeNextRepeatDate,
  shiftReminderToDate,
} from '../src/models/task.js';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const MIGRATION_SQL = fs.readFileSync(
  path.resolve(__dirname, '../migrations/0001_init.sql'),
  'utf8'
);

/**
 * Minimal D1-compatible shim over Node's built-in node:sqlite DatabaseSync.
 * Enforces atomic BEGIN IMMEDIATE ... COMMIT / ROLLBACK semantics in batch().
 */
function createD1Shim(sqliteDb) {
  function makeBoundStatement(sql, params = []) {
    return {
      _sql: sql,
      _params: params,
      bind(...nextParams) {
        return makeBoundStatement(sql, nextParams);
      },
      async all() {
        const stmt = sqliteDb.prepare(sql);
        const results = stmt.all(...params);
        return { success: true, results, meta: { changes: 0 } };
      },
      async first() {
        const stmt = sqliteDb.prepare(sql);
        const row = stmt.get(...params);
        return row ?? null;
      },
      async run() {
        const stmt = sqliteDb.prepare(sql);
        const info = stmt.run(...params);
        return {
          success: true,
          results: [],
          meta: {
            changes: Number(info.changes ?? 0),
            last_row_id: Number(info.lastInsertRowid ?? 0),
          },
        };
      },
    };
  }

  return {
    prepare(sql) {
      return makeBoundStatement(sql, []);
    },
    async batch(statements) {
      sqliteDb.exec('BEGIN IMMEDIATE');
      try {
        const results = [];
        for (const bound of statements) {
          const stmt = sqliteDb.prepare(bound._sql);
          const upper = bound._sql.trimStart().toUpperCase();
          if (upper.startsWith('SELECT') || upper.startsWith('EXPLAIN')) {
            const rows = stmt.all(...bound._params);
            results.push({ success: true, results: rows, meta: { changes: 0 } });
          } else {
            const info = stmt.run(...bound._params);
            results.push({
              success: true,
              results: [],
              meta: {
                changes: Number(info.changes ?? 0),
                last_row_id: Number(info.lastInsertRowid ?? 0),
              },
            });
          }
        }
        sqliteDb.exec('COMMIT');
        return results;
      } catch (err) {
        sqliteDb.exec('ROLLBACK');
        throw err;
      }
    },
  };
}

function setupTestEnv(initialIso = '2026-04-10T09:00:00.000Z') {
  const sqliteDb = new DatabaseSync(':memory:');
  sqliteDb.exec(MIGRATION_SQL);
  const d1 = createD1Shim(sqliteDb);

  let currentMs = Date.parse(initialIso);
  let seq = 1;
  const clock = () => {
    currentMs += 1000;
    return new Date(currentMs);
  };
  const idGenerator = () => `task-${seq++}`;

  const handler = createApp(d1, { clock, idGenerator });
  const repository = createTaskRepository(d1);

  async function api(urlPath, { method = 'GET', body, token, envToken } = {}) {
    const headers = {};
    if (body !== undefined) headers['Content-Type'] = 'application/json';
    if (token) headers.Authorization = `Bearer ${token}`;

    const req = new Request(`https://api.example.com${urlPath}`, {
      method,
      headers,
      body: body !== undefined ? JSON.stringify(body) : undefined,
    });
    const res = await handler(req, envToken ? { API_TOKEN: envToken } : {});
    const text = await res.text();
    const json = text ? JSON.parse(text) : null;
    return { status: res.status, headers: res.headers, json };
  }

  return { sqliteDb, d1, handler, repository, api };
}

test('health endpoint and CORS preflight work', async () => {
  const { handler } = setupTestEnv();

  const preflight = await handler(
    new Request('https://api.example.com/api/tasks', { method: 'OPTIONS' })
  );
  assert.equal(preflight.status, 204);
  assert.equal(preflight.headers.get('Access-Control-Allow-Origin'), '*');

  const health = await handler(
    new Request('https://api.example.com/health', { method: 'GET' })
  );
  assert.equal(health.status, 200);
  const payload = await health.json();
  assert.equal(payload.ok, true);
});

test('Bearer API_TOKEN auth protects /api/* with constant-time check while leaving /health open', async () => {
  const { handler } = setupTestEnv();
  const env = { API_TOKEN: 'top-secret-token' };

  const healthRes = await handler(
    new Request('https://api.example.com/health'),
    env
  );
  assert.equal(healthRes.status, 200);

  const unauthRes = await handler(
    new Request('https://api.example.com/api/tasks'),
    env
  );
  assert.equal(unauthRes.status, 401);

  const wrongRes = await handler(
    new Request('https://api.example.com/api/tasks', {
      headers: { Authorization: 'Bearer top-secret-tokeN' },
    }),
    env
  );
  assert.equal(wrongRes.status, 401);

  const shortRes = await handler(
    new Request('https://api.example.com/api/tasks', {
      headers: { Authorization: 'Bearer short' },
    }),
    env
  );
  assert.equal(shortRes.status, 401);

  const okRes = await handler(
    new Request('https://api.example.com/api/tasks', {
      headers: { Authorization: 'Bearer top-secret-token' },
    }),
    env
  );
  assert.equal(okRes.status, 200);
});

test('malformed URL percent encoding in task id returns 400 ValidationError instead of 500', async () => {
  const { api } = setupTestEnv();
  const res = await api('/api/tasks/%E0%A4%A', {
    method: 'PATCH',
    body: { title: 'Test' },
  });
  assert.equal(res.status, 400);
  assert.equal(res.json.code, 'VALIDATION_ERROR');
});

test('today view rolls over overdue incomplete tasks and hides future tasks', async () => {
  const { api } = setupTestEnv('2026-04-10T08:00:00.000Z');

  await api('/api/tasks', {
    method: 'POST',
    body: {
      id: 'old-open',
      title: 'Overdue report',
      dueDate: '2026-04-09',
      reminderAt: '2026-04-09T09:00:00.000Z',
    },
  });
  await api('/api/tasks', {
    method: 'POST',
    body: {
      id: 'old-done',
      title: 'Yesterday finished',
      dueDate: '2026-04-09',
      isDone: true,
    },
  });
  await api('/api/tasks', {
    method: 'POST',
    body: {
      id: 'today-1',
      title: 'Today call',
      dueDate: '2026-04-10',
    },
  });
  await api('/api/tasks', {
    method: 'POST',
    body: {
      id: 'future-1',
      title: 'Tomorrow meeting',
      dueDate: '2026-04-11',
    },
  });

  const todayRes = await api('/api/tasks?scope=today&date=2026-04-10');
  assert.equal(todayRes.status, 200);
  assert.equal(todayRes.json.rolledOverCount, 1);

  const todayIds = todayRes.json.tasks.map((t) => t.id);
  assert.deepEqual(todayIds, ['old-open', 'today-1']);

  const rolled = todayRes.json.tasks.find((t) => t.id === 'old-open');
  assert.equal(rolled.dueDate, '2026-04-10');
  assert.equal(rolled.originDate, '2026-04-09');
  assert.equal(rolled.reminderAt, null);

  const upcomingRes = await api('/api/tasks?scope=upcoming&date=2026-04-10');
  assert.equal(upcomingRes.status, 200);
  assert.deepEqual(
    upcomingRes.json.tasks.map((t) => t.id),
    ['future-1']
  );

  const yesterdayRes = await api('/api/tasks?scope=date&date=2026-04-09');
  assert.equal(yesterdayRes.status, 200);
  assert.deepEqual(
    yesterdayRes.json.tasks.map((t) => t.id),
    ['old-done']
  );
});

test('priority star sorts starred tasks above normal tasks and completed at bottom', async () => {
  const { api } = setupTestEnv('2026-04-10T08:00:00.000Z');

  await api('/api/tasks', {
    method: 'POST',
    body: { id: 'a', title: 'Normal 1', dueDate: '2026-04-10', isStarred: false },
  });
  await api('/api/tasks', {
    method: 'POST',
    body: { id: 'b', title: 'Starred 1', dueDate: '2026-04-10', isStarred: true },
  });
  await api('/api/tasks', {
    method: 'POST',
    body: { id: 'c', title: 'Done Starred', dueDate: '2026-04-10', isStarred: true },
  });
  await api('/api/tasks/c/toggle', { method: 'POST', body: { date: '2026-04-10' } });

  const res = await api('/api/tasks?scope=today&date=2026-04-10');
  assert.deepEqual(
    res.json.tasks.map((t) => t.id),
    ['b', 'a', 'c']
  );
});

test('recurring daily and weekdays tasks complete atomically and preserve local reminder time across UTC midnight', async () => {
  assert.equal(computeNextRepeatDate('2026-04-10', REPEAT_RULES.WEEKDAYS, '2026-04-10'), '2026-04-13');
  assert.equal(computeNextRepeatDate('2026-04-10', REPEAT_RULES.DAILY, '2026-04-10'), '2026-04-11');

  // 01:00 AM UTC+2 on 2026-04-10 is 2026-04-09T23:00:00.000Z.
  // Shifting from 2026-04-10 to 2026-04-11 must yield 2026-04-10T23:00:00.000Z (NOT 2026-04-11T23:00:00.000Z).
  assert.equal(
    shiftReminderToDate('2026-04-09T23:00:00.000Z', '2026-04-10', '2026-04-11'),
    '2026-04-10T23:00:00.000Z'
  );
  assert.equal(
    shiftReminderToDate('2026-04-09T23:00:00.000Z', '2026-04-10', '2026-04-13'),
    '2026-04-12T23:00:00.000Z'
  );

  const { api } = setupTestEnv('2026-04-10T08:00:00.000Z');

  await api('/api/tasks', {
    method: 'POST',
    body: {
      id: 'standup',
      title: 'Team standup',
      dueDate: '2026-04-10',
      repeatRule: 'weekdays',
      isStarred: true,
      reminderAt: '2026-04-09T23:00:00.000Z',
    },
  });

  const toggleRes = await api('/api/tasks/standup/toggle', {
    method: 'POST',
    body: { date: '2026-04-10' },
  });
  assert.equal(toggleRes.status, 200);
  assert.equal(toggleRes.json.task.isDone, true);
  assert.ok(toggleRes.json.spawnedTask);
  assert.equal(toggleRes.json.spawnedTask.dueDate, '2026-04-13');
  assert.equal(toggleRes.json.spawnedTask.isStarred, true);
  assert.equal(toggleRes.json.spawnedTask.repeatRule, 'weekdays');
  assert.equal(toggleRes.json.spawnedTask.reminderAt, '2026-04-12T23:00:00.000Z');

  // Unchecking completed task does NOT spawn another duplicate
  const untoggleRes = await api('/api/tasks/standup/toggle', {
    method: 'POST',
    body: { date: '2026-04-10' },
  });
  assert.equal(untoggleRes.json.task.isDone, false);
  assert.equal(untoggleRes.json.spawnedTask, null);
});

test('recurring completion race guard prevents duplicate spawned tasks and orphaned inserts on deleted tasks', async () => {
  const { repository, api } = setupTestEnv('2026-04-10T08:00:00.000Z');

  await api('/api/tasks', {
    method: 'POST',
    body: {
      id: 'daily-race',
      title: 'Daily sync',
      dueDate: '2026-04-10',
      repeatRule: 'daily',
    },
  });

  const nextPayload = (id) => ({
    id,
    title: 'Daily sync',
    isDone: false,
    isStarred: false,
    dueDate: '2026-04-11',
    originDate: '2026-04-11',
    repeatRule: 'daily',
    reminderAt: null,
    reminderFired: false,
    sortOrder: 0,
    doneAt: null,
    createdAt: '2026-04-10T08:05:00.000Z',
    updatedAt: '2026-04-10T08:05:00.000Z',
    deletedAt: null,
  });

  // First completion succeeds (1 update, 1 insert)
  const first = await repository.completeRecurringAndSpawnNext({
    currentId: 'daily-race',
    doneAt: '2026-04-10T08:05:00.000Z',
    nowIso: '2026-04-10T08:05:00.000Z',
    nextTask: nextPayload('spawn-1'),
  });
  assert.equal(first.updatedChanges, 1);
  assert.equal(first.insertedChanges, 1);
  assert.ok(first.nextRow);

  // Second concurrent completion against already-done task MUST NOT insert spawn-2
  const second = await repository.completeRecurringAndSpawnNext({
    currentId: 'daily-race',
    doneAt: '2026-04-10T08:05:01.000Z',
    nowIso: '2026-04-10T08:05:01.000Z',
    nextTask: nextPayload('spawn-2'),
  });
  assert.equal(second.updatedChanges, 0);
  assert.equal(second.insertedChanges, 0);
  assert.equal(second.nextRow, null);

  // Deleted task cannot spawn an occurrence or be toggled
  await api('/api/tasks', {
    method: 'POST',
    body: {
      id: 'deleted-rec',
      title: 'Deleted recurring',
      dueDate: '2026-04-10',
      repeatRule: 'daily',
    },
  });
  await api('/api/tasks/deleted-rec', { method: 'DELETE' });

  const deletedAttempt = await repository.completeRecurringAndSpawnNext({
    currentId: 'deleted-rec',
    doneAt: '2026-04-10T08:06:00.000Z',
    nowIso: '2026-04-10T08:06:00.000Z',
    nextTask: nextPayload('spawn-orphan'),
  });
  assert.equal(deletedAttempt.updatedChanges, 0);
  assert.equal(deletedAttempt.insertedChanges, 0);
  assert.equal(await repository.getById('spawn-orphan'), null);

  const apiDeletedToggle = await api('/api/tasks/deleted-rec/toggle', {
    method: 'POST',
  });
  assert.equal(apiDeletedToggle.status, 404);
});

test('D1 batch transaction rolls back completely if second statement fails', async () => {
  const { repository, api } = setupTestEnv('2026-04-10T08:00:00.000Z');

  await api('/api/tasks', {
    method: 'POST',
    body: {
      id: 'rec-1',
      title: 'Atomic test',
      dueDate: '2026-04-10',
      repeatRule: 'daily',
    },
  });

  // Force a UNIQUE constraint failure by reusing existing id 'rec-1' for nextTask
  await assert.rejects(() =>
    repository.completeRecurringAndSpawnNext({
      currentId: 'rec-1',
      doneAt: '2026-04-10T10:00:00.000Z',
      nowIso: '2026-04-10T10:00:00.000Z',
      nextTask: {
        id: 'rec-1',
        title: 'Duplicate PK fails',
        isDone: false,
        isStarred: false,
        dueDate: '2026-04-11',
        originDate: '2026-04-11',
        repeatRule: 'daily',
        reminderAt: null,
        reminderFired: false,
        sortOrder: 0,
        doneAt: null,
        createdAt: '2026-04-10T10:00:00.000Z',
        updatedAt: '2026-04-10T10:00:00.000Z',
        deletedAt: null,
      },
    })
  );

  // Verify rec-1 was NOT marked done (rolled back cleanly)
  const row = await repository.getById('rec-1');
  assert.equal(row.is_done, 0);
  assert.equal(row.done_at, null);
});

test('edit, soft delete, undo restore, reorder, and clear-completed work cleanly', async () => {
  const { api } = setupTestEnv('2026-04-10T08:00:00.000Z');

  await api('/api/tasks', {
    method: 'POST',
    body: { id: 't1', title: 'First', dueDate: '2026-04-10' },
  });
  await api('/api/tasks', {
    method: 'POST',
    body: { id: 't2', title: 'Second', dueDate: '2026-04-10' },
  });

  const patchRes = await api('/api/tasks/t1', {
    method: 'PATCH',
    body: { title: 'First edited', isStarred: true },
  });
  assert.equal(patchRes.status, 200);
  assert.equal(patchRes.json.task.title, 'First edited');
  assert.equal(patchRes.json.task.isStarred, true);

  const delRes = await api('/api/tasks/t2', { method: 'DELETE' });
  assert.equal(delRes.status, 200);

  let today = await api('/api/tasks?scope=today&date=2026-04-10');
  assert.deepEqual(
    today.json.tasks.map((t) => t.id),
    ['t1']
  );

  const restoreRes = await api('/api/tasks/t2/restore', { method: 'POST' });
  assert.equal(restoreRes.status, 200);
  assert.equal(restoreRes.json.task.id, 't2');

  await api('/api/tasks/t1', { method: 'PATCH', body: { isStarred: false } });
  const reorderRes = await api('/api/tasks/reorder', {
    method: 'POST',
    body: { ids: ['t2', 't1'] },
  });
  assert.equal(reorderRes.status, 200);
  assert.equal(reorderRes.json.updatedCount, 2);

  today = await api('/api/tasks?scope=today&date=2026-04-10');
  assert.deepEqual(
    today.json.tasks.map((t) => t.id),
    ['t2', 't1']
  );

  await api('/api/tasks/t1/toggle', { method: 'POST', body: { date: '2026-04-10' } });
  const clearRes = await api('/api/tasks/clear-completed', {
    method: 'POST',
    body: { date: '2026-04-10' },
  });
  assert.equal(clearRes.status, 200);
  assert.equal(clearRes.json.clearedCount, 1);

  today = await api('/api/tasks?scope=today&date=2026-04-10');
  assert.deepEqual(
    today.json.tasks.map((t) => t.id),
    ['t2']
  );
});

test('server_updated_at delta sync propagates offline tasks with older updated_at and enforces UTC LWW', async () => {
  const { api } = setupTestEnv('2026-04-10T11:00:00.000Z');

  // Device A creates sync-1 and pulls initial sync cursor T1 (~11:00:02Z)
  await api('/api/tasks', {
    method: 'POST',
    body: { id: 'sync-1', title: 'Server newer', dueDate: '2026-04-10' },
  });
  const deviceAPull1 = await api('/api/tasks/sync');
  assert.equal(deviceAPull1.status, 200);
  const deviceACursor = deviceAPull1.json.syncCursor;
  const serverRow = deviceAPull1.json.tasks[0];

  // Device B was offline at 09:00:00+02:00 (07:00:00.000Z, BEFORE deviceACursor!)
  // and created 'offline-old-ts' while also trying to send a stale edit to sync-1.
  const offlineCreatedOffset = '2026-04-10T09:00:00+02:00'; // normalizes to 2026-04-10T07:00:00.000Z
  const syncRes = await api('/api/tasks/sync', {
    method: 'POST',
    body: {
      since: '',
      changes: [
        {
          ...serverRow,
          title: 'Stale client overwrite',
          updatedAt: '2026-04-10T06:00:00.000Z',
        },
        {
          id: 'offline-old-ts',
          title: 'Offline task created before Device A cursor',
          isDone: false,
          isStarred: true,
          dueDate: '2026-04-10',
          originDate: '2026-04-10',
          repeatRule: 'none',
          sortOrder: 0,
          createdAt: offlineCreatedOffset,
          updatedAt: offlineCreatedOffset,
          deletedAt: null,
        },
      ],
    },
  });

  assert.equal(syncRes.status, 200);
  assert.equal(syncRes.json.appliedCount, 1);

  const offlineOnServer = syncRes.json.tasks.find((t) => t.id === 'offline-old-ts');
  assert.ok(offlineOnServer);
  assert.equal(offlineOnServer.updatedAt, '2026-04-10T07:00:00.000Z');
  assert.ok(offlineOnServer.serverUpdatedAt > deviceACursor);

  // When Device A polls using its previous cursor, it MUST receive offline-old-ts
  // even though offline-old-ts.updatedAt < deviceACursor!
  const deviceAPull2 = await api(
    `/api/tasks/sync?since=${encodeURIComponent(deviceACursor)}`
  );
  assert.equal(deviceAPull2.status, 200);
  assert.deepEqual(
    deviceAPull2.json.tasks.map((t) => t.id),
    ['offline-old-ts']
  );

  // Verify stale overwrite did NOT touch sync-1
  const pullAll = await api('/api/tasks/sync');
  const sync1 = pullAll.json.tasks.find((t) => t.id === 'sync-1');
  assert.equal(sync1.title, 'Server newer');

  // Verify soft-delete propagation via delta sync
  const deleteTime = '2026-04-10T13:00:00.000Z';
  const delSync = await api('/api/tasks/sync', {
    method: 'POST',
    body: {
      since: deviceAPull2.json.syncCursor,
      changes: [
        {
          ...sync1,
          updatedAt: deleteTime,
          deletedAt: deleteTime,
        },
      ],
    },
  });
  assert.equal(delSync.status, 200);
  assert.equal(delSync.json.appliedCount, 1);
  assert.equal(delSync.json.tasks[0].deletedAt, deleteTime);
});

test('EXPLAIN QUERY PLAN verifies every core query uses an index (no full table SCAN)', () => {
  const { sqliteDb, repository } = setupTestEnv();
  const { SQL } = repository;

  const queriesWithParams = [
    { name: 'ROLLOVER_OVERDUE', sql: SQL.ROLLOVER_OVERDUE, params: ['2026-04-10', '2026-04-10T09:00:00.000Z'] },
    { name: 'LIST_BY_DATE', sql: SQL.LIST_BY_DATE, params: ['2026-04-10'] },
    { name: 'LIST_UPCOMING', sql: SQL.LIST_UPCOMING, params: ['2026-04-10'] },
    { name: 'GET_ACTIVE_BY_ID', sql: SQL.GET_ACTIVE_BY_ID, params: ['id-1'] },
    { name: 'GET_ANY_BY_ID', sql: SQL.GET_ANY_BY_ID, params: ['id-1'] },
    { name: 'TOGGLE_DONE_GUARDED', sql: SQL.TOGGLE_DONE_GUARDED, params: [1, '2026-04-10T09:00:00.000Z', '2026-04-10T09:00:00.000Z', 'id-1', 0] },
    { name: 'MARK_DONE_IF_OPEN', sql: SQL.MARK_DONE_IF_OPEN, params: ['2026-04-10T09:00:00.000Z', '2026-04-10T09:00:00.000Z', 'id-1'] },
    { name: 'SOFT_DELETE', sql: SQL.SOFT_DELETE, params: ['2026-04-10T09:00:00.000Z', 'id-1'] },
    { name: 'RESTORE', sql: SQL.RESTORE, params: ['2026-04-10T09:00:00.000Z', 'id-1'] },
    { name: 'CLEAR_COMPLETED_FOR_DATE', sql: SQL.CLEAR_COMPLETED_FOR_DATE, params: ['2026-04-10T09:00:00.000Z', '2026-04-10'] },
    { name: 'CLEAR_ALL_COMPLETED', sql: SQL.CLEAR_ALL_COMPLETED, params: ['2026-04-10T09:00:00.000Z'] },
    { name: 'REORDER_ONE', sql: SQL.REORDER_ONE, params: [0, '2026-04-10T09:00:00.000Z', 'id-1'] },
    { name: 'LIST_CHANGES_SINCE', sql: SQL.LIST_CHANGES_SINCE, params: ['', '', 500] },
  ];

  for (const q of queriesWithParams) {
    const planRows = sqliteDb.prepare(`EXPLAIN QUERY PLAN ${q.sql}`).all(...q.params);
    const details = planRows.map((r) => r.detail).join(' | ');
    assert.ok(
      details.includes('USING INDEX') ||
        details.includes('USING COVERING INDEX') ||
        details.includes('USING PRIMARY KEY'),
      `${q.name} did not use an index: ${details}`
    );
    assert.ok(
      !/\bSCAN\s+tasks\b/i.test(details) || details.includes('INDEX'),
      `${q.name} triggered a full table SCAN: ${details}`
    );
  }
});

test('pullSync advances compound syncCursor without skipping rows sharing identical server_updated_at', async () => {
  const { api } = setupTestEnv('2026-04-10T12:00:00.000Z');

  await api('/api/tasks/sync', {
    method: 'POST',
    body: {
      since: '',
      changes: [
        { id: 'p-1', title: 'First', dueDate: '2026-04-10' },
        { id: 'p-2', title: 'Second', dueDate: '2026-04-10' },
        { id: 'p-3', title: 'Third', dueDate: '2026-04-10' },
      ],
    },
  });

  const page1 = await api('/api/tasks/sync?limit=2');
  assert.equal(page1.status, 200);
  assert.equal(page1.json.tasks.length, 2);
  assert.equal(
    page1.json.syncCursor,
    `${page1.json.tasks[1].serverUpdatedAt}|${page1.json.tasks[1].id}`
  );

  const page2 = await api(
    `/api/tasks/sync?since=${encodeURIComponent(page1.json.syncCursor)}&limit=2`
  );
  assert.equal(page2.status, 200);
  assert.deepEqual(
    page2.json.tasks.map((t) => t.id),
    ['p-3']
  );
  assert.equal(page2.json.syncCursor.includes('|'), false);

  for (const badSince of ['not-a-date|p-1', '2026-04-10T12:00:00.000Z|']) {
    const badRes = await api(
      `/api/tasks/sync?since=${encodeURIComponent(badSince)}`
    );
    assert.equal(badRes.status, 400);
    assert.equal(badRes.json.code, 'VALIDATION_ERROR');
  }
});
