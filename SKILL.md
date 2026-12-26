---
name: build-new-task
agent_created: true
description: Open a brand-new task window and hand off the current or previous task with zero state loss across WorkBuddy, Antigravity, OpenAI Codex CLI, and Pi Agent. Freezes state into WORK.md, appends RUNLOG.md audit entries, and schedules a one-time relay 30 seconds later (last action). On hard failure, self-schedules one retry 10 seconds later capped by relay-retry=1. Trigger when context nears capacity (red zone, 65 percent plus), a session ends mid-task, or a long task moves to a clean window.
---

# BuildNewTask v2.0 (4-Host Task Relay)

Hand off long-running tasks across clean conversation windows with zero state loss and auditable `RUNLOG.md` records. Supported hosts: **WorkBuddy**, **Antigravity**, **OpenAI Codex CLI (`codex`)**, and **Pi Agent (`pi`)**.

## When To Use

- Context budget enters the red zone (65 percent plus): stop expansive reads, freeze state, launch a fresh window.
- A multi-session task or Vibe v4.0 slice finishes and the next slice should start cleanly.
- A session was interrupted and must resume strictly from `WORK.md`.

## Host Routing Table

| Host | Skill Install Path | One-Time Relay Mechanism (`now + 30s`, last action) |
| :--- | :--- | :--- |
| **WorkBuddy** | `~/.workbuddy/skills/build-new-task` | `automation_update(mode="create", scheduleType="once", scheduledAt=..., name="接力-<slug>", cwds=..., status="ACTIVE")` |
| **Antigravity** | `~/.gemini/config/skills/build-new-task` | `schedule(DurationSeconds=30)` then `POST ConversationService/CreateConversation` (UTF-8 JSON, `title="接力-<slug>"`) |
| **OpenAI Codex CLI** | `~/.codex/skills/build-new-task` | `scripts/relay-launch.ps1 -TargetHost codex -ProjectDir <dir> -Slug <slug> -DelaySec 30` (`codex exec` via detached worker) |
| **Pi Agent** | `~/.pi/agent/skills/build-new-task` | `scripts/relay-launch.ps1 -TargetHost pi -ProjectDir <dir> -Slug <slug> -DelaySec 30` (`pi -p` via detached worker) |

Exact flags, headers, env vars, and cross-host handoff notes: [references/hosts.md](references/hosts.md).

## Workflow

### Step 1 — Freeze State into `WORK.md`

Update `WORK.md` at the project root (the sole source of current state; template in [references/workflow.md](references/workflow.md)). Include goal, completed items, current state/blockers, self-contained next steps, key files/entities, constraints, and a dated checkpoint under `接力记录`. Preserve useful history — do not create parallel state files (`SPEC.md` / `PROGRESS.md`).

### Step 2 — Run Quality Gate (if Vibe v4.0 Repo)

If the repository uses Vibe v4.0 (`Justfile` / `vibe.just` + `contracts/.lock`), run `just verify` before leaving. Never tamper with `contracts/.lock` or locked contract files.

### Step 3 — Schedule & Launch the New Window — DO THIS LAST

> **CRITICAL — create the relay only AFTER all writes and checks are complete.** Compute `scheduledAt` from the shell (never hand-calculate) and trigger the relay as the **final action** of the window.

- Naming convention: `接力-<task-slug>`.
- Default delay: **30 seconds** (`now + 30s`, seconds precision via shell).
- Failure retry: **exactly 1 attempt** at `now + 10s` on unrecoverable hard failure, capped by `relay-retry=1` in `WORK.md`. Never write `relay-retry=1` on normal completion or normal chain relay.
- Prompt template & `RUNLOG.md` dual-entry format: [references/workflow.md](references/workflow.md).
- Default to relaying on the same host; pass a different `-TargetHost` only when intentionally handing off across hosts.

## Resources

- [references/workflow.md](references/workflow.md) — `WORK.md` template, universal prompt template, `RUNLOG.md` convention, retry protocol, and Vibe v4.0 compatibility rules.
- [references/hosts.md](references/hosts.md) — Exact verified adapters for WorkBuddy, Antigravity, Codex CLI, and Pi Agent.
- [scripts/relay-launch.ps1](scripts/relay-launch.ps1) — Detached delayed launcher (`-TargetHost codex|pi|antigravity`, `-DryRun`).
