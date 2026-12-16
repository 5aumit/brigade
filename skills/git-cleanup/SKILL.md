---
name: git-cleanup
description: Inspect and clean up merged or unused local/remote Git branches and worktrees after approval. Use when the Chef asks for a Git cleanup or after merging a PR.
---

# Git cleanup

Clean up stale local branches, remote branches, and worktrees without losing work.

## 1. Inspect first

Run read-only checks before changing anything:

- `git fetch --prune`
- `git worktree list` and `git -C <worktree> status -sb` for every worktree
- Local and remote branches, which ones are merged into `origin/main` or `origin/master`, and whether the local default branch is behind `origin`
- Open or recently merged PRs (`gh pr list`, if `gh` is available)

## 2. Report and ask once

Present a short list in two groups:

- **Safe to clean:** merged local branches, merged remote branches, clean merged worktrees, and fast-forwarding the local default branch.
- **Keep unless explicitly told otherwise:** any dirty worktree (list its uncommitted files), unmerged branch, or branch with an open PR.

Ask once for approval before deleting anything, naming any remote branches that will be deleted.

## 3. Clean up after approval

- Switch off any branch being deleted and fast-forward the default branch if clean.
- Remove approved worktrees (`git worktree remove`).
- Delete approved local branches (`git branch -d`; never force-delete `-D` without explicit permission for that branch).
- Delete approved remote branches (`git push origin --delete <branch>`).
- Report what was removed and what was kept.
