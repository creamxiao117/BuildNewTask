# BuildNewTask v2.0 — 4-Host Relay Adapters

Verified host-specific invocation contracts (Windows `pwsh` 7+ primary).

---

## 1. WorkBuddy (Native One-Time Automation)

- **Skill dir**: `~/.workbuddy/skills/build-new-task`
- **Launch** (after all prep writes succeed):
  - Tool: `automation_update`
  - `mode`: `"create"`
  - `name`: `"接力-<task-slug>"`
  - `scheduleType`: `"once"`
  - `scheduledAt`: shell timestamp `now + 30s` (`yyyy-MM-ddTHH:mm:ss`)
  - `cwds`: project root path
  - `status`: `"ACTIVE"`
  - `prompt`: universal template from `references/workflow.md`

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
     `{"projectId":"...","title":"接力-<slug>","model":"flash","tags":["relay","build-new-task"],"prompt":[{"text":"..."}]}`
  3. Optional audit: poll `ConversationService/GetConversation` via `schedule(DurationSeconds=25)` until `RUN_STATE_IDLE`.
- **Direct helper**: `scripts/relay-launch.ps1 -TargetHost antigravity -ProjectDir <dir> -Slug <slug> -DelaySec 0` (immediate RPC when env vars are present) or `-DryRun`.

---

## 3. OpenAI Codex CLI (`codex`)

- **Skill dir**: `~/.codex/skills/build-new-task`
- **Verified CLI** (`codex-cli 0.180.0`): non-interactive `codex exec`
- **Launch** (detached delayed worker, returns immediately):
  ```powershell
  pwsh -NoLogo -NoProfile -File "<skill-dir>/scripts/relay-launch.ps1" `
    -TargetHost codex -ProjectDir "<project-dir>" -Slug "<slug>" -DelaySec 30
  ```
- **Underlying invocation** (after `DelaySec` sleep):
  ```powershell
  Get-Content -Raw -Encoding utf8 "<prompt-file>" | `
    codex exec -C "<project-dir>" -s workspace-write --approve-for-me -o "<last-msg-file>" -
  ```
  - Pass `-Model <model>` to forward `--model <model>`.
  - Uses `--skip-git-repo-check` automatically when `<project-dir>/.git` is absent.
  - Logs & prompt file stored under `%TEMP%\build-new-task-logs\`.

---

## 4. Pi Agent (`pi`)

- **Skill dir**: `~/.pi/agent/skills/build-new-task`
- **Verified CLI** (`pi 1.11.0`): non-interactive `pi -p`
- **Launch** (detached delayed worker, returns immediately):
  ```powershell
  pwsh -NoLogo -NoProfile -File "<skill-dir>/scripts/relay-launch.ps1" `
    -TargetHost pi -ProjectDir "<project-dir>" -Slug "<slug>" -DelaySec 30
  ```
- **Underlying invocation** (after `DelaySec` sleep, via `.NET` `ProcessStartInfo.ArgumentList` with `WorkingDirectory = <project-dir>`):
  ```text
  pi -p --name "接力-<slug>" --session-id "relay-<slug>-<ts>" --approve --mode text [--model <model>] -- <prompt>
  ```
  - stdout & stderr captured to `%TEMP%\build-new-task-logs\relay-pi-<slug>-<ts>.log`.
  - Pass `-Model <provider/id>` when overriding the default model.

---

## Cross-Host Handoff

To hand off across hosts (e.g., from Antigravity to Codex or Pi), freeze `WORK.md` and `RUNLOG.md` first, run `just verify` if applicable, then call `scripts/relay-launch.ps1 -TargetHost <codex|pi|antigravity> ...` as the final action. Always run with `-DryRun` first when testing a new project path.
