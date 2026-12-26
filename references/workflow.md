# BuildNewTask v2.1 — Workflow Reference

## `HANDOFF-v<N>.md` Template

Place at the project root for **ALL** projects (`HANDOFF-v1.md`, `HANDOFF-v2.md`, ...). Allocate `<N>` with `scripts/handoff-manager.ps1 -Action next -ProjectDir "<project-dir>"`.

```markdown
# HANDOFF-v<N>.md — 任务交接文档（`active`）

- **状态**：`active`
- **版本**：`v<N>`
- **项目目录**：`<project-dir>`
- **来源窗口**：`<source-host / conversation-id>`
- **创建时间**：`<yyyy-MM-ddTHH:mm:ss+08:00>`
- **基线提交（Base Commit）**：`<short-sha 或 uncommitted>`
- **最新验收凭证 / 故障单**：`<V-xxx / INC-xxx / 无>`

## 任务目标
<一句话说清当前要达成的目标>

## 已拍板决策（新窗口禁止重复追问）
- <settled decision 1>

## 已完成
- <done item 1>

## 当前状态 / 阻塞
<当前进度、卡点、已知根因或报错摘要>

## 未提交改动摘要
- `<path>` — <简述改动内容>

## 下一步（按顺序可直接执行）
- [ ] <self-contained next step 1>
- [ ] <self-contained next step 2>

## 关键文件 / 实体
- `<path>` — <作用>

## 约束 / 安全红线
- <不要做的事 / 门禁规则 / 人类独占动作>

## 接力记录
- `<timestamp>` `<source-id>` 生成 `HANDOFF-v<N>.md`
```

## Versioning, `WORK.md` Coexistence & Post-Push Pruning

1. **Always increment during iteration**: While work is uncommitted or unpushed, each new handoff creates `HANDOFF-v<max+1>.md` without overwriting older versions.
2. **If `WORK.md` exists** (e.g., Legacy `-NoHttp` repos): Keep `WORK.md` as the concise project state summary and sync it alongside the new `HANDOFF-v<N>.md`. The new window still reads `HANDOFF-v<N>.md` first via its absolute path on line 1.
3. **Prune after commit & push**: Run `scripts/handoff-manager.ps1 -Action prune -ProjectDir "<project-dir>"` (preview with `-DryRun` first if desired). It removes all older `HANDOFF-v*.md` files, marks the single latest file as `` `baseline` ``, and updates `基线提交（Base Commit）` to the short commit SHA.

> Commit note: If you want the pushed baseline SHA recorded cleanly inside the retained `HANDOFF-v<N>.md`, pass `-BaselineCommit <sha>` or run `prune` right after pushing and include it in a tiny baseline commit when appropriate.

## Universal Auto-Relay Prompt Template

Use across all 4 hosts (line 1 MUST be the exact file path — NEVER `@HANDOFF.md`):

```text
交接文档：<project-dir>\HANDOFF-v<N>.md
交接版本：v<N>
项目目录：<project-dir>
来源窗口 ID：<source-id>
计划触发时间（scheduledAt）：<scheduledAt>

先完整读取上方绝对路径的交接文档（以及项目根存在的 AGENTS.md / WORK.md）；不要依赖 @ 文件引用。
若项目根存在 RUNLOG.md：接力开始时先在顶部（最新在上，# RUNLOG.md 标题正下方）追加一条「接力开始」记录（用 shell 取当前时间、来源窗口标识、交接版本、目标摘要、当前状态）；结束时在顶部追加「接力结束 — 结论」（做了什么、产物清单、是否继续接力）。
若项目启用 Vibe v4.0 + AutoDeBug（存在 Justfile 与 .autodebug/）：接盘后先运行 `just audit-check` 核对现场凭证是否新鲜；严禁修改 `contracts/.lock`、已锁定契约文件或 `.autodebug/`；交付前运行 `just verify` / `just audit` 确认通过。
严格基于交接文档直接自主推进任务，不要重新提问已拍板事项。
每完成一个阶段更新当前交接文档（若项目使用 WORK.md 同步更新）；如需再次换窗口接力，必须先用 `handoff-manager.ps1 -Action next` 生成递增版本的新 `HANDOFF-v<N+1>.md`，并在新对话首行写入新文档绝对路径。
提交并推送后，运行 `handoff-manager.ps1 -Action prune -ProjectDir "<project-dir>"` 清理历史中间版本，仅保留最新基线 `HANDOFF-v<N>.md`。
完成后标明 DONE，不再调度下一次接力，并给出简洁的结论与产物清单。

## 失败重试协议（仅 1 次，且与正常完成区分）
若本窗口因不可恢复的硬失败无法完成接力（例如交接文档缺失/不可读、或关键工具/命令硬阻塞）：
1. 检查交接文档是否含标记 `relay-retry=1`：若已存在，放弃——在 RUNLOG.md 顶部追加「接力结束：失败（重试已用尽）」，不再调度任何重试。
2. 若不存在：在交接文档接力记录区写入 `relay-retry=1`，记录失败原因；若当前宿主支持延时重试则调度 1 次 `now+10s` 同模板重试，否则停机交由人类处理。
注意：正常的任务成功完成 / 链式接力 / DONE 都不写 `relay-retry`。
```

## Manual Cross-Agent Copy-Paste Starter Prompt

When manually opening a new chat (same Agent or switching GUI apps), print this exact block for the user:

```text
交接文档：<project-dir>\HANDOFF-v<N>.md

请完整读取上方路径的交接文档（及项目根存在的 AGENTS.md），严格基于其中的状态、已拍板决策与下一步无缝续跑，不要重复追问已确定事项。若项目含 Justfile 与 .autodebug/，先运行 just audit-check 核对现场凭证。
```

## `RUNLOG.md` Convention (Append Newest on Top)

```markdown
## <timestamp> 接力开始（来源窗口 <source-id> / v<N>）
- 时间：<shell timestamp>
- 来源窗口：<source-id>
- 交接文档：`HANDOFF-v<N>.md`
- 目标摘要：<本轮要继续做的下一步>
- 当前状态：<从交接文档摘取的当前状态 / 阻塞>

## <timestamp> 接力结束 — 结论
- 时间：<shell timestamp>
- 做了什么：<...>
- 产物清单：<...>
- 是否继续接力：<是（新版本 HANDOFF-v<N+1>.md） / 否（DONE）>
```

## Vibe v4.0 & AutoDeBug Compatibility Rules

- Relay windows must never edit `contracts/.lock`, frozen contracts, or `.autodebug/`; raise `[CONTRACT_PROPOSAL]` for human review instead.
- On 3 consecutive `just verify` failures on the same item, stop, capture `autodebug incident capture --project . --from-receipt latest`, log facts to `RUNLOG.md`, and hand control to the human.

## Scheduling & Edge Cases

- Compute `scheduledAt` **after** all prep writes finish:
  - PowerShell: `[DateTimeOffset]::Now.AddSeconds(30).ToString('yyyy-MM-ddTHH:mm:ss')`
  - Linux/macOS: `date -d '+30 sec' +%Y-%m-%dT%H:%M:%S`
- **No `@HANDOFF.md`**: Always pass the explicit full path on line 1 because `@` in clients like Antigravity only targets rules and conversations.
- **No silent overwrites**: If the target `HANDOFF-v<N>.md` is missing or unreadable when the new window opens, stop and log the failure rather than guessing prior context.
