![Brigade](assets/wordmark-cream.png)

# Brigade

Develop with trust in yourself and your agent.

Brigade gives Expo room to investigate, implement, and verify routine work. Its ownership mapping keeps the Chef in control of meaningful decisions, scope, risk, and irreversible actions, and shows when to delegate, review, or understand the work personally.

## Principles

- Start with repository evidence and use the [smallest workflow that fits the task](AGENTS.md#routing-and-delegation).
- Default [ownership](AGENTS.md#ownership-and-status) to DELEGATE so Expo handles routine work, flagging REVIEW or UNDERSTAND only when human judgment is needed.
- [Classify unexpected findings](AGENTS.md#findings-during-work) as MINOR, MEANINGFUL, DECISION, or CRITICAL, then act accordingly.

## Commands to remember

- `/route`: recommend the smallest sufficient workflow.
- `$delegate`: dispatch one bounded coding worker (direct orders count as permission; otherwise recommend and ask first).
- `/walkthrough [pull request, branch or nothing]`: explain one diff as a short visual page, or build a zero-JS page (`--static`) for GitHub PR Artifacts. With no argument, it uses the uncommitted changes.
- `/git-cleanup`: inspect worktrees and local/remote branches, then remove approved merged items safely.
- `/reflect-brigade`: inspect the current session and draft useful feedback handoffs.
- `/review-brigade-feedback`: investigate a pasted feedback handoff in this repository.

Other workflows are selected through normal conversation or `/route`.

Brigade owns only skills whose behavior is part of its core contract or directly conflicts with that contract. It does not replace or fork unrelated upstream skills.

## Install

From this repository:

```bash
bash scripts/check.sh
bash scripts/install.sh
```

The installer links the repository at `~/.agents/brigade`, then links Brigade-owned instructions into `~/.agents`, `~/.claude`, and Antigravity's `~/.gemini/config`, and writes Cursor's global rule at `~/.cursor/rules/brigade.mdc` (`alwaysApply: true`). It copies each skill into `~/.agents/skills`, because Cursor in T3 Code and Antigravity do not load skills that are links to this repository, and removes old Brigade-managed copies of retired skills. Claude Code uses links to those copies. Antigravity gets its own copies unless its skills folder is a link to `~/.agents/skills`. T3 Code runs Antigravity with its own config folder under `~/.t3/userdata/providers/antigravity/`, so the installer also links the global instructions into each existing folder there. Re-run the installer after T3 Code creates a new Antigravity provider. It installs `brigade` into `~/.local/bin` and keeps `5stack` as a temporary compatibility alias. Existing worker history remains in the old state path when present, and existing `5stack-backups` remain available for safe restoration. Before creating or replacing global instructions, it shows the change and asks for confirmation before making any changes. When replacing an existing path, it also shows its backup path. It backs up conflicting files and does not remove unrelated skills. Start a fresh agent session after installation.

Worker backends are optional. Check them with:

```bash
brigade worker capabilities
```

For noninteractive use, pass `--yes` to explicitly approve installing global instructions:

```bash
bash scripts/install.sh --yes
```

To preview changes:

```bash
bash scripts/install.sh --dry-run
```

Use `--claude-dir PATH`, `--cursor-dir PATH`, `--antigravity-dir PATH`, or `--t3-dir PATH` to select the Claude Code, Cursor, Antigravity, or T3 Code data directory for tests or another installation location.

To remove Brigade-owned links and skill copies and restore safe backups:

```bash
bash scripts/uninstall.sh
```

Each skill copy contains a `.brigade-copy` file that records its original contents. The uninstaller removes only folders with this file. If a backup is a link to a path that no longer exists, the uninstaller leaves it in the backup folder and reports it. If you edited a copy, the installer and the uninstaller stop before they change anything and name the folder. Make skill changes in this repository, then run `bash scripts/install.sh` to refresh the copies.

Run the uninstaller before moving this repository. If it was already moved, restore the old path temporarily or inspect and remove the broken Brigade links manually. The uninstaller deliberately leaves links it cannot prove belong to the current checkout.

## Update

After the first installation of a version that includes the updater, run:

```bash
brigade update
```

The command updates the checkout used by the installation, regardless of your current directory. It requires a clean `master` branch and fetches `origin/master`. It checks the fetched revision with `bash scripts/check.sh` in a temporary checkout before advancing the installed checkout. It stops for local edits, unfinished Git operations, local commits outside `origin/master`, or failed checks. It does not stash edits, reset files, or merge diverging history.

The `brigade` command and the global instructions are links, so they use the updated files. `brigade update` also refreshes the skill copies in the default locations. For other locations, run `bash scripts/install.sh` with your paths. Start a fresh agent session to load updated instructions. If a change adds or removes other installation links, run `bash scripts/install.sh` from the updated checkout to review those link changes.

If your installed skills are links from an older version, run `bash scripts/install.sh` once to replace them with copies.

Older installations need one manual Git update before `brigade update` is available. Save local edits before updating the installation checkout with `git pull --ff-only`.

## Target projects

Brigade does not add its own persistent files or directories to target projects. Expo recovers context from code, tests, Git, existing documentation, trackers, and the active session. Normal project artifacts are created only when the task requests them and should follow the repository's conventions.

Feedback about Brigade stays in chat. A project session produces a sanitized prompt that the Chef may copy into a Brigade development session. Nothing is stored or sent automatically.

## Maintaining Brigade

Normal users install and use Brigade. They do not need to run the scenarios in `evals/`.

GitHub Actions runs `bash scripts/check.sh` for pull requests and pushes to `master`. The `Repository checks` job uses a fresh Linux checkout. It runs static checks, automated tests, and installer checks without agent services, model calls, or account secrets. Require this check before merging changes to `master`.

Maintainers use the scenarios to check Brigade behavior after a change. Changes should update or add a focused scenario in `evals/scenarios.md`, then exercise relevant scenarios in fresh sessions. Pasted feedback should be investigated with `/review-brigade-feedback` before changing Brigade.
