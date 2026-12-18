---
name: task-queue
description: Work with a shared PostgreSQL queue of repository-scoped tasks and bugs. Use for tasks launched by a queue consumer or agent, and when asked to inspect, plan, claim, update, release, or finish a TASK-n or BUG-n.
---

# Shared Task Queue

Use this skill to read and update the shared task queue for the exact repository
you are working in. The queue is PostgreSQL in the `tasks_queue` schema. The
command-line script uses `psql`; it does not call a web API.

## Safety and scope

- Resolve the current repository before you read or claim work. Never guess a
  project from a task title, linked session, or similar repository name.
- Work on one queue item per user request. Do not claim another item when you
  finish.
- `next`, `claim`, `release`, `unblock`, `status`, `note`, and registration
  commands write to the database. Run them only when they match the user's
  request.
- Never print or copy database URLs, passwords, tokens, or environment files.
  If `DATABASE_URL` is missing, stop and ask the user to configure it.
- Follow the repository's own instructions for branches, tests, commits, and
  pushes. Do not commit or push unless the user authorizes it.
- Do not change queue schema, projects, or task definitions unless requested.

## Install

Install this skill from the canonical repository:

```bash
npx skills add https://github.com/minimo-io/skills --skill task-queue
```

Add `--global` for a user-level install. This repository's older `tasks` skill
tracks Markdown task files inside a project; this `task-queue` skill operates the
shared PostgreSQL queue. They are separate tools.

## Resolve the installed script path

The agent usually runs commands from the target project, not from this skill's
folder. Resolve this skill's installed directory first, then set the absolute
script path. Do not assume `scripts/tasks.sh` is relative to the project:

```bash
TASK_QUEUE_SCRIPT=/absolute/path/to/task-queue/scripts/tasks.sh
bash "$TASK_QUEUE_SCRIPT" project
```

Use the path for the skill that was loaded. If multiple copies are installed,
prefer the copy that provided these instructions.

## Configure the database

Requirements: Bash, Git, `psql`, and access to the PostgreSQL database.

The script looks for `DATABASE_URL` in this order:

1. The process environment.
2. `~/.config/task-queue/env`.
3. `.env` in the current Git repository root.

Keep the config outside source control and restrict its permissions:

```bash
mkdir -p ~/.config/task-queue
cp /absolute/path/to/task-queue/assets/env.example ~/.config/task-queue/env
chmod 600 ~/.config/task-queue/env
```

Edit the file locally and set `DATABASE_URL` to the intended queue database.
Never paste its value into chat or logs. The `.env` fallback is convenient for
development; prefer the user-level config for regular use.

For a new database only, install the schema once:

```bash
psql "$DATABASE_URL" --single-transaction \
  -f /absolute/path/to/task-queue/database/schema.sql
bash "$TASK_QUEUE_SCRIPT" ping
```

The schema creates objects only in `tasks_queue`. Existing installations should
use their versioned migrations; do not rerun the initial schema to upgrade a
database. Apply schema changes only when the user or repository maintainer
requests them.

## Repository identity

The queue identifies a project by the exact repository name: the final path
component of the `origin` Git remote, without `.git`. The owner and full URL do
not affect identity. Two repositories with the same name cannot share this
queue; stop and ask the user to resolve that collision.

Run:

```bash
bash "$TASK_QUEUE_SCRIPT" project
```

- A project slug means the repository is registered in the task queue.
- `AVAILABLE <repo>` means it is not registered in the queue yet, but it is an
  enabled Dashboard product with a matching GitHub repository URL and can be
  selected when creating a task in the Dashboard.
- `NO_MATCH <repo>` means it is neither registered in the queue nor available
  from the Dashboard product catalog. Ask the user before registering it.
- `PRODUCT_CATALOG_UNAVAILABLE` means this database cannot check Dashboard
  products. Check `DATABASE_URL`; do not treat this as `NO_MATCH`.
- `NOT_IN_A_REPO` or `NO_REMOTE` means Git cannot identify the repository.
- Never claim work for another project to bypass a missing registration.

Only register or change project metadata when the user asks:

```bash
bash "$TASK_QUEUE_SCRIPT" register my-repo "My Repo" \
  https://github.com/org/my-repo main "Test: pnpm test"
```

## Task references and model

Tasks and bugs use one shared numeric ID sequence. A reference has a minimum of
seven digits, for example `TASK-0000002` or `BUG-0000012`. The width grows with
the ID; it does not truncate when the sequence exceeds seven digits.

The CLI accepts older four-or-more-digit references and resolves them to the
same numeric ID. For example, `TASK-0002` resolves to `TASK-0000002`. Use the
canonical reference in new branch names and progress notes.

- `kind`: `task` (new work) or `bug` (something broken).
- Security findings are bugs with the `security` label and priority 1 or 2.
- For authorized security reports or one-time legacy imports, use
  `record-bug <exact-repo-name> <stable-key> <priority> <pending|done|cancelled> <title> <description> <label> [--preview]`.
  The `--preview` form is read-only. An existing bug with the same `source:<stable-key>`
  label in that repository is returned without changing it; keep that label for
  repeat imports. The command requires an active queue registration and does not
  claim a bug. Use `pending` for new findings; historical imports may initialize
  resolved entries as `done` or withdrawn entries as `cancelled`.
