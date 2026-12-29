# BuildNewTask v2.2 · 交接流程

## `HANDOFF-v<N>.md` 模板

在项目根目录生成文件，使用 `scripts/handoff-manager.ps1 -Action next` 分配版本。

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

## 版本管理与基线

1. 每次交接创建 `HANDOFF-v<max+1>.md`，不覆盖历史版本。
2. 已有 `WORK.md` 的项目同步简要状态。新窗口仍然先读交接文档。
3. 项目提交并推送后用 `handoff-manager.ps1 -Action prune` 清理旧版本。
   先加 `-DryRun` 预览。脚本保留最新文档并标为 `baseline`。

可用 `-BaselineCommit <sha>` 指定已推送的基线提交号，默认取当前 HEAD。

## 通用自动接力模板

Orca 原生聊天使用 [原生接力流程](hosts.md)，仅发送简短指令和版本化文件路径。投递状态未知时不得使用下方通用重试协议。其余宿主使用以下模板。

```text
交接文档：<project-dir>\HANDOFF-v<N>.md
交接版本：v<N>
项目目录：<project-dir>
来源窗口 ID：<source-id>
计划触发时间（scheduledAt）：<scheduledAt>

先完整读取上方绝对路径的交接文档（以及项目根存在的 AGENTS.md / WORK.md）；不要依赖 @ 文件引用。
若项目根存在 RUNLOG.md，在标题下方按最新在上记录接力开始和结束。
开始时记录系统时间、来源窗口、版本、目标和当前状态。
结束时记录结论、产物及是否继续接力。
若存在 Justfile 与 .autodebug/，先用 `just audit-check` 核对凭证。
禁止修改 `contracts/.lock`、锁定契约或 `.autodebug/`。
交付前运行 `just verify` 与 `just audit`。
严格基于交接文档直接自主推进任务，不要重新提问已拍板事项。
每完成一阶段，更新交接文档并同步已有 WORK.md。
再次接力时先用 `handoff-manager.ps1 -Action next` 分配新版本，
生成 `HANDOFF-v<N+1>.md`，在新对话首行写入绝对路径。
提交并推送后运行 `handoff-manager.ps1 -Action prune`，只保留最新基线。
完成后标明 DONE，不再调度下一次接力，并给出简洁的结论与产物清单。

## 失败重试协议（仅 1 次，且与正常完成区分）
若本窗口因不可恢复的硬失败无法完成接力（例如交接文档缺失/不可读、或关键工具/命令硬阻塞）：
1. 若文档中已有 `relay-retry=1`，停止重试。在已有 RUNLOG.md 记录重试已用尽。
2. 否则写入 `relay-retry=1` 并记录原因。支持延时重试时 10 秒后重试一次，
   否则停止，交由用户处理。
注意：正常的任务成功完成 / 链式接力 / DONE 都不写 `relay-retry`。
```

## 手动切换时的开场词

手动打开新对话时，将以下内容替换为实际路径后交给用户。

```text
交接文档：<project-dir>\HANDOFF-v<N>.md

请完整读取上方文档及项目根已有的 AGENTS.md，按已拍板决策和授权的下一步继续。
不要重复追问已确定事项。若有 Justfile 与 .autodebug/，先用 just audit-check 核对凭证。
```

## `RUNLOG.md` 记录方式（最新在上）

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

## Vibe v4.0 与 AutoDeBug

- 禁止修改 `contracts/.lock`、锁定契约或 `.autodebug/`。
  确需修改时提出 `[CONTRACT_PROPOSAL]` 供用户审核。
- 同一项连续三次 `just verify` 失败时停止。
  运行 `autodebug incident capture --project . --from-receipt latest`，
  把事实记入 `RUNLOG.md`，交回用户处理。

## 调度与异常处理

- 完成准备工作后计算 `scheduledAt`。
  - PowerShell 用 `[DateTimeOffset]::Now.AddSeconds(30)`，
    格式为 `yyyy-MM-ddTHH:mm:ss`。
  - GNU date 用 `date -d '+30 sec' +%Y-%m-%dT%H:%M:%S`。
  - macOS 用 `date -v+30S +%Y-%m-%dT%H:%M:%S`。
- 首行写绝对路径。Antigravity 等客户端无法通过 `@HANDOFF.md` 引用任意文件。
- 文件缺失或不可读时停止，按授权记录失败。不得猜测上次任务状态。
