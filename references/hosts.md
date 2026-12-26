# BuildNewTask v2.1 — 4-Host Relay Adapters

Verified host-specific invocation contracts (Windows `pwsh` 7+ primary). All 4 hosts share the same rule: **generate `HANDOFF-v<N>.md` first, put its exact absolute file path on line 1 of the new chat (never `@HANDOFF.md`), and prune older versions after commit & push**.

---

## 0. Version Helper (`scripts/handoff-manager.ps1`)

```powershell
# Allocate next version before writing a handoff doc
pwsh -NoLogo -NoProfile -File "<skill-dir>/scripts/handoff-manager.ps1" -Action next -ProjectDir "<project-dir>"

# Inspect latest existing version
pwsh -NoLogo -NoProfile -File "<skill-dir>/scripts/handoff-manager.ps1" -Action latest -ProjectDir "<project-dir>"

# After commit & push: keep only the latest baseline HANDOFF-v<N>.md
pwsh -NoLogo -NoProfile -File "<skill-dir>/scripts/handoff-manager.ps1" -Action prune -ProjectDir "<project-dir>" -DryRun
pwsh -NoLogo -NoProfile -File "<skill-dir>/scripts/handoff-manager.ps1" -Action prune -ProjectDir "<project-dir>"
```

---

## 1. WorkBuddy (Native One-Time Automation)

- **Skill dir**: `~/.workbuddy/skills/build-new-task`
- **Launch** (after writing `HANDOFF-v<N>.md` and finishing checks):
  - Tool: `automation_update`
  - `mode`: `"create"`
  - `name`: `"接力-<task-slug>"`
  - `scheduleType`: `"once"`
  - `scheduledAt`: shell timestamp `now + 30s` (`yyyy-MM-ddTHH:mm:ss`)
  - `cwds`: project root path
  - `status`: `"ACTIVE"`
  - `prompt`: universal template from `references/workflow.md` (line 1 = `交接文档：<project-dir>\HANDOFF-v<N>.md`)

---

## 2. Antigravity (Native `schedule` + `ConversationService`)

- **Skill dir**: `~/.gemini/config/skills/build-new-task`
- **Env vars**: `ANTIGRAVITY_LS_ADDRESS`, `ANTIGRAVITY_CSRF_TOKEN`, `ANTIGRAVITY_PROJECT_ID`, `ANTIGRAVITY_CONVERSATION_ID`
- **Launch** (never use shell `sleep`):
  1. Call `schedule(DurationSeconds=30, Prompt="Fire relay 接力-<slug> ...")` and end turn.
  2. On wakeup, POST UTF-8 encoded JSON bytes (`[Text.Encoding]::UTF8.GetBytes(...)`) to:
     `http://$env:ANTIGRAVITY_LS_ADDRESS/product.v1.ConversationService/CreateConversation`
     Headers:
     - `Content-Type: application/json; charset=utf-8`
     - `Connect-Protocol-Version: 1`
     - `x-antigravity-csrf-token: $env:ANTIGRAVITY_CSRF_TOKEN`
     Body:
     `{"projectId":"...","title":"接力-<slug>","model":"flash","tags":["relay","build-new-task"],"prompt":[{"text":"交接文档：<project-dir>\\HANDOFF-v<N>.md\n..."}]}`
  3. Optional audit: poll `ConversationService/GetConversation` via `schedule(DurationSeconds=25)` until `RUN_STATE_IDLE`.
- **Direct helper**: `scripts/relay-launch.ps1 -TargetHost antigravity -ProjectDir <dir> -Slug <slug> -DelaySec 0` (auto-discovers latest `HANDOFF-v*.md`, or pass `-HandoffFile`).

---

## 3. OpenAI Codex CLI (`codex`)

- **Skill dir**: `~/.codex/skills/build-new-task`
- **Launch** (detached delayed worker, returns immediately):
  ```powershell
  pwsh -NoLogo -NoProfile -File "<skill-dir>/scripts/relay-launch.ps1" `
    -TargetHost codex -ProjectDir "<project-dir>" -Slug "<slug>" -DelaySec 30
  ```
- Optional flags: `-HandoffFile "<path>"`, `-Model <model>`, `-DryRun`.
- Auto-discovers the highest `HANDOFF-v*.md` in `<project-dir>` and passes it on line 1 via stdin UTF-8 prompt.
- Uses `--skip-git-repo-check` automatically when `<project-dir>/.git` is absent.
- Logs & prompt file stored under `%TEMP%\build-new-task-logs\`.

---

## 4. Pi Agent (`pi`)

- **Skill dir**: `~/.pi/agent/skills/build-new-task`
- **Launch** (detached delayed worker, returns immediately):
  ```powershell
  pwsh -NoLogo -NoProfile -File "<skill-dir>/scripts/relay-launch.ps1" `
    -TargetHost pi -ProjectDir "<project-dir>" -Slug "<slug>" -DelaySec 30
  ```
- Optional flags: `-HandoffFile "<path>"`, `-Model <provider/id>`, `-DryRun`.
- Auto-discovers the highest `HANDOFF-v*.md` in `<project-dir>` and passes the explicit path on line 1 via `-- <prompt>`.
- stdout & stderr captured to `%TEMP%\build-new-task-logs\relay-pi-<slug>-<ts>-pi.log`.

---

## Cross-Host Handoff (Automated & Manual GUI)

- **Automated CLI relay**: Write `HANDOFF-v<N>.md` (and sync `WORK.md` if present), run `just verify` / `just audit-check` if applicable, then run `scripts/relay-launch.ps1 -TargetHost <codex|pi|antigravity> ...` (`-DryRun` first when testing a new project path).
- **Manual cross-GUI switch**: Always output the full absolute path `<project-dir>\HANDOFF-v<N>.md` plus the copy-paste starter block from `references/workflow.md` so the user can paste it straight into any fresh chat window.
