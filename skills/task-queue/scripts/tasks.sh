#!/usr/bin/env bash
# tasks.sh - safe wrapper around the shared PostgreSQL task queue.
#
# Requirements: psql and DATABASE_URL.
# Config lookup order:
#   1. DATABASE_URL from the environment
#   2. ~/.config/task-queue/env
#   3. .env in the current git repository root
#
# The script uses the tasks_queue schema. It never edits other schemas.
set -euo pipefail

load_database_url() {
  local file="$1" line value
  [ -f "$file" ] || return 0
  line=$(grep -E '^[[:space:]]*(export[[:space:]]+)?DATABASE_URL=' "$file" | tail -n 1 || true)
  [ -n "$line" ] || return 0
  value="${line#*=}"
  value="${value%$'\r'}"
  value="${value#"${value%%[![:space:]]*}"}"
  value="${value%"${value##*[![:space:]]}"}"
  case "$value" in
    \"*\") value="${value#\"}"; value="${value%\"}" ;;
    \'*\') value="${value#\'}"; value="${value%\'}" ;;
  esac
  printf '%s' "$value"
}

if [ -z "${DATABASE_URL:-}" ]; then
  DATABASE_URL=$(load_database_url "$HOME/.config/task-queue/env")
fi
if [ -z "${DATABASE_URL:-}" ]; then
  REPO_ROOT=$(git rev-parse --show-toplevel 2>/dev/null || pwd)
  DATABASE_URL=$(load_database_url "$REPO_ROOT/.env")
fi
: "${DATABASE_URL:?DATABASE_URL is not set. Export it or add it to ~/.config/task-queue/env}"
export DATABASE_URL

# Identity is derived from the machine and the current git user. There is no
# extra configuration knob.
AGENT_NAME=$(git config user.name 2>/dev/null || true)
[ -n "$AGENT_NAME" ] || AGENT_NAME=$(whoami)
AGENT_HOST=$(hostname 2>/dev/null || uname -n)
AGENT_SESSION="${TASK_SESSION_ID:-${OPENCODE_SESSION_ID:-}}"

export PGCONNECT_TIMEOUT="${PGCONNECT_TIMEOUT:-10}"

# psql with safe variable passing. SQL arrives on stdin and uses :'var'.
sql() {
  psql "$DATABASE_URL" -X -q -v ON_ERROR_STOP=1 \
    -v agent="$AGENT_NAME" -v host="$AGENT_HOST" -v session="$AGENT_SESSION" "$@"
}
# Same, but tuples only (for capturing values).
sqlv() { sql -t -A "$@"; }

usage() {
cat <<'EOF'
Usage: tasks.sh <command> [args]

  ping                                   test the database connection
  register <repo-name> [name] [repo-url] [branch] [notes]
                                         register or update a repository
  project                                detect the project from the current git repo
  projects                               list all active projects
  next <project|*> [task|bug]            claim the next item and print it
  claim <ref>                            claim a specific item (TASK-0000012, BUG-0000005)
  mine                                   my active items (in_progress/blocked/in_review)
  show <ref>                             full item details and history
  list <project|*> [status]              list items (default: not done/cancelled)
  note <ref> <kind> <message>            log an update
                                         kind: progress|note|decision|blocked|handoff|result
  set-branch <ref> <branch> <worktree>   record branch and worktree path
  set-pr <ref> <url>                     record the pull request URL
  status <ref> <blocked|in_review|done|failed|cancelled> [result]
  release <ref> <message>                give the item back (status -> pending)
  unblock <ref> <answer>                 answer a blocked item and requeue it
  add <project> <task|bug> <priority 1-4> <title> [description] [labels,comma,separated]
  record-bug <repo> <key> <priority> <pending|done|cancelled> <title> <description> <label> [--preview]
                                         record a bug once per repository and key
EOF
}

require_value() {  # $1 = captured output, $2 = ref
  if [ -z "$1" ]; then echo "ERROR: $2 not found or nothing changed" >&2; exit 1; fi
}

# git@github.com:org/repo.git and https://github.com/org/repo -> repo
norm_repo() {
  printf '%s' "$1" | sed -E 's#/+$##; s#\.git$##' | sed -E 's#.*[/:]##'
}

# Resolve both current seven-digit refs and older refs by their stable kind and
# numeric id. Build the canonical ref as text to avoid overflowing BIGINT.
resolve_ref() {
  local input="${1:?usage: resolve_ref <ref>}" prefix digits resolved
  if [[ "$input" =~ ^(TASK|BUG)-([0-9]{4,19})$ ]]; then
    prefix="${BASH_REMATCH[1]}-"
    digits="${BASH_REMATCH[2]}"
  else
    echo "ERROR: invalid task reference '$input' (expected TASK-0000001 or BUG-0000002)" >&2
    return 2
  fi

  resolved=$(sqlv -v prefix="$prefix" -v digits="$digits" <<'SQL'
WITH input AS (
  SELECT :'prefix'::text AS prefix,
         COALESCE(NULLIF(ltrim(:'digits', '0'), ''), '0') AS digits
)
SELECT t.ref
FROM tasks_queue.tasks t
CROSS JOIN input i
WHERE t.ref = i.prefix || lpad(i.digits, GREATEST(7, length(i.digits)), '0');
SQL
)
  if [ -z "$resolved" ]; then
    echo "ERROR: $input not found" >&2
    return 1
  fi
  printf '%s' "$resolved"
}

cmd_ping() {
  local out
  out=$(sqlv -c "SELECT CASE WHEN to_regclass('tasks_queue.tasks') IS NULL THEN 'MISSING_SCHEMA' ELSE 'OK connected to ' || current_database() || ' as ' || current_user END;")
  if [ "$out" = "MISSING_SCHEMA" ]; then
    echo "ERROR: the tasks_queue schema is not installed. Run: psql \"\$DATABASE_URL\" -f database/schema.sql" >&2
    exit 1
  fi
  echo "$out"
}

cmd_register() {
  local repo="${1:?usage: register <repo-name> [name] [repo-url] [branch] [notes]}"
  local name="${2:-$repo}" url="${3:-}" branch="${4:-main}" notes="${5:-}" out
  out=$(sqlv -v slug="$repo" -v name="$name" -v repo="$repo" -v url="$url" \
             -v branch="$branch" -v notes="$notes" <<'SQL'
INSERT INTO tasks_queue.projects (slug, name, repo_name, repo_url, default_branch, notes)
VALUES (:'slug', :'name', :'repo', NULLIF(:'url', ''), :'branch', NULLIF(:'notes', ''))
ON CONFLICT (repo_name) DO UPDATE
SET name = EXCLUDED.name,
    repo_url = COALESCE(EXCLUDED.repo_url, tasks_queue.projects.repo_url),
    default_branch = EXCLUDED.default_branch,
    notes = COALESCE(EXCLUDED.notes, tasks_queue.projects.notes)
RETURNING slug;
SQL
)
  require_value "$out" "repository $repo"
  echo "registered $out"
}

cmd_project() {
  if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    echo "NOT_IN_A_REPO"
    return 0
  fi
  local remote repo slug
  remote=$(git remote get-url origin 2>/dev/null || true)
  if [ -z "$remote" ]; then
    echo "NO_REMOTE"
    return 0
  fi
  repo=$(norm_repo "$remote")
  if [ -z "$repo" ]; then
    echo "NO_MATCH $remote"
    return 0
  fi
  slug=$(sqlv -v repo="$repo" <<'SQL'
SELECT slug FROM tasks_queue.projects WHERE repo_name = :'repo';
SQL
)
  if [ -n "$slug" ]; then
    echo "$slug"
    return 0
  fi

  # Match the Dashboard's task-repository picker: in addition to registered
  # queue projects, it includes enabled products with a GitHub repository URL.
  local has_products
  has_products=$(sqlv -c "SELECT to_regclass('public.products') IS NOT NULL;")
  if [ "$has_products" != "t" ]; then
    echo "PRODUCT_CATALOG_UNAVAILABLE (check DATABASE_URL)"
    return 0
  fi

  local available
  available=$(sqlv -v repo="$repo" <<'SQL'
SELECT 'yes'
FROM public.products
WHERE enabled = true
  AND github_url IS NOT NULL
  AND regexp_replace(
        regexp_replace(rtrim(github_url, '/'), '^.*[/:]', ''),
        '[.]git$', '', 'i'
      ) = :'repo'
LIMIT 1;
SQL
)
  if [ -n "$available" ]; then
    echo "AVAILABLE $repo"
  else
    echo "NO_MATCH $repo"
  fi
}

cmd_projects() {
  sql <<'SQL'
SELECT slug, repo_name, name, default_branch
FROM tasks_queue.projects
WHERE active
ORDER BY repo_name;
SQL
}

cmd_show() {
  local ref="${1:?usage: show <ref>}"
  ref=$(resolve_ref "$ref")
  sql -v ref="$ref" <<'SQL'
\echo ===== ITEM =====
\x on
SELECT t.ref, t.kind, p.slug AS project, p.repo_name, t.title, t.status, t.priority, t.labels,
       t.attempts, t.claimed_by, t.claimed_host, t.claimed_session, t.harness_id, t.model_ref,
       t.branch, t.worktree_path, t.pr_url,
       p.repo_url, p.default_branch, p.notes AS project_notes,
       (SELECT d.ref || ' (' || d.status || ')' FROM tasks_queue.tasks d WHERE d.id = t.depends_on) AS depends_on,
       t.result, t.created_at, t.started_at, t.finished_at, t.updated_at,
       t.description
FROM tasks_queue.tasks t
JOIN tasks_queue.projects p ON p.id = t.project_id
WHERE t.ref = :'ref';
\x off
\echo ===== HISTORY (oldest first) =====
SELECT to_char(u.created_at, 'YYYY-MM-DD HH24:MI') AS at, u.agent, u.host, u.kind,
       COALESCE(u.old_status || ' -> ' || u.new_status, '') AS status_change, u.message
FROM tasks_queue.task_updates u
JOIN tasks_queue.tasks t ON t.id = u.task_id
WHERE t.ref = :'ref'
ORDER BY u.created_at, u.id;
SQL
}

cmd_next() {
  local project="${1:?usage: next <project|*> [task|bug]}" kind="${2:-}" ref
  case "$kind" in ""|task|bug) ;; *) echo "kind must be task or bug" >&2; exit 2;; esac
  ref=$(sqlv -v project="$project" -v kind="$kind" <<'SQL'
WITH next AS (
  SELECT t.id
  FROM tasks_queue.tasks t
  JOIN tasks_queue.projects p ON p.id = t.project_id
  WHERE t.status = 'pending'
    AND p.active
    AND (:'project' = '*' OR p.slug = :'project' OR p.repo_name = :'project')
    AND (:'kind' = '' OR t.kind = :'kind')
    AND (t.depends_on IS NULL
         OR EXISTS (SELECT 1 FROM tasks_queue.tasks d WHERE d.id = t.depends_on AND d.status = 'done'))
  ORDER BY t.priority, t.created_at, t.id
  LIMIT 1
  FOR UPDATE OF t SKIP LOCKED
)
UPDATE tasks_queue.tasks t
SET status = 'in_progress',
    claimed_by = :'agent',
    claimed_host = :'host',
    claimed_session = COALESCE(NULLIF(:'session', ''), claimed_session)
FROM next
WHERE t.id = next.id
RETURNING t.ref;
SQL
)
  if [ -z "$ref" ]; then echo "NO_TASKS_AVAILABLE for '$project'"; return 0; fi
  echo "CLAIMED $ref"
  cmd_show "$ref"
}

