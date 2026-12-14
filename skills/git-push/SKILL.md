---
name: git-push
description: Rules for committing, bumping versions, and pushing to git. Use whenever asked to commit, save, bump version, push, push to remote, or release, or when asked to "bump commit and push", "commit and push", or "just push" — or before you run any git write command yourself.
---

# Git Bump / Commit / Push

1. `git pull` first, at the start of a session.
2. Never commit without an explicit order ("commit", "commit and push", "save"). Fixing a bug is not a commit order.
3. Never push without an explicit order. If told "commit and push", push right after committing — don't ask again. If only told "commit", stop there.
4. Commit messages start with `AGENT:`.
5. Always `git add -A` before committing.
6. State the most important changes in the commit message. End the message with the number of other changes, and omit `+0 changes` when there are no other changes. Example: `AGENT: Login screen bug fix, new helper function for username fetch +18 changes`.
7. Before committing, show staged files + a short diff summary.
8. Commit and bump are independent — a commit order never implies a bump, and a bump order never implies a commit. Only bump when explicitly told to ("bump", "bump version", "release"), or if the repo's own convention is to bump on every commit (check first, don't assume). Bump BEFORE committing, never after. Always bump **patch** unless explicitly told to bump minor or major.
    - Node/Tauri: `package.json` (and `src-tauri/tauri.conf.json` if present, keeping both numbers equal).
    - Go: a version string, usually one of — a `VERSION` file, a `const Version = "x.y.z"` (e.g. in `version.go` or `main.go`). Check which one the repo actually uses before bumping; don't add a new mechanism.
9. Never commit secrets (.env, keys, tokens).
10. Confirm before destructive commands: force push, `reset --hard`, `checkout --` (discards changes), `clean -fd`, branch deletion.
11. Prior bumps/commits/pushes earlier in the conversation are not standing permission — each one needs its own explicit ask.
