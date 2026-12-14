# Lessons learned

## `git-commit-workflow` renamed to `git-push`; repo `AGENTS.md` removed (2026-12-14)

- Use `skills/git-push/` (frontmatter `name: git-push`). The old name `git-commit-workflow` is gone from `README.md` and the skill folder; do not reintroduce it.
- This repo no longer has a root `AGENTS.md`. Do not recreate it. Generic `AGENTS.md` references inside `bug-implementer` and `bug-solution-planner` mean the target project's file, not this repo's.

## Legacy file-based `tasks` skill removed

- The legacy `tasks` skill and `.tasks/TASKS.md` were removed in `ae7ab2c`. Do not recreate them, and do not treat the old `.tasks/` guidance as current.
- Use the shared PostgreSQL `skills/task-queue/` skill for repository tasks and bugs. Resolve its script from the installed skill path, not from the target repository.
- A skill name in `README.md` and its install command must match the actual directory name under `skills/` (for example `borum-talks`, not `borum-writer`). Check both places after any rename.

## Installable skills live in a `skills/` container

- For the `npx skills` CLI to discover and install individual skills, each skill folder must sit under a top-level `skills/` container, one level deep: `skills/<skill-name>/SKILL.md`. This matches the cloudflare/security-audit-skill layout.
- Users install one skill at a time: `npx skills add <repo> --skill <name>`.
- Install URLs in `README.md` must point to the canonical repo `https://github.com/minimo-io/skills`. The legacy `borumbombum/skills` repo is stale and misses recent skills.
- This repo has no version file, tags, or bump convention. Do not add a version-bump mechanism; commit changes without a bump.
- Pushing to GitHub failed over SSH (unrecognized identity). Fixed by switching the remote to HTTPS (`git@github.com:...` → `https://github.com/...`) so `gh`'s credentials are used.

## Shared PostgreSQL task queue skill

- Keep the PostgreSQL queue operator separate from the repository-local
  `tasks` skill: publish it as `skills/task-queue/`.
- Resolve the task script from the installed skill path, not from the target
  repository's current working directory.
- Task references need a minimum width, not a fixed maximum: PostgreSQL
  `lpad(value, fixed_width, ...)` truncates values longer than that width.
  Grow the width with the ID and accept legacy references in the CLI.
- Keep schema installation separate from upgrades. Coordinate versioned
  migrations with every dashboard that reads or writes the queue.

## Skills can bundle executable scripts

- The `security-audit-runner` skill carries a shell script under `skills/security-audit-runner/scripts/`. The `npx skills` layout tolerates extra files next to `SKILL.md`; the script must be `chmod +x` and referenced with paths relative to the skill root (`$SCRIPT_DIR`).
- The `youtube-search` skill bundles its Node scripts under `skills/youtube-search/scripts/` (`yt-search.mjs`, `yt-invidious.mjs`, `yt-verify.mjs`). Reference them from the installed skill directory, never as `scripts/...` in the target repository. Keep the workflow domain-neutral: the user supplies the subject, exact-match criteria, target languages, and output shape; project-specific examples (such as whisky expressions) are examples only.
- Do not use angle-bracket placeholders in shell commands: shells parse `<` as input redirection. Use plain tokens such as `VIDEO_ID_1` in command examples.
- A working checkout copied into `/tmp/opencode/...` is temporary. Move it to a durable path (for example `~/cubiq/skills`) before you continue long-running work there, and verify `git status` in the new location.
- When a script that once lived in a standalone repo is converted into a skill, the script's default "project root" must change. `$SCRIPT_DIR/..` no longer points at the target project once the script sits in `skills/<name>/scripts/`; default to `$PWD` instead and keep an explicit `TARGET` override.

## Bug skills imported from malthaus-app

- `bug-hunter`, `bug-solution-planner`, and `bug-implementer` were copied verbatim from the malthaus-app project (`malthaus-app/.agents/skills/`) and are kept as-is here.
- They are intentionally project-coupled: Malthaus email branding and recipient, the `POST $PUBLIC_API_BASE_URL/notifications/email` + `$CUBIQ_API_KEY` transport, SvelteKit scope paths, `npm run check`, and the Tauri version-bump rule. Each project that installs them must adapt those specifics.
- Shared `.bugs/` domain: `BUGS.md` is owned by `bug-hunter` (only it adds/ticks bugs), `SOLUTIONS.md` indexes `solutions/SOLUTION-NNN.md` proposals, and `bug-implementer` applies exactly one approved solution after explicit operator approval.