cmd_claim() {
  local ref="${1:?usage: claim <ref>}" out row st by host
  ref=$(resolve_ref "$ref")
  out=$(sqlv -v ref="$ref" <<'SQL'
UPDATE tasks_queue.tasks
SET status = 'in_progress', claimed_by = :'agent', claimed_host = :'host',
    claimed_session = COALESCE(NULLIF(:'session', ''), claimed_session)
WHERE ref = :'ref' AND status = 'pending'
RETURNING ref;
SQL
)
  if [ -n "$out" ]; then echo "CLAIMED $ref"; cmd_show "$ref"; return 0; fi

  row=$(sqlv -v ref="$ref" <<'SQL'
SELECT status || '|' || COALESCE(claimed_by, '') || '|' || COALESCE(claimed_host, '')
FROM tasks_queue.tasks WHERE ref = :'ref';
SQL
)
  if [ -z "$row" ]; then echo "ERROR: $ref not found" >&2; exit 1; fi
  IFS='|' read -r st by host <<<"$row"
  if [ "$st" = "in_progress" ] && [ "$by" = "$AGENT_NAME" ]; then
    echo "RESUMING $ref (already yours)"; cmd_show "$ref"; return 0
  fi
  echo "CANNOT_CLAIM $ref: status is '$st'${by:+, claimed by $by on $host}"
  exit 1
}

