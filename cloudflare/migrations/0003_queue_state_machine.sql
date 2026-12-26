-- Stable TypeScript Worker queue state machine.
ALTER TABLE tasks ADD COLUMN stage TEXT NOT NULL DEFAULT 'plan';
ALTER TABLE tasks ADD COLUMN progress_index INTEGER NOT NULL DEFAULT 0;
ALTER TABLE tasks ADD COLUMN plan_json TEXT;
ALTER TABLE tasks ADD COLUMN lease_token TEXT;
ALTER TABLE tasks ADD COLUMN lease_expires_at TEXT;
ALTER TABLE task_steps ADD COLUMN tool_result TEXT;

CREATE INDEX IF NOT EXISTS idx_tasks_status_stage ON tasks(status, stage, updated_at);
CREATE INDEX IF NOT EXISTS idx_task_steps_attempt ON task_steps(task_id, attempt, ordinal);
