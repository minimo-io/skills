# Skills

Reusable agent workflows published from this repository.

## Available skills

| Skill | Description |
| --- | --- |
| [task-queue](skills/task-queue/SKILL.md) | Work repository-scoped tasks and bugs in the shared PostgreSQL queue, including bug analysis before execution. |
| [security-audit](skills/security-audit/SKILL.md) | Defensively review source code and record verified high/critical security bugs using `task-queue`. |
| [git-status](skills/git-status/SKILL.md) | Read-only, brief status of local changes and pending commits for the current repository or Dashboard-configured repositories. |
| [skills-updater](skills/skills-updater/SKILL.md) | On request, update and verify the five Cubiq skills installed globally on this machine. |
| [git-push](skills/git-push/SKILL.md) | Analyze changes, bump the version, commit, and push automatically. |
| [postman-docs](skills/postman-docs/SKILL.md) | Create and maintain accurate, safely documented API collections and examples in Postman. |
| [borum-talks](skills/borum-talks/SKILL.md) | Write blog posts, updates, logs, or essays in the Gonzo Coder / Borum voice. |
| [youtube-search](skills/youtube-search/SKILL.md) | Find and verify YouTube videos for a subject and target languages. |

## Install skills globally

Install skills for the current user/machine with the [Skills CLI](https://skills.sh).
`security-audit` and `task-queue` are separate sibling skills; install both so
the auditor can use the queue workflow:

```bash
npx --yes skills add https://github.com/minimo-io/skills \
  --skill security-audit --skill task-queue --skill git-status \
  --skill git-push --skill skills-updater \
  --global --agent '*' --yes
```

Run the installation once per agent host, not once per project. These five
skills are maintained by `skills-updater`. Install `postman-docs` separately:

```bash
npx --yes skills add https://github.com/minimo-io/skills \
  --skill postman-docs --global --agent '*' --yes
```

The CLI places shared skill sources under the global location and makes them
available in each targeted agent's global skill directory:

```text
~/.agents/skills/
├── security-audit/SKILL.md
├── git-status/SKILL.md
├── git-push/SKILL.md
├── skills-updater/SKILL.md
├── postman-docs/SKILL.md
└── task-queue/
    ├── SKILL.md
    └── scripts/tasks.sh
```

Use a skill by asking the agent to perform the relevant workflow or explicitly
mentioning `@security-audit`, `@task-queue`, `@git-status`, `@git-push`,
`@skills-updater`, or `@postman-docs`.
`security-audit` handles the review and evidence; `task-queue` handles
repository identity and ticket operations. They are not nested inside one
another.

### Update the global skills

The installed copies do not update automatically when this repository changes.
On this machine, ask `@skills-updater` to update the global skills. It installs
any missing copies and refreshes `task-queue`, `security-audit`,
`git-status`, `git-push`, and itself from
the latest `main`, then compares the installed directories with the source and
reports the commit. It does not modify individual project repositories or
schedule background updates. Start a new agent session after updating so it
loads the refreshed instructions.

If `skills-updater` itself is missing, bootstrap all five global skills with
the install command above (or ask an agent working from this repository to read
`skills/skills-updater/SKILL.md` and follow it). Open a new session afterward.

## Configure the shared task queue

Requirements: Bash, Git, `psql`, and access to the PostgreSQL database that
hosts the shared queue. The task-queue script reads `DATABASE_URL` from the process
environment, then `~/.config/task-queue/env`, then the current repository's
`.env`. For regular use, prefer the user-level file and restrict it to the
current user:

```bash
mkdir -p ~/.config/task-queue
cp ~/.agents/skills/task-queue/assets/env.example ~/.config/task-queue/env
chmod 600 ~/.config/task-queue/env
```

Set `DATABASE_URL` locally in that file to the intended writable queue
database. Never paste it into chat or print it in logs. If the queue is shared
with a dashboard or another application, use the database configured by that
consumer and follow its schema/migration ownership. Do not run the skill's
initial `database/schema.sql` against an existing queue or register
repositories unless explicitly requested.

Set the script path once for the shell examples below:

```bash
TASK_QUEUE_SCRIPT="$HOME/.agents/skills/task-queue/scripts/tasks.sh"
```

## Task-queue command reference

These commands are **read-only**:

```bash
bash "$TASK_QUEUE_SCRIPT" ping
bash "$TASK_QUEUE_SCRIPT" project       # resolve this checkout from its origin repo name
bash "$TASK_QUEUE_SCRIPT" projects      # list active registered repos
bash "$TASK_QUEUE_SCRIPT" list my-repo pending
bash "$TASK_QUEUE_SCRIPT" show TASK-0000001
```

These commands **write to the shared database** and must only be used when the
requested workflow authorizes that write:

```bash
bash "$TASK_QUEUE_SCRIPT" next my-repo
bash "$TASK_QUEUE_SCRIPT" claim TASK-0000001
bash "$TASK_QUEUE_SCRIPT" note TASK-0000001 progress "Implemented the change."
bash "$TASK_QUEUE_SCRIPT" status TASK-0000001 done "Verification passed."
bash "$TASK_QUEUE_SCRIPT" release TASK-0000001 "Handing the task back."
```

`next` claims an item; do not use it just to inspect pending work. Use `list
<project> pending` for inspection. Projects are matched by exact repository
name; do not use a similarly named project as a substitute. See
[`task-queue/SKILL.md`](skills/task-queue/SKILL.md) for the complete workflow
and command set.

### Execute a queued bug

In a task-management application that launches agents from queued items,
select the bug and start its execution. For example, Cubiq Dashboard offers
**Tareas → Ejecutar**. The consumer should launch a session for that exact
ticket. Before editing, the agent checks the report against the current code
and records the root cause, intended fix, and verification plan in the ticket
history. It then works within the ticket's scope. If a decision is needed,
the question and options go in the blocked ticket. For analysis without
implementation, specify that scope in the ticket description before launch.

The old `.bugs/solutions/` proposal workflow is no longer an active skill.
Existing proposal files are retained as historical records; new bug work
belongs in the shared queue and is executed from its task.

## Register a bug idempotently

`record-bug` creates a queue bug for an **already registered, active repository**.
It requires a stable source key and returns an existing ticket with the same
key rather than creating a duplicate. The key is stored in a label as
`source:<key>`; keep it stable across reruns. It does not claim or close a
ticket.

```text
tasks.sh record-bug <repo> <key> <priority> <pending|done|cancelled> <title> <description> <label> [--preview]
```

- Priority `1` is urgent/critical; `2` is high. Security findings use label
  `security`.
- Use `pending` for a new issue. `done` and `cancelled` are for explicit
  historical imports, not new audit findings.
- `--preview` performs a read-only check: it reports `would create`, `exists
  BUG-…`, or `NO_MATCH <repo>` without inserting a row.
- Without `--preview`, a new ticket is written to the shared database. An
  unknown/inactive project returns `NO_MATCH`; the command never registers a
  project automatically.

Preview then create a verified high-severity security bug:

```bash
args=(cubiq-api security:authorization:src/routes/orders.ts:list 2 pending \
  "Order listing missing authorization" \
  "Commit <sha>; src/routes/orders.ts:123. Evidence: the handler returns another user's order without checking ownership. Recommended fix: enforce ownership before returning the record." \
  security)

bash "$TASK_QUEUE_SCRIPT" record-bug "${args[@]}" --preview
# After reviewing the preview and confirming publication is authorized:
bash "$TASK_QUEUE_SCRIPT" record-bug "${args[@]}"
```

Do not put credentials, personal data, exploit payloads, or step-by-step attack
instructions in a ticket. If the project is not registered, report that
blocker; do not reassign the finding or register the project without approval.

## Use `security-audit`

Ask the agent to audit an authorized repository, for example:

```text
@security-audit Review the current repository for confirmed high or critical
security defects. Use task-queue to preview findings first; do not publish
until I authorize ticket creation.
```

The audit is a defensive, static source review. It does not run exploits,
probe live services, read secrets, or modify application code. Only verified
high/critical findings are eligible for tickets: priority `2` for high or `1`
for critical, `kind=bug`, label `security`. The skill checks repository
identity and existing tickets, reports incomplete coverage, and does not claim
or close tasks.

For a scheduled audit, configure an OpenCode automation to load both sibling
skills, read the current authorized repository inventory, and explicitly
authorize only the intended `record-bug` writes. Review the scope, schedule,
repository access, and write policy before enabling it. Scheduling is an
OpenCode automation, not a cron script shipped in this repository.
