---
name: build-new-task
agent_created: true
description: Hand off tasks seamlessly across clean conversation windows (same host or across WorkBuddy, Antigravity, OpenAI Codex CLI, and Pi Agent) by generating a versioned root handoff doc HANDOFF-v<N>.md, placing its exact absolute file path on line 1 of the new chat (never @HANDOFF.md), and pruning older versions after commit & push to keep only the latest baseline.
---

# BuildNewTask v2.1 (Versioned `HANDOFF-v<N>.md` 4-Host Relay)

Hand off long-running tasks across clean conversation windows with zero state loss, versioned handoff docs, and auditable `RUNLOG.md` records. Supported hosts: **WorkBuddy**, **Antigravity**, **OpenAI Codex CLI (`codex`)**, and **Pi Agent (`pi`)**.

## Core Rules

1. **Always generate a versioned `HANDOFF-v<N>.md`** at the project root for **ALL** projects (Greenfield `SPEC.md`, Legacy `-NoHttp` `WORK.md`, or plain repos). Each intermediate handoff increments `v<N>` (`max + 1`); if the project uses `WORK.md`, keep `WORK.md` synced alongside it.
2. **Put the exact file path on line 1 — NEVER `@HANDOFF.md`**: In Antigravity and similar clients, `@` only resolves rules and conversations, not arbitrary repo files. Start every new conversation prompt with `交接文档：<project-dir>\HANDOFF-v<N>.md`.
3. **Prune to the single latest baseline after commit & push**: Once changes are committed and pushed, delete older intermediate `HANDOFF-v*.md` files so only the latest `baseline` version remains.

## Host Routing Table

| Host | Skill Install Path | One-Time Relay Mechanism (`now + 30s`, last action) |
| :--- | :--- | :--- |
| **WorkBuddy** | `~/.workbuddy/skills/build-new-task` | `automation_update(mode="create", scheduleType="once", scheduledAt=..., name="接力-<slug>", cwds=..., status="ACTIVE")` |
| **Antigravity** | `~/.gemini/config/skills/build-new-task` | `schedule(DurationSeconds=30)` then `POST ConversationService/CreateConversation` (UTF-8 JSON, `title="接力-<slug>"`) |
| **OpenAI Codex CLI** | `~/.codex/skills/build-new-task` | `scripts/relay-launch.ps1 -TargetHost codex -ProjectDir <dir> -Slug <slug> -DelaySec 30` |
| **Pi Agent** | `~/.pi/agent/skills/build-new-task` | `scripts/relay-launch.ps1 -TargetHost pi -ProjectDir <dir> -Slug <slug> -DelaySec 30` |

Exact flags, headers, env vars, and manual cross-GUI switching: [references/hosts.md](references/hosts.md).

## Workflow

### Step 1 — Generate Versioned `HANDOFF-v<N>.md`

Run `scripts/handoff-manager.ps1 -Action next -ProjectDir "<project-dir>"` to compute `NEXT_VERSION` and `NEXT_FILE`. Write the self-contained handoff doc using the template in [references/workflow.md](references/workflow.md) (include settled decisions, uncommitted diff summary, latest `V-xxx` / `INC-xxx` IDs, key files, and concrete next steps). If the repo uses `WORK.md`, sync it too.

### Step 2 — Run Quality Gate (if Vibe v4.0 / AutoDeBug Repo)

If the repository uses Vibe v4.0 (`Justfile` / `vibe.just` + `contracts/.lock`), run `just verify` (and record latest `just audit-check` receipt if AutoDeBug is configured) before leaving. Never modify `contracts/.lock`, locked contracts, or `.autodebug/`.

### Step 3 — Start New Window with Exact File Path on Line 1 (LAST ACTION)

- **Auto-relay (same host or CLI cross-host)**: Trigger the relay only **after** all writes and checks finish, using `now + 30s` computed from the shell. `relay-launch.ps1` auto-discovers the highest `HANDOFF-v*.md` (or accepts `-HandoffFile`) and puts its exact path on line 1.
- **Manual / cross-GUI switch** (e.g., Antigravity ↔ WorkBuddy / Codex / Pi interactive window): Print the exact path `<project-dir>\HANDOFF-v<N>.md` and the ready-to-copy starter prompt from [references/workflow.md](references/workflow.md).
- Retry rule: **at most 1 retry** at `now + 10s` on unrecoverable hard failure, capped by `relay-retry=1` in the active `HANDOFF-v<N>.md`. Never write `relay-retry=1` on normal completion or chain relay.

### Step 4 — Prune After Commit & Push (Baseline Retention)

After committing and pushing the milestone/task, run:

```powershell
pwsh -NoLogo -NoProfile -File "<skill-dir>/scripts/handoff-manager.ps1" -Action prune -ProjectDir "<project-dir>"
```

This deletes all older intermediate `HANDOFF-v*.md` files and stamps the latest version as `baseline` with the pushed commit SHA.

## Resources

- [references/workflow.md](references/workflow.md) — `HANDOFF-v<N>.md` template, auto-relay & manual starter prompts, versioning/pruning rules, `WORK.md` coexistence, `RUNLOG.md`, and retry protocol.
- [references/hosts.md](references/hosts.md) — Verified adapters for WorkBuddy, Antigravity, Codex CLI, and Pi Agent.
- [scripts/handoff-manager.ps1](scripts/handoff-manager.ps1) — Version allocator & post-push pruner (`-Action next|latest|prune`, `-DryRun`).
- [scripts/relay-launch.ps1](scripts/relay-launch.ps1) — Detached delayed launcher (`-TargetHost codex|pi|antigravity`, `-HandoffFile`, `-DryRun`).
