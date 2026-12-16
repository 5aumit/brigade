---
name: delegate
description: Recommend and, only after explicit permission, dispatch one bounded coding worker through the Brigade worker control plane. Use when the Chef says "worker", "ask a worker", or "delegate".
---

# Delegate bounded work

Use this skill when a separate coding agent would materially help with one bounded work unit. Do not delegate cheap deterministic inspection such as Git status, worktree listing, capability checks, or reading a small config file.

Expo remains the Chef's interface. A worker is disposable and belongs to one work unit. Never use a completed worker for unrelated work. Workers cannot dispatch other workers.

## Recommend before dispatch

Inspect the repository, current worktree occupancy, backend capability, task complexity, uncertainty, stakes, reversibility, implementation judgment, expected cost, and verification difficulty. Use `brigade worker recommend` when its deterministic profile selection helps present the result. If this session already knows backend availability and the selected configuration, do not repeat `brigade worker capabilities` or worker `--help`. Still check active-worker occupancy and preserve that configuration.

State the suggested configuration separately:

```text
Assurance: STANDARD
Ownership: DELEGATE

Suggested worker:
  backend: current/default
  harness: agy
  model: gemini-4-neon
  reasoning: medium

Reason: Localized implementation with straightforward verification.
```

Active subscriptions are Antigravity (Gemini), Claude, and Cursor (Grok Build). Codex is not an active subscription; if a GPT/Astra/Grok model is needed, use Cursor (Grok Build). Default coding worker is Gemini 4 Neon at medium reasoning (`antigravity` in T3 Code, `agy` in Herdr, or `cursor` in Orca if Orca does not accept `agy`). Use Claude Opus 5.5 or Cursor (Grok Build) when higher judgment or a second model family helps. If a worker hits a rate or quota limit, report it and offer to switch to another active subscription instead of silently substituting.

Expo recommends. The Chef may accept, override the backend, harness, model, or reasoning, or decline delegation. For `brigade worker` (Orca and Herdr), supported harnesses are `agy`, `claude`, `cursor`, and `codex`. Herdr starts them with `--kind agy`, `--kind claude`, or `--kind cursor`. Orca receives `--agent <harness>`. A recommendation, a DELEGATE ownership label, a route result, or backend availability never authorizes dispatch.

A direct Chef order to send a worker (for example, "send a Codex worker to implement this") counts as permission - do not stop to ask again unless a required detail is missing or unavailable. Otherwise, ask the Chef for explicit permission before dispatching. After approval, preserve the exact selected configuration in the worker record. Do not silently replace a requested configuration when a backend cannot honor it. Surface the limitation instead.

## Write the brief

Give the worker a concise self-contained brief, not the primary transcript. Include only relevant context:

- Goal and completion criteria.
- Relevant files, existing project artifacts, and any ignored local files (such as `.env`) that a fresh worktree needs.
- Constraints, non-goals, and important paths not to touch.
- Assurance, ownership, selected configuration, and expected verification.
- Scope rule: handle MINOR adjacent implementation details when safe. Report MEANINGFUL findings. Stop for DECISION or CRITICAL findings.
- State that the worker cannot dispatch other workers and must not create Git commits, branches, pull requests, merges, or remote changes unless existing task authority explicitly permits them.

Reference existing specifications, issues, commits, or documentation instead of copying long material into the brief.

## Dispatch and supervise

Before dispatch, inspect `git worktree list` and active `brigade worker list` records. When selecting `current` or an existing worktree, confirm its Git registration. Skip another capability probe when this session already knows the backend. Do not permit two active writers in one worktree unless the Chef expressly overrides the protection.

Use the shared control plane:

```bash
brigade worker dispatch --approved --title "..." --brief-file /path/to/brief --profile agy-neon-medium
brigade worker list
brigade worker status <id> --refresh
brigade worker send <id> "Follow-up for this work unit"
brigade worker open <id>
brigade worker release <id>
brigade worker reconcile
brigade worker resolve-failed <id>
```