- Priority: 1 urgent, 2 high, 3 normal, 4 low.
- Queue order: priority, creation time, then numeric ID.
- Status: `pending`, `in_progress`, `blocked`, `in_review`, `done`, `failed`,
  or `cancelled`.
- `pending` with `attempts > 0` means the item was released after a previous
  attempt.
- Use `in_review` only when the user requested a pull request.
- The queue has no heartbeat, timeout, or automatic requeue. A stale
  `in_progress` item remains claimed until a human releases it.

## Commands

```bash
bash "$TASK_QUEUE_SCRIPT" ping
bash "$TASK_QUEUE_SCRIPT" projects
bash "$TASK_QUEUE_SCRIPT" next <project|*> [task|bug]
bash "$TASK_QUEUE_SCRIPT" claim TASK-0000012
bash "$TASK_QUEUE_SCRIPT" mine
bash "$TASK_QUEUE_SCRIPT" show TASK-0000012
bash "$TASK_QUEUE_SCRIPT" list <project|*> [status]
bash "$TASK_QUEUE_SCRIPT" note TASK-0000012 progress "Implemented the API."
bash "$TASK_QUEUE_SCRIPT" set-branch TASK-0000012 task/TASK-0000012-slug /path/to/worktree
bash "$TASK_QUEUE_SCRIPT" set-pr TASK-0000012 https://github.com/org/repo/pull/123
bash "$TASK_QUEUE_SCRIPT" status TASK-0000012 done "Tests pass."
bash "$TASK_QUEUE_SCRIPT" release TASK-0000012 "What is complete and what remains."
bash "$TASK_QUEUE_SCRIPT" unblock TASK-0000012 "The human decision or answer."
bash "$TASK_QUEUE_SCRIPT" add <project> <task|bug> <priority 1-4> <title> [description] [labels]
```

`next` and `claim` lock the selected row with `FOR UPDATE SKIP LOCKED`; two
agents cannot claim the same pending item.

## Workflow

1. Resolve the exact current project with `project`. Stop if it is not registered.
2. When the user asks you to pick up work, claim one item with `next <project>`
   or claim the explicitly named reference.
3. Read the complete item and its history with `show`. Read its project notes;
   they define the repository's test command and conventions.
4. Follow the repository's branch/worktree instructions. Record the branch and
   worktree with `set-branch` when the project uses them.
   For a bug, follow **Analyze a bug before editing** below.
5. Record useful progress with `note`. Keep notes factual and include decisions,
   blockers, and handoff details.
6. Verify the acceptance criteria and run the required tests. Do not mark an
   item `done` while work is unverified or still blocked.
7. Commit, push, or open a pull request only when the user authorized that
   action. Use `in_review` only after the requested pull request exists; record
   its URL with `set-pr`.
8. On success, record the result and set `done`. If blocked, set `blocked` with
   the decision needed. If you must return the work, use `release` with a clear
   handoff message.
9. Report the outcome and stop. Do not claim a second item.

## Analyze a bug before editing

When a task-queue consumer launches a bug for execution, work on the exact bug
in the launch prompt. For example, a project dashboard may launch a task when
someone selects **Execute**. This is an execution request for the ticket's
scope; analysis is the first part of the work, not a separate approval step.

1. Read the ticket history and the relevant code at the current commit.
   Check whether the reported behavior is still present and identify the root
   cause. Cite file and line and distinguish confirmed evidence from unknowns.
   For security bugs, use static evidence and omit exploitation steps.
2. Choose the smallest correct fix. Where there are meaningful alternatives,
   compare tradeoffs. Note regression risks and how to verify the result.
   Record the finding and intended fix as a `progress` note on the ticket so
   it is visible to the queue consumer.
3. Continue within the ticket's scope. If a product, security, or scope
   decision is needed, use the existing `blocked` workflow and record the
   question, context, and options in the ticket. If the bug is already fixed,
   record the evidence and verify before closing it without code changes. If
   it cannot be verified and you need more information, block it instead of
   guessing or marking it done.

If the ticket explicitly requests analysis only, an execution launched by a
queue consumer still records the analysis and recommendation in the ticket and
completes that deliverable without implementing a fix. If asked separately for
a read-only proposal outside an execution, do not claim the bug or change its
status.

## Reference-width migration

New installations get the seven-digit, non-truncating reference expression from
`database/schema.sql`. Existing installations that still use four-digit refs
need the one-time migration:

```bash
psql "$DATABASE_URL" --single-transaction \
  -f /absolute/path/to/task-queue/database/migrations/033_expand_task_reference_width.sql
```

This migration rebuilds the generated `ref` column and recreates
`tasks_queue.v_task_board`; visible refs change, but numeric task IDs and task
history remain the same. Do not apply it automatically during normal queue use.
Coordinate it with every consumer's matching versioned migration.
