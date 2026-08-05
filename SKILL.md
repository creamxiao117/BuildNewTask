---
name: build-new-task
agent_created: true
description: Use this skill to open a brand-new task window and hand off the current (or a previous) task without losing state. It freezes task state into a single source-of-truth file (WORK.md), then schedules a ONE-TIME automation (automation_update, scheduleType=once) that fires 15 seconds later in a fresh window and continues from that file. If the relay fails, it self-schedules exactly one retry 10 seconds later. Trigger when context nears capacity (red zone, 75 percent plus), a session ends mid-task, or a long task must move to a clean window.
---

# BuildNewTask

## Overview

Build a new task window and relay work across conversation boundaries with zero state loss. The skill freezes the current task state into `WORK.md` (the only source of current state), then creates a **one-time automation** that opens a fresh window 15s later and continues from that file. On hard failure, the relay window self-schedules exactly one retry 10s later. Optionally appends start/end records to `RUNLOG.md` so every cross-window handoff is auditable.

Use it whenever: context is full (red zone), a session ends mid-task, or a multi-session task must continue in a clean window.

## When To Use

- Context budget enters the red zone (>75%): stop expansive reads, freeze state, build the new task window.
- A long-running or multi-session task needs to continue in a fresh window.
- A task was interrupted and must resume from a known checkpoint.
- You want to "open a new task" that picks up exactly where an old one left off.

## Workflow

### Step 1 — Freeze state into WORK.md

Write (or update) `WORK.md` at the project root. This is the only source of current state. Follow the template in `references/workflow.md` (section "WORK.md Template"). Include: goal, what's done, current state/blockers, next steps, key files/entities, constraints. Keep it self-contained so a fresh window can act without the original conversation.

If `WORK.md` already exists, update the relevant sections in place — do not overwrite useful history; append a dated checkpoint to the "接力记录" section if needed.

### Step 2 — Build the new task window (one-time automation)

Call `automation_update` with `mode="create"`:

- `name`: short label, e.g. `build-<task-slug>`.
- `scheduleType`: `"once"`.
- `scheduledAt`: ISO-8601 timestamp **15 seconds** in the future — seconds precision is required. Obtain it from the shell (never hardcode):
  - Linux/macOS: `date -d '+15 sec' +%Y-%m-%dT%H:%M:%S`
  - PowerShell: `[DateTimeOffset]::Now.AddSeconds(15).ToString('yyyy-MM-ddTHH:mm:ss')`
- **Failure retry (exactly once):** if the relay window fails, it self-schedules one retry automation at `now + 10s` using the same prompt. A `relay-retry=1` flag in WORK.md caps retries at one attempt. See `references/workflow.md` → "Retry Protocol".
- `prompt`: the continuation prompt from `references/workflow.md` (section "Automation Prompt Template"). It must instruct the new window to read WORK.md and continue.
- `cwds`: comma-separated working directory of the project (so the new window lands in the right place).
- `status`: `"ACTIVE"`.

### Step 3 — Let the new task window run

The one-time automation fires 15s after creation, in its own fresh context, reads `WORK.md`, and continues the task. It updates `WORK.md` as it progresses. If the project uses `RUNLOG.md`, it also appends start/end records (see `references/workflow.md`) so every cross-window relay is auditable. If the relay window fails, it self-schedules exactly one retry 10s later (capped by the `relay-retry=1` flag). If context fills again, it repeats Step 1–2 to chain another new task window (self-sustaining handoff).

## Resources

- `references/workflow.md` — WORK.md template, automation prompt template, retry protocol, scheduling notes, and edge cases.
