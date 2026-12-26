# BuildNewTask v2.0 — Workflow Reference

## `WORK.md` Template

Place at the project root as the sole source of current task state:

```markdown
# WORK.md — 当前任务态（唯一来源）

## 任务目标
<一句话说清要达成什么>

## 已完成
- <done item 1>

## 当前状态 / 阻塞
<现在卡在哪，已知根因，错误信息>

## 下一步
- [ ] <self-contained next step 1>
- [ ] <self-contained next step 2>

## 关键文件 / 实体
- <file path> — <作用>
- <entity / commit / ID> — <说明>

## 约束 / 注意事项
- <不要做的事 / 已有的坑 / 规范>

## 接力记录
- <date> <who/source-id> <checkpoint note>
```

## Universal Automation Prompt Template

Use across all 4 hosts (replace `<project-dir>`, `<source-id>`, `<scheduledAt>`, `<host-or-adapter>`):

```text
项目目录：<project-dir>
来源窗口 ID：<source-id>
计划触发时间（scheduledAt）：<scheduledAt>

读取项目目录 <project-dir> 下的 AGENTS.md 与 WORK.md，WORK.md 包含当前任务的完整状态与下一步。
若项目根存在 RUNLOG.md：接力开始时先在顶部（最新在上，# RUNLOG.md 标题正下方）追加一条「接力开始」记录（用 shell 取当前时间、来源窗口标识、目标摘要、当前状态）；结束时在顶部追加「接力结束 — 结论」（做了什么、产物清单、是否继续接力）。
严格基于 WORK.md 直接自主推进任务，不要重新提问已确定事项。
若项目启用 Vibe v4.0 门禁（Justfile/vibe.just + contracts/.lock）：严禁修改 contracts/.lock 或已锁定契约文件，结束前运行 just verify 确认通过。
每完成一个阶段就更新 WORK.md 的「已完成 / 当前状态 / 下一步 / 接力记录」。
若上下文占用将满（65% 以上），先把最新状态写回 WORK.md 与 RUNLOG.md，再按 references/hosts.md 最后一步触发下一次接力（链式接力不受下方「失败重试」的 1 次上限约束）。
完成后标明 DONE，不再调度下一次接力，并给出简洁的结论与产物清单。

## 失败重试协议（仅 1 次，且与正常完成区分）
若本窗口因不可恢复的硬失败无法完成接力（例如 WORK.md 缺失/不可读、或关键工具/命令硬阻塞）：
1. 检查 WORK.md 是否含标记 `relay-retry=1`：若已存在，放弃——在 RUNLOG.md 顶部追加「接力结束：失败（重试已用尽）」，不再调度任何重试。
2. 若不存在：在 WORK.md 接力记录区写入 `relay-retry=1`，记录失败原因；若当前宿主支持延时重试则调度 1 次 `now+10s` 同模板重试，否则停机交由人类处理。
注意：正常的任务成功完成 / 链式接力 / 任务 DONE 都不写 `relay-retry`。
```

## `RUNLOG.md` Convention (Append Newest on Top)

```markdown
## <timestamp> 接力开始（来源窗口 <source-id>）
- 时间：<shell timestamp>
- 来源窗口：<source-id>
- 目标摘要：<本轮要继续做的下一步>
- 当前状态：<从 WORK.md 摘取的当前状态 / 阻塞>

## <timestamp> 接力结束 — 结论
- 时间：<shell timestamp>
- 做了什么：<...>
- 产物清单：<...>
- 是否继续接力：<是 / 否（若否标记 WORK.md=DONE）>
```

## Vibe v4.0 Compatibility Rules

- `WORK.md` stays the single state source (do not spawn parallel `SPEC.md` / `PROGRESS.md` in `WORK.md`-first repos).
- Relay windows must never edit `contracts/.lock` or frozen contracts; raise `[CONTRACT_PROPOSAL]` for human review instead.
- On 3 consecutive `just verify` failures on the same item, stop, append facts to `RUNLOG.md`, and hand control to the human.

## Scheduling & Edge Cases

- Compute `scheduledAt` **after** all prep writes finish:
  - PowerShell: `[DateTimeOffset]::Now.AddSeconds(30).ToString('yyyy-MM-ddTHH:mm:ss')`
  - Linux/macOS: `date -d '+30 sec' +%Y-%m-%dT%H:%M:%S`
- **Windows PATH pitfall**: If a CLI (`hurl`, `just`, `gitleaks`, `codex`, `pi`) was just installed via `winget`, restart the host/IDE so newly spawned relay windows inherit the updated `PATH`.
- **No silent overwrites**: If `WORK.md` is missing or unreadable when the new window opens, stop and log the failure rather than guessing prior context.
