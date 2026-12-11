-- Raise the minimum task-reference width to seven digits without imposing a
-- maximum. PostgreSQL lpad() truncates values when given a fixed short width.

DROP VIEW IF EXISTS tasks_queue.v_task_board;

ALTER TABLE tasks_queue.tasks
    DROP COLUMN ref;

ALTER TABLE tasks_queue.tasks
    ADD COLUMN ref TEXT GENERATED ALWAYS AS (
        (CASE WHEN kind = 'bug' THEN 'BUG-' ELSE 'TASK-' END ||
         lpad(id::text, GREATEST(7, length(id::text)), '0'))
    ) STORED UNIQUE;

CREATE VIEW tasks_queue.v_task_board AS
SELECT t.ref,
       t.kind,
       p.slug AS project,
       p.repo_name,
       t.title,
       t.labels,
       t.status,
       t.priority,
       t.attempts,
       t.claimed_by,
       t.claimed_host,
       t.branch,
       t.pr_url,
       t.created_at,
       t.started_at,
       t.finished_at
FROM tasks_queue.tasks t
JOIN tasks_queue.projects p ON p.id = t.project_id;
