---
name: build-new-task
agent_created: true
description: >-
  版本化交接、换窗口、上下文接力。Orca 内优先在同工作区新建原生 Codex 聊天。
  兼容 WorkBuddy、Antigravity、独立 Codex CLI 和 Pi。
  首行传递 HANDOFF-v<N>.md 绝对路径。
---

# BuildNewTask v2.2 · 版本化接力

## 1. 生成交接文档

所有项目都在根目录创建 `HANDOFF-v<N>.md`，按最大版本号加一，不覆盖旧版本。
在技能目录运行以下命令，读取 `NEXT_VERSION` 和 `NEXT_FILE`。

```powershell
./scripts/handoff-manager.ps1 -Action next -ProjectDir "<项目根目录>"
```

按[交接模板](references/workflow.md)记录目标、已定决策、未提交改动、
验收凭证、故障单、关键文件和获授权的下一步。已有 `WORK.md` 时同步更新。

## 2. 核对质量门禁

Vibe v4.0 项目有 `Justfile` 或 `vibe.just` 以及 `contracts/.lock`。
交接前运行 `just verify`，配置 AutoDeBug 时记录最新 `just audit-check` 凭证。
禁止修改锁文件、锁定契约和 `.autodebug/`。只读接收遵守用户授权范围。

## 3. 启动一次接力

所有写入和检查完成后再启动。新消息首行必须使用实际绝对路径，
例如 `交接文档：D:\项目\HANDOFF-v2.md`。禁止用 `@HANDOFF.md` 代替。

在 Orca 内接力给 Codex 时，先读取本机 `orca-cli` 指引。
在原工作区新建聊天，沿用默认模型，不切换焦点、不新建工作树、不派 Worker。
先预演，确认后去掉 `-DryRun`。仅核对交接时加 `-ReadOnlyReceipt`。

```powershell
./scripts/relay-launch.ps1 -TargetHost orca -ProjectDir "<项目根目录>" `
    -Slug handoff -DelaySec 30 -DryRun
```

- 自动选择最高版本，可用 `-HandoffFile` 指定文件。
- 回报工作区、聊天句柄和回执路径。`structured + journaled` 仅确认投递。
  用户要求实测时用 `agent read` 核对首条消息和实际回复。
  回包异常按[宿主说明](references/hosts.md)核查，禁止重新启动或回退 CLI。
- 用户明确指定独立 CLI 时使用 `-TargetHost codex -Standalone`。
  WorkBuddy、Antigravity、Pi 和独立 CLI 的参数见[宿主说明](references/hosts.md)。
  这些宿主出现不可恢复的硬失败时，按模板最多重试一次。
- 手动切换时，输出绝对路径和[可复制的开场词](references/workflow.md)。

## 4. 推送后保留基线

仅在交接所属项目的里程碑已经提交并推送后执行。
先用 `-DryRun` 核对清单，再去掉该参数清理旧版本。
保留最新文档，标记为 `baseline`，记录已推送的提交号。

```powershell
./scripts/handoff-manager.ps1 -Action prune -ProjectDir "<项目根目录>" -DryRun
```
