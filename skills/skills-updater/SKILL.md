---
name: skills-updater
description: Check, install if missing, and update the five Cubiq agent skills globally on this machine from the canonical skills repository. Use only when explicitly asked to update the global skills.
---

# Global Skills Updater

Ensure the global copies of `task-queue`, `security-audit`, `cubiq-repo-status`,
`git-push`, and this `skills-updater` skill exist and match the canonical
`minimo-io/skills` repository. Install missing skills and update existing ones.
These skills are shared by projects on this machine; never install them into
individual project repositories.

This skill can also be run from its source in the `minimo-io/skills`
repository when its global copy is missing. If the skill is absent globally
and no source copy is loaded, it cannot be invoked by its name; bootstrap it
with the install command in the README, then open a new session.

## Authorization and scope

- Run only when the user explicitly asks to update the global skills. Merely
  asking whether updates exist is not authorization to install them.
- Update exactly these directories under `~/.agents/skills/`:
  `task-queue`, `security-audit`, `cubiq-repo-status`, `git-push`, and
  `skills-updater`.
- Do not update, remove, or install any other skill. Do not edit project files,
  task-queue data, schemas, automation schedules, or credentials.
- Do not run a security audit, create tickets, send email, commit, or push as
  part of a skills update.
- The canonical source is
  `https://github.com/minimo-io/skills`, branch `main`. Do not use a possibly
  stale local checkout as the source.

## Update procedure

1. Confirm Bash, Git, `npx`, and `~/.agents/skills/` are available. For each
   target path, allow it to be absent; mark it as needing installation. If an
   existing target is not a directory or is a symlink, stop and report the
   discrepancy rather than overwriting an unexpected location.
2. Record which of the five target directories already exist and the names of
   all global skill directories. Keep this baseline for post-install checks.
3. Install all five skills together for OpenCode. The Skills CLI creates
   missing target directories and replaces stale copies:

   ```bash
   npx --yes skills add https://github.com/minimo-io/skills \
     --skill task-queue --skill security-audit --skill cubiq-repo-status \
     --skill git-push --skill skills-updater \
     --global --agent opencode --yes
   ```

   Do not treat a security-risk warning as proof of failure or success; check
   the install command's exit status and perform the verification below.
4. Clone the current `main` to a uniquely named temporary directory under
   `/tmp/opencode`. Record its commit SHA:

   ```bash
   mkdir -p /tmp/opencode
   VERIFY_DIR="$(mktemp -d /tmp/opencode/skills-updater.XXXXXX)"
   trap 'rm -rf -- "$VERIFY_DIR"' EXIT
   git clone --quiet --depth 1 --branch main \
     https://github.com/minimo-io/skills "$VERIFY_DIR/source"
   SOURCE="$VERIFY_DIR/source"
   SOURCE_COMMIT="$(git -C "$SOURCE" rev-parse HEAD)"
   ```

   Then compare each complete source skill directory to its installed
   counterpart:

   ```bash
   diff -qr "$SOURCE/skills/task-queue" "$HOME/.agents/skills/task-queue"
   diff -qr "$SOURCE/skills/security-audit" "$HOME/.agents/skills/security-audit"
   diff -qr "$SOURCE/skills/cubiq-repo-status" "$HOME/.agents/skills/cubiq-repo-status"
   diff -qr "$SOURCE/skills/git-push" "$HOME/.agents/skills/git-push"
   diff -qr "$SOURCE/skills/skills-updater" "$HOME/.agents/skills/skills-updater"
   ```

   Here, `SOURCE` is the `skills` repository in that temporary clone. All five
   comparisons must succeed with no differences. Remove only the temporary
   directory created by this run after verification.
5. Confirm all five target directories now exist. Confirm that no global skill
   outside these five was added, removed, or modified, and run:

   ```bash
   bash -n "$HOME/.agents/skills/task-queue/scripts/tasks.sh"
   ```

6. Report which targets were newly installed versus updated, the source commit,
   the five comparison results, and any installer warnings. If installation,
   comparison, or syntax verification fails, clearly report which checks failed;
   do not claim the update succeeded or silently retry.

The updater refreshes its own installed copy as well. The current session may
still have the prior instructions in context, so use a new session to rely on
the refreshed versions. This skill does not schedule automatic updates.
