# BuildNewTask — Workflow Reference

## WORK.md Template

Create this at the project root. It is the single source of current task state.

```markdown
# WORK.md — 当前任务态（唯一来源）

## 任务目标
<一句话说清要达成什么>

## 已完成
- <done item 1>
- <done item 2>

## 当前状态 / 阻塞
<现在卡在哪，已知根因，错误信息>

## 下一步
- [ ] <next 1>
- [ ] <next 2>

## 关键文件 / 实体
- <file path> — <作用>
- <entity / commit / ID> — <说明>

## 约束 / 注意事项
- <不要做的事 / 已有的坑 / 规范>

## 接力记录
- <date> <who> <checkpoint note>
```

## Automation Prompt Template

Use this exact prompt (the new window reads WORK.md and continues — no re-asking of settled decisions). It also appends to RUNLOG.md when the project uses one, so every cross-window handoff is auditable:

```
读取项目根目录的 WORK.md，它包含当前任务的完整状态与下一步。
若项目根存在 RUNLOG.md：接力开始时先追加一条「接力开始」记录（时间、来源窗口标识、目标摘要、当前状态）；结束时追加「接力结束 + 结论 + 产物清单」。
严格基于 WORK.md 继续推进该任务，不要重新提问已经确定的事项。
每完成一个阶段就更新 WORK.md 的「已完成 / 当前状态 / 下一步」并追加接力记录。
若上下文占用将满（>75%），先把最新状态写回 WORK.md 与 RUNLOG.md，再用 automation_update 创建一次性自动化接力下一个窗口，prompt 复用本模板（链式接力不受下方「失败重试」的 1 次上限约束，每次链式接力视为新的接力）。
完成后给出简洁的结论与产物清单。

## 失败重试协议（仅 1 次，且与原任务失败区分）
若本窗口因可恢复以外的硬失败无法完成接力（例如 WORK.md 缺失/不可读、或任务步骤不可恢复地报错）：
1. 检查 WORK.md 是否含标记 `relay-retry=1`：若已存在，放弃——追加「接力结束：失败（重试已用尽）」到 RUNLOG.md，不再调度任何自动化。
2. 若不存在：在 WORK.md 接力记录区写入 `relay-retry=1`，然后调用 automation_update（mode=create, scheduleType=once, scheduledAt=现在+10s, prompt=本模板, cwds=本项目目录, status=ACTIVE）再试一次，随后停止本窗口。
注意：正常的任务成功完成 / 链式接力 / 任务 DONE 都不写 relay-retry，也不触发本重试。
```

### RUNLOG Convention

When the project uses RUNLOG.md (e.g. a context-engineering-v1 project), the relay appends two records per window:

```markdown
## <timestamp> 接力开始 — <source-window-id> → <target-summary>
- 当前状态摘要：<从 WORK.md 摘取的当前状态 / 阻塞>
- 本轮目标：<要继续做的下一步>

## <timestamp> 接力结束 — 结论
- 做了什么：<...>
- 产物：<...>
- 是否继续接力：<是/否，若否标记 WORK.md=DONE>
```

This lets any later agent see how many windows the task crossed and what each did, without relying on chat history.

## Scheduling Notes

- **CRITICAL — create the automation LAST.** Do all preparation first (freeze WORK.md, append RUNLOG records, set `cwds`, etc.), then compute `scheduledAt` and call `automation_update` as the final action. If you schedule first and then do prep, the window can fire before state is ready.
- `scheduledAt` must be a real future timestamp. **Default = now + 30 seconds** (the new window fires 30s after creation, giving a safety margin over prep time). Seconds precision is required — compute it at scheduling time from the shell, never calculate by hand:
  - Linux/macOS: `date -d '+30 sec' +%Y-%m-%dT%H:%M:%S`
  - PowerShell: `[DateTimeOffset]::Now.AddSeconds(30).ToString('yyyy-MM-ddTHH:mm:ss')`
- **Failure retry:** if the relay window fails, it self-schedules exactly one retry at `now + 10s` (same template). The `relay-retry=1` flag in WORK.md caps retries at one attempt. See "Retry Protocol" above (inside the prompt template).
- **Name convention:** the one-time automation `name` must use the `接力-` prefix, e.g. `接力-<task-slug>`.
- One-time automations run exactly once; they are not recurring. For periodic relays use `scheduleType="recurring"` with an `rrule` instead.
- Set `cwds` to the project directory so the new window opens in the right workspace.
- Optional `validFrom` / `validUntil` bound the relay window.

## Edge Cases

- **WORK.md missing when the new window starts:** the automation prompt should fall back to a brief status request, but always write WORK.md before scheduling to avoid this.
- **Task fully done:** the relay window should mark WORK.md as `DONE` and NOT schedule another automation.
- **Multiple projects:** keep one WORK.md per project root; scope `cwds` accordingly.
- **Chain relay:** if the relay window also fills, it self-replicates the one-time automation — the handoff sustains across as many windows as the task needs.
- **Failed relay:** covered by the "失败重试协议" — the window self-schedules one retry at +10s (capped by `relay-retry=1`). If the automation never fires at all (platform-side), no RUNLOG "接力开始" appears; in that case re-run BuildNewTask manually. The retry protocol handles task-level hard failures, not platform non-firing.