The `--approved` flag records the Chef's approval. It is not a substitute for asking first. On Orca, keep the default `--worktree new`. Brigade asks Orca for `new-child` and records the path Orca returns. Do not create that worktree with `git worktree add` first. On Herdr, `--worktree new` creates the Brigade Git worktree. Explicitly selecting `current` or an existing worktree requires checking occupancy first. Use `--allow-shared-worktree` only when the Chef explicitly accepts concurrent writers, and state that override in the dispatch contract.

When a dispatch fails, find where `lib/worker_control.py` raises the error. Run that backend call read-only and read its raw output before you retry or propose a workaround. Do not retry an identical dispatch without a changed condition. Tell the Chef which step failed and what was missing. Label an unverified cause as a guess. Never propose a destructive workaround based on a guess.

Use `resolve-failed` only for an `unverifiable` pre-launch record after confirming that no backend worker identifier was persisted. The command refuses records that could identify a launched worker and releases occupancy by marking only the rejected launch as failed.

Use `release` after a worker settles. For Orca, it closes the retained agent terminal while preserving archived output. If Orca leaves the terminal open, release still succeeds, and you must report separately whether the task finished, the terminal stayed open, and the worktree remains. The worker is released, and follow-up work starts as a new worker. For Herdr, it closes the worker pane, or the Workers tab when that pane is the last one. Releasing a worker does not remove its child worktree. Worktree removal remains a separate destructive action that requires explicit Chef authority.

Keep Expo usable. Do not block it on normal worker progress. Report completed, failed, blocked, disappeared, and decision-needed states to the Chef when reconciliation or native backend mail exposes them. A worker's completion report means only that the worker says implementation work is finished. It is not independent proof of correctness.

Workers may receive same-work-unit follow-up while their task is still running. On Orca, once the worker has responded, that worker is done. Do not send it a follow-up. Start a new worker. On Herdr, a completed worker can receive another prompt in the same chat until `brigade worker release`, and that follow-up reclaims the worktree. Workers may not be steered into unrelated work. For a meaningful scope expansion or any product, behavior, policy, methodology, compatibility, or architecture decision, bring the decision back through Expo.

## T3 Code

In T3 Code, `brigade worker` has no backend. Use two patterns based on what the Chef needs:

- **Coding workers (visible sidebar row and worktree):** When the Chef asks for a worker to implement changes, treat that as a request for a new top-level thread. Dispatch with `t3_thread_launch`, `workspaceStrategy: worktree`, `delegatedFrom` set to Expo's thread, and `notifyOnCompletion: true`. Set `title` to `[worker] <very short phrase>` (for example, `[worker] Fix auth retry`) and leave `generateTitle` off so the `[worker]` prefix stays visible in the T3 top bar and sidebar.
- **Quick read-only checks (no worktree needed):** For cross-model verification, plot checks, or quick reviews where no sidebar row is needed, use `delegate_task`.

A direct Chef order to send a worker counts as permission; otherwise ask first. Check `orchestrator_capabilities` once per thread to verify enabled providers. Default coding worker is `antigravity` / `gemini-4-neon` (`thought_level: medium`), with `claudeAgent` (`claude-opus-5-5`) and `cursor` (Grok Build, e.g. `gpt-6.3-astra` or `grok-4.7`) as the other active subscriptions.

For `t3_thread_launch` workers, include Expo's `environmentId` and `threadId` in the brief as a fallback in case `notifyOnCompletion` does not fire, and tell the worker to report via `t3_thread_send` only on completion, failure, or a DECISION/CRITICAL stop (note that `t3_thread_send` is a deferred MCP tool in Antigravity).

Use one worker per worktree. T3 records worker threads, so Brigade does not record them in its own worker state. When a worker's report does not arrive, read its thread with `t3_thread_read`.

## Reconcile later sessions

At the start of a later Expo session, run `brigade worker reconcile` and inspect any active or blocked records. Compare persisted state with the selected backend. Mark a missing backend session as disappeared rather than assuming success or failure.

Orca provides a durable run inbox and native worker state. Herdr provides native agent state. This v0 has no background watcher, so native UI plus reconcile deliver meaningful events without routine progress polling.
