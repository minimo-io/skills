---
name: git-push
description: Analyze local changes, bump the version, commit, and push automatically. Use whenever the user invokes @git-push or asks to commit, save, bump, push, release, "bump commit and push", "commit and push", or "just push" — or before you run any git write command yourself.
---

# Git Bump / Commit / Push

Invoking this skill (for example `@git-push`) is explicit authorization to run
the complete workflow on the current repository without asking for another
confirmation: inspect the changes, bump the version, stage, commit, and push.

Do not ask whether to commit, whether to bump, or whether to push. Only stop
when the target repository is ambiguous, a secret is present, the branch has
diverged, or a git command fails.

This skill authorizes git operations only. It never authorizes deploys, builds,
container restarts, production configuration changes, or changes to a different
repository.

## Workflow

1. Resolve the target repository from the current working directory or the
   repository the user named. If the working directory is not a git repository
   and the target is ambiguous, stop and ask which repository to use.
2. Run `git status --short --branch`. Inspect staged, unstaged, and untracked
   changes with `git diff`, `git diff --cached`, and the relevant untracked
   files.
3. If the branch is behind its upstream and the working tree is clean, run
   `git pull --ff-only`. If the tree is dirty or the branch has diverged, do not
   stash, reset, or discard anything; stop and report the blocker.
4. If there are no local changes and no commits ahead of the upstream, report
   that there is nothing to commit or push and stop. If there are no local
   changes but commits ahead, push them and report the result.
5. If there are local changes, identify what changed and summarize the main
   change(s) for the commit message.
6. Bump the version before committing:
   - Always bump **patch** unless the user explicitly asked for minor or major.
   - Use the repository's existing mechanism. For Node/Tauri, update
     `package.json` and `src-tauri/tauri.conf.json` if present, keeping both
     numbers equal. For Go, update the existing version file or version
     constant. For other repositories, use the version file or constant the
     project already uses.
   - Do not add a new versioning mechanism. If the repository has no version
     mechanism, skip the bump and say so in the final report.
7. `git add -A`.
8. Create a commit message that starts with `AGENT:`, states the most important
   changes, and ends with the number of other changes. Omit `+0 changes` when
   there are no other changes. Example:
   `AGENT: Login screen bug fix, new helper function for username fetch +18 changes`.
9. Push the current branch to its upstream. If it has no upstream but `origin`
   exists, push with `git push -u origin HEAD`. Do not ask for another
   confirmation.
10. Report the branch, commit hash, push result, whether a bump was applied or
    skipped, and any remaining risk.

## Safety

- Never commit secrets such as `.env` files, private keys, tokens, credentials,
  or generated secrets. If a secret is present in the changes, stop before
  staging or committing and report it.
- Before committing, confirm the staged file list does not contain secrets.
- Confirm before destructive commands: force push, `reset --hard`, `checkout --`
  (discards changes), `clean -fd`, branch deletion.
- If `git pull` produces conflicts, stop and report them. Do not resolve
  conflicts automatically.
- Each invocation of this skill authorizes one complete run on the current
  changes. It is not standing permission for later changes.
