# BuildNewTask v2.2 · 接力适配器

先生成 `HANDOFF-v<N>.md`。新对话首行写交接文档绝对路径。
提交并推送后才可清理旧版本。以下命令从技能目录运行。

## Orca 原生 Codex 聊天

安装目录为 `~/.codex/skills/build-new-task`。
Windows 使用 PowerShell 7.3+。先用当前 Orca CLI 读取 `skills get orca-cli`。
下面的预演不会创建会话，正式投递去掉 `-DryRun`。

```powershell
./scripts/relay-launch.ps1 -TargetHost orca -ProjectDir "<项目根目录>" `
    -Slug handoff -DelaySec 30 -DryRun
```

- Orca 结构化会话内的 `-TargetHost codex` 默认也走原生聊天。
  原生接力不覆盖模型。用 `-HandoffFile` 指定项目根目录下的版本。
- 只读接收加 `-ReadOnlyReceipt`。该开关限制提示词，实际权限由 Orca 管理。
  自定义 `-PromptFile` 首行必须完全匹配，不能与只读模式混用。
- 前台等待指定秒数，复核文档和本地工作区后调用一次
  `agent launch --agent codex --surface chat`，不切换焦点。
  回执位于 `%TEMP%\build-new-task-logs\orca-v*-*.json`。
  回执保留期间同一路径拒绝重复启动。新交接使用下一版本。
- 只有指定工作区的 `structured` 聊天、有有效句柄且提示词为 `journaled`
  才确认投递。实测用 `agent read orca_session_id:<id> --json` 核对首行和回复。
- 终端回退、空回执或状态未知时，先检查
  `agent list --worktree <selector> --json`，不得重开或自动改走 CLI。
  仅在 Orca 明确返回丢失回包的 operationId 时，按其指引在原目录、原主机
  以原参数和 `--retry-launch <operationId>` 恢复同一次请求。

离线复核已保存的投递回执不会打开窗口。工作区 ID 取自 `worktree show`。

```powershell
./scripts/read-orca-receipt.ps1 -Path "<回执路径>" -WorktreeId "<工作区 ID>"
```

## 版本管理

```powershell
$manager = './scripts/handoff-manager.ps1'
& $manager -Action next -ProjectDir "<项目根目录>"
& $manager -Action latest -ProjectDir "<项目根目录>"
& $manager -Action prune -ProjectDir "<项目根目录>" -DryRun
```

## WorkBuddy

安装目录为 `~/.workbuddy/skills/build-new-task`。
完成写入和检查后调用一次 `automation_update`。

- 使用 `mode="create"`、`scheduleType="once"` 和 `status="ACTIVE"`。
- `name` 为 `接力-<slug>`，`cwds` 指向项目根目录。
- `scheduledAt` 取当前时间加 30 秒，格式为 `yyyy-MM-ddTHH:mm:ss`。
- `prompt` 使用[通用模板](workflow.md)，首行写版本化文件绝对路径。

## Antigravity

安装目录为 `~/.gemini/config/skills/build-new-task`。
使用 `ANTIGRAVITY_LS_ADDRESS`、`ANTIGRAVITY_CSRF_TOKEN`、
`ANTIGRAVITY_PROJECT_ID` 和 `ANTIGRAVITY_CONVERSATION_ID`。

1. 调用 `schedule(DurationSeconds=30, Prompt="Fire relay 接力-<slug>")`
   后结束当前轮次。不要用 shell 休眠。
2. 唤醒后使用下方命令立即发送请求。脚本以 UTF-8 JSON 调用
   `http://$env:ANTIGRAVITY_LS_ADDRESS/product.v1.ConversationService/CreateConversation`。
   请求头包括 `Content-Type: application/json; charset=utf-8`、
   `Connect-Protocol-Version: 1` 和 `x-antigravity-csrf-token`。
   请求体包含项目 ID、标题、模型、标签和提示词。
3. 可选用 `schedule(DurationSeconds=25)` 轮询
   `ConversationService/GetConversation`，直到 `RUN_STATE_IDLE`。

```powershell
./scripts/relay-launch.ps1 -TargetHost antigravity -ProjectDir "<项目根目录>" `
    -Slug "<slug>" -DelaySec 0
```

## 独立 Codex CLI 和 Pi Agent

安装目录分别为 `~/.codex/skills/build-new-task` 和
`~/.pi/agent/skills/build-new-task`。按目标选其中一条，先加 `-DryRun` 预演。

```powershell
./scripts/relay-launch.ps1 -TargetHost codex -Standalone `
    -ProjectDir "<项目根目录>" -Slug "<slug>" -DelaySec 30

./scripts/relay-launch.ps1 -TargetHost pi -ProjectDir "<项目根目录>" `
    -Slug "<slug>" -DelaySec 30
```

两者都延迟在后台运行，可用 `-HandoffFile` 和 `-Model`。
默认选择最高版本。日志与提示词保存在 `%TEMP%\build-new-task-logs\`。
Codex 从标准输入读取 UTF-8 提示词。无 `.git` 时添加 `--skip-git-repo-check`。
Pi 使用 `-- <prompt>` 传递提示词。

## 手动切换宿主

输出交接文档完整绝对路径和[开场词](workflow.md)，供用户粘贴到新对话。