cmd_mine() {
  sql <<'SQL'
SELECT t.ref, t.kind, p.repo_name, t.status, t.priority, t.title,
       t.claimed_host, t.branch, t.worktree_path
FROM tasks_queue.tasks t
JOIN tasks_queue.projects p ON p.id = t.project_id
WHERE t.claimed_by = :'agent'
  AND t.status IN ('in_progress', 'blocked', 'in_review')
ORDER BY t.status, t.priority, t.created_at;
SQL
}

cmd_list() {
  local project="${1:?usage: list <project|*> [status]}" status="${2:-}"
  sql -v project="$project" -v status="$status" <<'SQL'
SELECT t.ref, t.kind, p.repo_name, t.status, t.priority AS pri, t.attempts AS att,
       t.claimed_by AS by, t.claimed_host AS host, t.labels, t.title
FROM tasks_queue.tasks t
JOIN tasks_queue.projects p ON p.id = t.project_id
WHERE (:'project' = '*' OR p.slug = :'project' OR p.repo_name = :'project')
  AND ((:'status' = '' AND t.status NOT IN ('done', 'cancelled')) OR t.status = :'status')
ORDER BY t.priority, t.created_at;
SQL
}

cmd_note() {
  local ref="${1:?usage: note <ref> <kind> <message>}" kind="${2:?kind}" msg="${3:?message}" out
  ref=$(resolve_ref "$ref")
  case "$kind" in
    progress|note|decision|blocked|handoff|result) ;;
    *) echo "Invalid note kind: $kind" >&2; exit 2;;
  esac
  out=$(sqlv -v ref="$ref" -v kind="$kind" -v message="$msg" <<'SQL'
INSERT INTO tasks_queue.task_updates (task_id, agent, host, session_id, kind, message)
SELECT id, :'agent', :'host', NULLIF(:'session', ''), :'kind', :'message'
FROM tasks_queue.tasks WHERE ref = :'ref'
RETURNING task_id;
SQL
)
  require_value "$out" "$ref"
  echo "logged on $ref"
}

