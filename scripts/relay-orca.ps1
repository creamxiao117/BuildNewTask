#requires -Version 7.3
# 由 relay-launch.ps1 调用。只在指定的本地工作区启动一次 Codex 原生聊天。
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$ProjectDir,
    [Parameter(Mandatory)][string]$HandoffFile,
    [Parameter(Mandatory)][string]$Version,
    [Parameter(Mandatory)][string]$SourceId,
    [Parameter(Mandatory)][string]$ScheduledAt,
    [Parameter(Mandatory)][int]$DelaySec,
    [Parameter(Mandatory)][string]$LogDir,
    [string]$PromptFile,
    [switch]$ReadOnlyReceipt,
    [switch]$DryRun
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
if ($Version -notmatch '^v\d+$' -or $HandoffFile -ne (Join-Path $ProjectDir "HANDOFF-$Version.md")) {
    throw 'Orca 仅接收项目根目录的 HANDOFF-v<N>.md。'
}
$firstLine = "交接文档：$HandoffFile"
if ($PromptFile) {
    if ($ReadOnlyReceipt) { throw '只读验收不接受自定义提示词。' }
    $brief = Get-Content -LiteralPath $PromptFile -Raw -Encoding utf8
    if (($brief -split '\r?\n', 2)[0] -cne $firstLine) { throw "提示词首行必须是 $firstLine" }
} else {
    $task = if ($ReadOnlyReceipt) {
        '仅做只读验收。完整读取交接文档，按其中的只读核对项中文回复。禁止写入、派工、启动实验或再接力。无法读取时如实报告。'
    } else {
        '完整读取交接文档及已有的 AGENTS.md、WORK.md。仅继续用户已授权的下一步，遵守项目验收和记录要求。无法读取时停止。完成后中文回复 DONE 和结果，不自动再接力。'
    }
    $brief = $firstLine, "交接版本：$Version", "项目目录：$ProjectDir", "来源窗口 ID：$SourceId",
        "计划触发时间：$ScheduledAt", $task -join "`n"
}

$cli = if ($env:ORCA_CLI_COMMAND) { $env:ORCA_CLI_COMMAND } elseif ($env:ORCA_DEV_REPO_ROOT) { 'orca-dev' } elseif ($IsLinux) { 'orca-ide' } else { 'orca' }
$cli = (Get-Command -Name $cli -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
$selector = "path:$ProjectDir"
$launchArgs = @('agent', 'launch', '--environment', 'local', '--worktree', $selector,
    '--agent', 'codex', '--surface', 'chat', '--prompt', $brief, '--json')
$key = if ($IsWindows) { $HandoffFile.ToUpperInvariant() } else { $HandoffFile }
$digest = [Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($key))
$receipt = Join-Path $LogDir "orca-$Version-$([Convert]::ToHexString($digest).Substring(0,24)).json"
if ($DryRun) {
    Write-Output "[DRY-RUN] $cli agent launch --environment local --worktree $selector --agent codex --surface chat"
    Write-Output "[DRY-RUN] receipt = $receipt"
    Write-Output $brief
    return
}

$before = (Get-FileHash -LiteralPath $HandoffFile -Algorithm SHA256).Hash
if ($DelaySec -gt 0) { Start-Sleep -Seconds $DelaySec }
if ((Get-FileHash -LiteralPath $HandoffFile -Algorithm SHA256).Hash -ne $before) {
    throw '等待期间交接文件有变化，已停止。'
}
$info = & $cli worktree show --environment local --worktree $selector --json | ConvertFrom-Json
if ($LASTEXITCODE -ne 0 -or $info.ok -isnot [bool] -or !$info.ok) { throw "无法确认 Orca 工作区 $selector" }
$workspace = $info.result.worktree
if ($workspace.hostId -ne 'local' -or [string]::IsNullOrWhiteSpace($workspace.id) -or
    [IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetFullPath($workspace.path)) -ne $ProjectDir) {
    throw "Orca 工作区与项目根目录不一致：$selector"
}

# 先原子占位。回包丢失或进程中断时保留占位，避免重开第二个窗口。
[IO.Directory]::CreateDirectory($LogDir) | Out-Null
try {
    $stream = [IO.File]::Open($receipt, 'CreateNew', 'Write', 'None')
} catch [IO.IOException] {
    throw "无法独占创建回执，禁止重复启动。请先核对 $receipt 和 Orca 会话列表。"
}
try {
    Write-Output "receipt = $receipt"
    $raw = (& $cli @launchArgs | Out-String)
    $stream.Write([Text.Encoding]::UTF8.GetBytes($raw))
} finally {
    $stream.Dispose()
}
if ($LASTEXITCODE -ne 0 -or !$raw.Trim()) { throw "启动未确认，请检查 $receipt，禁止重新发起。" }
& "$PSScriptRoot/read-orca-receipt.ps1" -Path $receipt -WorktreeId $workspace.id
