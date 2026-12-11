# Tools

Tools created in this repo, beyond the skills themselves.

## tasks.sh

`skills/task-queue/scripts/tasks.sh` reads and updates the shared PostgreSQL task
queue through `psql`.

- Resolve repositories by the exact `origin` repository name.
- Claims use `FOR UPDATE SKIP LOCKED` to prevent duplicate assignment.
- SQL values use `psql` variable quoting; the script only writes to
  `tasks_queue`.
- Database configuration comes from `DATABASE_URL`, the user's
  `~/.config/task-queue/env`, or the current repository's `.env`.
- The script accepts legacy task references and resolves them to the current
  seven-digit-minimum format.
- Commands and write effects are documented in
  [`skills/task-queue/SKILL.md`](../skills/task-queue/SKILL.md).

## YouTube search scripts

Bundled with the `youtube-search` skill under `skills/youtube-search/scripts/`. Resolve the installed skill directory first, then run by absolute path; do not assume a `scripts/` folder in the target repository. Requires Node.js 18+; no API key.

- `yt-search.mjs "query"` — native YouTube results page. Output TSV: `id<TAB>length<TAB>channel<TAB>title`. Titles may be auto-translated; do not trust them for language. Exit 1 means the source failed (network/HTTP/parse), not "no results".
- `yt-invidious.mjs "query"` — searches several public Invidious instances, dedups by video ID. Output: `id ||| title [via <instance>]`, with original-language titles preserved; per-instance status goes to stderr. Some instances disable search (401/403) and are skipped.
- `node "$YT_SCRIPTS/yt-verify.mjs" VIDEO_ID_1 VIDEO_ID_2` or `cat ids.txt | node "$YT_SCRIPTS/yt-verify.mjs"` — verifies IDs via the YouTube oEmbed endpoint. Output: `<id><TAB><author_name><TAB><title>` for live videos, otherwise `DEAD`, `BLOCK`, `INVALID`, `ERR`, or an HTTP status.

Workflow, exact-match rule, and output rules are documented in [`skills/youtube-search/SKILL.md`](../skills/youtube-search/SKILL.md).

## run-security-audit.sh

`skills/security-audit-runner/scripts/run-security-audit.sh` — runs an automated security (plus reliability, performance, code quality) audit of a target codebase.

- Invokes the Cloudflare `security-audit` skill through `opencode run` in headless mode (`--dir <target> --thinking --auto`).
- Writes artifacts to `<target>/.audit-results/` (`architecture.md`, `REPORT.md`, `FINDINGS-DETAIL.md`, `findings.json`, `raw-output-<date>.md`).
- Parses `findings.json` with `jq` into CRITICAL / HIGH / MEDIUM counts for confirmed findings.
- Optionally notifies a Telegram chat via `.env` (`TELEGRAM_BOT_TOKEN`, `TELEGRAM_CHAT_ID`) placed next to the script.
- Exit code 1 means the run was incomplete or errored — never treat that as "no issues".
- Usage: `./scripts/run-security-audit.sh` (audits `$PWD`) or `TARGET=/path/to/project ./scripts/run-security-audit.sh`.
- Prerequisites: `opencode` CLI authenticated, `jq`, and the `security-audit` skill installed in the target project (`npx skills add https://github.com/cloudflare/security-audit-skill --skill security-audit`) at `<target>/.agents/skills/security-audit/`.
