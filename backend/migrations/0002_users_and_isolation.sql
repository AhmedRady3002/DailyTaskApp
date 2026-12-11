-- Migration 0002: User accounts, hashed session tokens, and per-user task isolation.

CREATE TABLE IF NOT EXISTS users (
  id TEXT PRIMARY KEY,
  username TEXT NOT NULL UNIQUE,
  display_username TEXT NOT NULL,
  password_hash TEXT NOT NULL,
  password_salt TEXT NOT NULL,
  created_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS sessions (
  token_hash TEXT PRIMARY KEY,
  user_id TEXT NOT NULL,
  created_at TEXT NOT NULL,
  expires_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_sessions_user_id
  ON sessions (user_id);

CREATE TABLE IF NOT EXISTS tasks_v2 (
  user_id TEXT NOT NULL DEFAULT '',
  id TEXT NOT NULL,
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
  server_updated_at TEXT NOT NULL,
  deleted_at TEXT,
  PRIMARY KEY (user_id, id)
);

INSERT INTO tasks_v2 (
  user_id, id, title, is_done, is_starred, due_date, origin_date,
  repeat_rule, reminder_at, reminder_fired, sort_order,
  done_at, created_at, updated_at, server_updated_at, deleted_at
)
SELECT
  '', id, title, is_done, is_starred, due_date, origin_date,
  repeat_rule, reminder_at, reminder_fired, sort_order,
  done_at, created_at, updated_at, server_updated_at, deleted_at
FROM tasks;

DROP TABLE tasks;
ALTER TABLE tasks_v2 RENAME TO tasks;

CREATE INDEX IF NOT EXISTS idx_tasks_user_active_due_sort
  ON tasks (user_id, deleted_at, due_date, is_done, is_starred DESC, sort_order ASC, created_at ASC);

CREATE INDEX IF NOT EXISTS idx_tasks_user_rollover
  ON tasks (user_id, deleted_at, is_done, due_date);

CREATE INDEX IF NOT EXISTS idx_tasks_user_sync_server_updated
  ON tasks (user_id, server_updated_at ASC, id ASC);
