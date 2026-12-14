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

## Security audit

`skills/security-audit/SKILL.md` — reviews repository source and records verified high and critical security defects through `task-queue`.

Install `security-audit` and `task-queue` as sibling skills. The review does
not write audit artifacts into source repositories. Its only optional write
is publishing verified findings via `task-queue record-bug`.