cmd_set_branch() {
  local ref="${1:?usage: set-branch <ref> <branch> <worktree>}" branch="${2:?branch}" wt="${3:?worktree}" out
  ref=$(resolve_ref "$ref")
  out=$(sqlv -v ref="$ref" -v branch="$branch" -v wt="$wt" <<'SQL'
UPDATE tasks_queue.tasks
SET branch = :'branch', worktree_path = :'wt'
WHERE ref = :'ref'
RETURNING ref;
SQL
)
  require_value "$out" "$ref"
  echo "branch recorded on $ref"
}

cmd_set_pr() {
  local ref="${1:?usage: set-pr <ref> <url>}" url="${2:?url}" out
  ref=$(resolve_ref "$ref")
  out=$(sqlv -v ref="$ref" -v url="$url" <<'SQL'
UPDATE tasks_queue.tasks SET pr_url = :'url' WHERE ref = :'ref' RETURNING ref;
SQL
)
  require_value "$out" "$ref"
  echo "PR recorded on $ref"
}

cmd_status() {
  local ref="${1:?usage: status <ref> <status> [result]}" st="${2:?status}" result="${3:-}" out
  case "$st" in
    blocked|in_review|done|failed|cancelled) ;;
    pending) echo "Use 'release' to return an item to pending." >&2; exit 2;;
    in_progress) echo "Use 'next' or 'claim' to start an item." >&2; exit 2;;
    *) echo "Invalid status: $st" >&2; exit 2;;
  esac
  ref=$(resolve_ref "$ref")
  out=$(sqlv -v ref="$ref" -v st="$st" -v result="$result" <<'SQL'
UPDATE tasks_queue.tasks
SET status = :'st', result = COALESCE(NULLIF(:'result', ''), result)
WHERE ref = :'ref'
RETURNING ref;
SQL
)
  require_value "$out" "$ref"
  echo "$ref -> $st"
}

