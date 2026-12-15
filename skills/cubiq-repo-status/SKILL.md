---
name: cubiq-repo-status
description: Read-only check of local checkouts for every repository configured in Cubiq Dashboard, including worktree changes and commits ahead of upstream.
---

# Cubiq repository status

Report which locally available repositories configured as Cubiq Dashboard
products have pending local work. This skill is strictly read-only.

## Inventory

Use every row in the Dashboard `products` table as the inventory; do not filter
by `enabled`, online status, or task-queue registration. From
`/home/cubiq-dev/cubiq/cubiq/cubiq-dashboard`, load its database environment with
`scripts/migration-env.mjs` and query `slug`, `name`, and `github_url` inside a
`READ ONLY` transaction. Pass `DATABASE_URL` directly to the PostgreSQL client;
never print, copy, or store its value.

Report products without a repository URL as an inventory gap. Do not infer a
repository from a similar name.

## Match local checkouts

Search local checkouts under `/home/cubiq-dev/cubiq` (or a workspace root the
user specifies). Match each checkout's `origin` to the Dashboard URL by exact
Git host, owner, and repository identity; ignore URL scheme, optional
credentials, and a trailing `.git` only for comparison. Never print remote
URLs containing credentials. Check every matching checkout, including
worktrees; do not assume one checkout per repository.

For each checkout, collect:

- Current branch (or detached HEAD).
- Counts of staged changes, unstaged changes, and untracked files, from
  `git status --porcelain=v1 --untracked-files=all`. Do not print diffs or file
  contents. Ignored files are outside this check.
- Local commits ahead of and behind the configured upstream, when one exists.
  Use local tracking refs only; do not fetch. State that ahead/behind counts
  may be stale because no network refresh was performed. If there is no
  upstream, report that the pending-push count cannot be determined.

A repository is **pending locally** if it has any staged, unstaged, or
untracked files, or commits ahead of its upstream. A behind-only repository is
not pending local work, but report it separately.

## Report

Summarize:

1. Product/repository inventory count and any products with missing or
   ambiguous repository identity.
2. Repositories with local file changes or commits ahead, showing branch,
   checkout path, and counts.
3. Repositories that are behind-only, have no upstream, or have no local
   checkout.
4. Repositories checked and clean.

If multiple products point to the same verified repository, list their product
names together. If a repository has multiple local checkouts, report each
checkout separately.

Do not run `fetch`, `pull`, `stash`, `checkout`, `reset`, `clean`, `add`,
`commit`, or `push`. Do not open or report file contents, secrets, or diffs.
