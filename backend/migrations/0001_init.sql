-- Migration 0001: Initial tasks table with optimized indexes for daily view,
-- automatic rollover, soft delete (undo), and server-cursor delta sync.

CREATE TABLE IF NOT EXISTS tasks (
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
  server_updated_at TEXT NOT NULL,
  deleted_at TEXT
);

-- Covers active tasks filtered by due_date and ordered by completion/priority/order
CREATE INDEX IF NOT EXISTS idx_tasks_active_due_sort
  ON tasks (deleted_at, due_date, is_done, is_starred DESC, sort_order ASC, created_at ASC);

-- Covers rollover of overdue incomplete tasks:
-- WHERE deleted_at IS NULL AND is_done = 0 AND due_date < ?
CREATE INDEX IF NOT EXISTS idx_tasks_rollover
  ON tasks (deleted_at, is_done, due_date);

-- Covers delta sync queries using server-assigned cursor:
-- WHERE server_updated_at > ? ORDER BY server_updated_at ASC, id ASC
CREATE INDEX IF NOT EXISTS idx_tasks_sync_server_updated
  ON tasks (server_updated_at ASC, id ASC);
