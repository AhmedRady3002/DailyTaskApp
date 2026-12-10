import {
  AppError,
  UnauthorizedError,
  ValidationError,
} from '../models/task.js';
import {
  validateClearCompletedBody,
  validateCreateTaskBody,
  validateListTasksQuery,
  validatePatchTaskBody,
  validatePullSyncQuery,
  validatePushSyncBody,
  validateReorderBody,
  validateTaskIdParam,
  validateToggleBody,
} from './validators.js';

const CORS_HEADERS = Object.freeze({
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET, POST, PATCH, DELETE, OPTIONS',
  'Access-Control-Allow-Headers': 'Content-Type, Authorization',
  'Access-Control-Max-Age': '86400',
});

const textEncoder = new TextEncoder();

/**
 * Constant-time UTF-8 comparison to mitigate timing side-channels on API_TOKEN.
 */
function timingSafeEqualStrings(a, b) {
  const aBytes = textEncoder.encode(a);
  const bBytes = textEncoder.encode(b);
  const maxLen = Math.max(aBytes.length, bBytes.length);
  let diff = aBytes.length ^ bBytes.length;

  for (let i = 0; i < maxLen; i++) {
    diff |= (aBytes[i] ?? 0) ^ (bBytes[i] ?? 0);
  }
  return diff === 0;
}

function jsonResponse(payload, status = 200) {
  return new Response(JSON.stringify(payload), {
    status,
    headers: {
      'Content-Type': 'application/json; charset=utf-8',
      ...CORS_HEADERS,
    },
  });
}

async function readOptionalJsonBody(request) {
  const contentLength = request.headers.get('Content-Length');
  if (contentLength === '0') return undefined;

  const text = await request.text();
  if (!text.trim()) return undefined;

  try {
    return JSON.parse(text);
  } catch {
    throw new ValidationError('Invalid JSON body');
  }
}

async function readRequiredJsonBody(request) {
  const parsed = await readOptionalJsonBody(request);
  if (parsed === undefined) {
    throw new ValidationError('Request body is required');
  }
  return parsed;
}

function enforceBearerAuth(request, env) {
  const configuredToken = env?.API_TOKEN;
  if (!configuredToken) return;

  const authHeader = request.headers.get('Authorization') || '';
  const prefix = 'Bearer ';
  if (!authHeader.startsWith(prefix)) {
    throw new UnauthorizedError('Missing Bearer token');
  }

  const providedToken = authHeader.slice(prefix.length).trim();
  if (!timingSafeEqualStrings(providedToken, String(configuredToken))) {
    throw new UnauthorizedError('Invalid Bearer token');
  }
}

/**
 * Thin HTTP router for Cloudflare Workers.
 * Delegates all business rules to taskService.
 */
export function createTaskRouter(taskService) {
  return async function handleRequest(request, env = {}) {
    if (request.method === 'OPTIONS') {
      return new Response(null, { status: 204, headers: CORS_HEADERS });
    }

    try {
      const url = new URL(request.url);
      const path = url.pathname.replace(/\/+$/, '') || '/';
      const method = request.method.toUpperCase();

      if (method === 'GET' && path === '/health') {
        return jsonResponse({
          ok: true,
          service: 'daily-tasks-api',
          timestamp: new Date().toISOString(),
        });
      }

      if (path.startsWith('/api/')) {
        enforceBearerAuth(request, env);
      }

      if (method === 'GET' && path === '/api/tasks') {
        const query = validateListTasksQuery(url.searchParams);
        const result = await taskService.getTasks(query);
        return jsonResponse(result);
      }

      if (method === 'GET' && path === '/api/tasks/sync') {
        const query = validatePullSyncQuery(url.searchParams);
        const result = await taskService.pullSync(query);
        return jsonResponse(result);
      }

      if (method === 'POST' && path === '/api/tasks') {
        const body = validateCreateTaskBody(await readRequiredJsonBody(request));
        const task = await taskService.createTask(body);
        return jsonResponse({ task }, 201);
      }

      if (method === 'POST' && path === '/api/tasks/reorder') {
        const { ids } = validateReorderBody(await readRequiredJsonBody(request));
        const result = await taskService.reorderTasks(ids);
        return jsonResponse(result);
      }

      if (method === 'POST' && path === '/api/tasks/clear-completed') {
        const query = validateClearCompletedBody(
          await readOptionalJsonBody(request)
        );
        const result = await taskService.clearCompleted(query);
        return jsonResponse(result);
      }

      if (method === 'POST' && path === '/api/tasks/sync') {
        const body = validatePushSyncBody(await readRequiredJsonBody(request));
        const result = await taskService.pushAndPullSync(body);
        return jsonResponse(result);
      }

      const toggleMatch = /^\/api\/tasks\/([^/]+)\/toggle$/.exec(path);
      if (method === 'POST' && toggleMatch) {
        const id = validateTaskIdParam(toggleMatch[1]);
        const body = validateToggleBody(await readOptionalJsonBody(request));
        const result = await taskService.toggleTask(id, body);
        return jsonResponse(result);
      }

      const restoreMatch = /^\/api\/tasks\/([^/]+)\/restore$/.exec(path);
      if (method === 'POST' && restoreMatch) {
        const id = validateTaskIdParam(restoreMatch[1]);
        const task = await taskService.restoreTask(id);
        return jsonResponse({ task });
      }

      const itemMatch = /^\/api\/tasks\/([^/]+)$/.exec(path);
      if (itemMatch) {
        const id = validateTaskIdParam(itemMatch[1]);

        if (method === 'PATCH') {
          const patch = validatePatchTaskBody(await readRequiredJsonBody(request));
          const task = await taskService.updateTask(id, patch);
          return jsonResponse({ task });
        }

        if (method === 'DELETE') {
          const result = await taskService.deleteTask(id);
          return jsonResponse(result);
        }
      }

      return jsonResponse(
        { error: 'Not Found', code: 'ROUTE_NOT_FOUND' },
        404
      );
    } catch (error) {
      if (error instanceof AppError) {
        return jsonResponse(
          { error: error.message, code: error.code },
          error.status
        );
      }

      console.error('Unhandled API error:', error);
      return jsonResponse(
        { error: 'Internal Server Error', code: 'INTERNAL_ERROR' },
        500
      );
    }
  };
}
