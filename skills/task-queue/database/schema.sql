-- Task queue schema (PostgreSQL 14+).
--
-- The queue lives in its own schema. The script only creates objects inside
-- tasks_queue, so it is safe to run against an existing database.
--
-- Install:
--   psql "$DATABASE_URL" -f database/schema.sql
--
-- The script is idempotent. It never drops or changes objects outside
-- tasks_queue and it inserts no example data.

CREATE SCHEMA IF NOT EXISTS tasks_queue;

-- ============================================================
-- 1. PROJECTS
-- ============================================================
-- The queue key is the exact repository name (basename), not the owner or the
-- full remote URL. Two repositories with the same name cannot share this queue.
CREATE TABLE IF NOT EXISTS tasks_queue.projects (
    id             SERIAL PRIMARY KEY,
    slug           TEXT NOT NULL UNIQUE,
    name           TEXT NOT NULL,
    repo_name      TEXT NOT NULL UNIQUE,
    repo_url       TEXT,
    default_branch TEXT NOT NULL DEFAULT 'main',
    notes          TEXT,
    active         BOOLEAN NOT NULL DEFAULT TRUE,
    created_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- ============================================================
-- 2. TASKS
-- ============================================================
-- kind: 'task' = new work, 'bug' = something broken. Security findings are
-- bugs with the label 'security' and priority 1 or 2.
--
-- Status model:
--   pending      never claimed, or released (attempts > 0 means it was tried)
--   in_progress  an agent is working on it
--   blocked      an agent needs a human decision
--   in_review    work is on a branch and a PR was requested
--   done         finished and merged (or no code change was needed)
--   failed       the agent gave up
--   cancelled    a human withdrew it
CREATE TABLE IF NOT EXISTS tasks_queue.tasks (
    id              BIGSERIAL PRIMARY KEY,
    kind            TEXT NOT NULL DEFAULT 'task' CHECK (kind IN ('task', 'bug')),
    ref             TEXT GENERATED ALWAYS AS
                    (CASE WHEN kind = 'bug' THEN 'BUG-' ELSE 'TASK-' END ||
                     lpad(id::text, GREATEST(7, length(id::text)), '0')) STORED UNIQUE,
    project_id      INT NOT NULL REFERENCES tasks_queue.projects(id),
    title           TEXT NOT NULL,
    description     TEXT NOT NULL DEFAULT '',
    status          TEXT NOT NULL DEFAULT 'pending'
                    CHECK (status IN ('pending', 'in_progress', 'blocked', 'in_review', 'done', 'failed', 'cancelled')),
    priority        SMALLINT NOT NULL DEFAULT 3 CHECK (priority BETWEEN 1 AND 4),
    labels          TEXT[] NOT NULL DEFAULT '{}',
    depends_on      BIGINT REFERENCES tasks_queue.tasks(id),

    attempts        INT NOT NULL DEFAULT 0,
    claimed_by      TEXT,
    claimed_host    TEXT,
    claimed_session TEXT,
    harness_id      TEXT,
    model_ref       TEXT,

    branch          TEXT,
    worktree_path   TEXT,
    pr_url          TEXT,

    result          TEXT,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    started_at      TIMESTAMPTZ,
    finished_at     TIMESTAMPTZ,
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT now(),

    CONSTRAINT in_progress_needs_owner
        CHECK (status <> 'in_progress' OR (claimed_by IS NOT NULL AND claimed_host IS NOT NULL))
);

ALTER TABLE tasks_queue.tasks
    ADD COLUMN IF NOT EXISTS harness_id TEXT,
    ADD COLUMN IF NOT EXISTS model_ref TEXT;

CREATE INDEX IF NOT EXISTS idx_tasks_queue
    ON tasks_queue.tasks (priority, created_at)
    WHERE status = 'pending';

CREATE INDEX IF NOT EXISTS idx_tasks_project_status
    ON tasks_queue.tasks (project_id, status);

-- ============================================================
-- 3. TASK UPDATES (history across agents, machines and days)
-- ============================================================
CREATE TABLE IF NOT EXISTS tasks_queue.task_updates (
    id          BIGSERIAL PRIMARY KEY,
    task_id     BIGINT NOT NULL REFERENCES tasks_queue.tasks(id) ON DELETE CASCADE,
    agent       TEXT NOT NULL,
    host        TEXT,
    session_id  TEXT,
    kind        TEXT NOT NULL DEFAULT 'note'
                CHECK (kind IN ('progress', 'note', 'decision', 'blocked', 'handoff', 'result', 'status_change')),
    old_status  TEXT,
    new_status  TEXT,
    message     TEXT NOT NULL,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_task_updates_task
    ON tasks_queue.task_updates (task_id, created_at);

-- ============================================================
-- 4. TRIGGERS
-- ============================================================
CREATE OR REPLACE FUNCTION tasks_queue.tasks_before_update() RETURNS trigger AS $$
BEGIN
    NEW.updated_at := now();

    IF NEW.status IS DISTINCT FROM OLD.status THEN
        IF NEW.status = 'in_progress' THEN
            NEW.attempts := OLD.attempts + 1;
            IF NEW.started_at IS NULL THEN NEW.started_at := now(); END IF;
        END IF;

        IF NEW.status = 'pending' THEN
            NEW.claimed_by := NULL;
            NEW.claimed_host := NULL;
            NEW.claimed_session := NULL;
        END IF;

        IF NEW.status IN ('done', 'failed', 'cancelled') THEN
            IF NEW.finished_at IS NULL THEN NEW.finished_at := now(); END IF;
        ELSE
            NEW.finished_at := NULL;
        END IF;
    END IF;

    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_tasks_before_update ON tasks_queue.tasks;
CREATE TRIGGER trg_tasks_before_update
    BEFORE UPDATE ON tasks_queue.tasks
    FOR EACH ROW EXECUTE FUNCTION tasks_queue.tasks_before_update();

CREATE OR REPLACE FUNCTION tasks_queue.tasks_log_status() RETURNS trigger AS $$
BEGIN
    INSERT INTO tasks_queue.task_updates (task_id, agent, host, kind, old_status, new_status, message)
    VALUES (NEW.id,
            COALESCE(NEW.claimed_by, OLD.claimed_by, 'system'),
            COALESCE(NEW.claimed_host, OLD.claimed_host),
            'status_change', OLD.status, NEW.status,
            format('Status %s -> %s', OLD.status, NEW.status));
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_tasks_log_status ON tasks_queue.tasks;
CREATE TRIGGER trg_tasks_log_status
    AFTER UPDATE ON tasks_queue.tasks
    FOR EACH ROW
    WHEN (OLD.status IS DISTINCT FROM NEW.status)
    EXECUTE FUNCTION tasks_queue.tasks_log_status();

-- ============================================================
-- 5. DASHBOARD VIEW
-- ============================================================
CREATE OR REPLACE VIEW tasks_queue.v_task_board AS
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