cmd_release() {
  local ref="${1:?usage: release <ref> <message>}" msg="${2:?message explaining the state}" out
  ref=$(resolve_ref "$ref")
  out=$(sqlv -v ref="$ref" -v message="$msg" <<'SQL'
WITH updated AS (
  UPDATE tasks_queue.tasks
  SET status = 'pending'
  WHERE ref = :'ref' AND status IN ('in_progress', 'blocked', 'in_review')
  RETURNING id, ref
), logged AS (
  INSERT INTO tasks_queue.task_updates (task_id, agent, host, session_id, kind, message, created_at)
  SELECT id, :'agent', :'host', NULLIF(:'session', ''), 'handoff', :'message', clock_timestamp()
  FROM updated
  RETURNING task_id
)
SELECT ref FROM updated;
SQL
)
  require_value "$out" "$ref"
  echo "$ref released (pending)"
}

cmd_unblock() {
  local ref="${1:?usage: unblock <ref> <answer>}" msg="${2:?answer or decision}" out
  ref=$(resolve_ref "$ref")
  out=$(sqlv -v ref="$ref" -v message="$msg" <<'SQL'
WITH updated AS (
  UPDATE tasks_queue.tasks
  SET status = 'pending'
  WHERE ref = :'ref' AND status = 'blocked'
  RETURNING id, ref
), logged AS (
  INSERT INTO tasks_queue.task_updates (task_id, agent, host, session_id, kind, message, created_at)
  SELECT id, :'agent', :'host', NULLIF(:'session', ''), 'decision', 'UNBLOCKED: ' || :'message', clock_timestamp()
  FROM updated
  RETURNING task_id
)
SELECT ref FROM updated;
SQL
)
  require_value "$out" "$ref (must be blocked)"
  echo "$ref unblocked (pending)"
}

cmd_add() {
  local project="${1:?usage: add <project> <task|bug> <priority 1-4> <title> [description] [labels]}"
  local kind="${2:?kind}" prio="${3:?priority}" title="${4:?title}" desc="${5:-}" labels="${6:-}" out
  case "$kind" in task|bug) ;; *) echo "kind must be task or bug" >&2; exit 2;; esac
  case "$prio" in 1|2|3|4) ;; *) echo "priority must be 1-4" >&2; exit 2;; esac
  out=$(sqlv -v project="$project" -v kind="$kind" -v prio="$prio" -v title="$title" \
             -v descr="$desc" -v labels="$labels" <<'SQL'
INSERT INTO tasks_queue.tasks (project_id, kind, title, description, priority, labels)
SELECT id, :'kind', :'title', :'descr', :'prio'::smallint,
       CASE WHEN :'labels' = '' THEN '{}'::text[]
            ELSE ARRAY(
              SELECT btrim(value)
              FROM unnest(string_to_array(:'labels', ',')) AS value
              WHERE btrim(value) <> ''
            )
       END
FROM tasks_queue.projects
WHERE slug = :'project' OR repo_name = :'project'
LIMIT 1
RETURNING ref;
SQL
)
  require_value "$out" "project $project"
  echo "created $out"
}

