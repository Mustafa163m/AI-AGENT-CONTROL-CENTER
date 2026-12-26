-- Preserve step history across task retries instead of overwriting earlier attempts.
DROP INDEX IF EXISTS idx_steps_task;
ALTER TABLE task_steps RENAME TO task_steps_before_attempt_history;

CREATE TABLE task_steps (
  id TEXT PRIMARY KEY,
  task_id TEXT NOT NULL REFERENCES tasks(id) ON DELETE CASCADE,
  attempt INTEGER NOT NULL DEFAULT 0,
  ordinal INTEGER NOT NULL,
  agent_id TEXT NOT NULL,
  role TEXT NOT NULL,
  instruction TEXT NOT NULL,
  tool TEXT NOT NULL DEFAULT 'none',
  status TEXT NOT NULL,
  result TEXT,
  error TEXT,
  started_at TEXT,
  completed_at TEXT,
  UNIQUE(task_id, attempt, ordinal)
);

INSERT INTO task_steps
  (id, task_id, attempt, ordinal, agent_id, role, instruction, tool,
   status, result, error, started_at, completed_at)
SELECT
  id, task_id, 0, ordinal, agent_id, role, instruction, tool,
  status, result, error, started_at, completed_at
FROM task_steps_before_attempt_history;

DROP TABLE task_steps_before_attempt_history;
CREATE INDEX idx_steps_task_attempt ON task_steps(task_id, attempt, ordinal);