cmd_record_bug() {
  local repo="${1:?repository name required}" key="${2:?stable key required}"
  local priority="${3:?priority required}" status="${4:?status required}"
  local title="${5:?title required}" description="${6:?description required}"
  local label="${7:?label required}" preview=false out
  case "${8:-}" in
    '') ;;
    --preview) preview=true ;;
    *) return 2 ;;
  esac
  [[ "$key" =~ ^[a-zA-Z0-9._:/-]+$ && "$label" =~ ^[a-z0-9-]+$ ]] || return 2
  case "$priority" in 1|2|3|4) ;; *) return 2;; esac
  case "$status" in pending|done|cancelled) ;; *) return 2;; esac

  out=$(sqlv -v repo="$repo" -v identity="source:$key" -v priority="$priority" \
    -v status="$status" -v title="$title" -v description="$description" \
    -v label="$label" -v preview="$preview" <<'SQL'
\if :preview
BEGIN READ ONLY;
\else
BEGIN ISOLATION LEVEL READ COMMITTED;
SELECT id FROM tasks_queue.projects WHERE repo_name = :'repo' AND active FOR NO KEY UPDATE
\g /dev/null
\endif
WITH project AS (
  SELECT id FROM tasks_queue.projects WHERE repo_name = :'repo' AND active
), existing AS (
  SELECT t.ref FROM tasks_queue.tasks t JOIN project p ON p.id = t.project_id
  WHERE t.kind = 'bug' AND :'identity' = ANY(t.labels)
  ORDER BY t.id LIMIT 1
)
\if :preview
SELECT COALESCE((SELECT 'exists ' || ref FROM existing),
                (SELECT 'would create' FROM project), 'NO_MATCH');
\else
, inserted AS (
  INSERT INTO tasks_queue.tasks
    (project_id, kind, title, description, priority, status, labels, finished_at)
  SELECT id, 'bug', :'title', :'description', :'priority'::smallint, :'status',
         ARRAY[:'label', :'identity'], CASE WHEN :'status' <> 'pending' THEN now() END
  FROM project WHERE NOT EXISTS (SELECT FROM existing)
  RETURNING ref
)
SELECT COALESCE((SELECT 'exists ' || ref FROM existing),
                (SELECT 'created ' || ref FROM inserted), 'NO_MATCH');
\endif
COMMIT;
SQL
)
  if [ "$out" = NO_MATCH ]; then echo "NO_MATCH $repo" >&2; return 1; fi
  printf '%s\n' "$out"
}

main() {
  local c="${1:-}"; shift || true
  case "$c" in
    ping) cmd_ping;;
    register) cmd_register "$@";;
    project) cmd_project;;
    projects) cmd_projects;;
    next) cmd_next "$@";;
    claim) cmd_claim "$@";;
    mine) cmd_mine;;
    show) cmd_show "$@";;
    list) cmd_list "$@";;
    note) cmd_note "$@";;
    set-branch) cmd_set_branch "$@";;
    set-pr) cmd_set_pr "$@";;
    status) cmd_status "$@";;
    release) cmd_release "$@";;
    unblock) cmd_unblock "$@";;
    add) cmd_add "$@";;
    record-bug) cmd_record_bug "$@";;
    ""|-h|--help|help) usage;;
    *) echo "Unknown command: $c" >&2; usage >&2; exit 2;;
  esac
}
main "$@"
