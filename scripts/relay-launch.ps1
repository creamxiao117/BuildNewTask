[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][ValidateSet('codex', 'pi', 'antigravity')][string]$TargetHost,
    [Parameter(Mandatory = $true)][string]$ProjectDir,
    [Parameter(Mandatory = $true)][string]$Slug,
    [int]$DelaySec = 30,
    [string]$SourceId = 'manual',
    [string]$PromptFile = '',
    [string]$Model = '',
    [switch]$DryRun,
    [switch]$Worker
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if (-not (Test-Path -LiteralPath $ProjectDir -PathType Container)) { throw "ProjectDir not found: $ProjectDir" }
$proj = (Resolve-Path -LiteralPath $ProjectDir).Path
$workMd = Join-Path $proj 'WORK.md'
if (-not (Test-Path -LiteralPath $workMd -PathType Leaf)) { throw "WORK.md missing in ProjectDir (fail-closed): $workMd" }

$ts = [DateTimeOffset]::Now.ToString('yyyyMMdd-HHmmss')
$scheduledAt = [DateTimeOffset]::Now.AddSeconds([Math]::Max(0, $DelaySec)).ToString('yyyy-MM-ddTHH:mm:ss')
$relayTitle = "接力-$Slug"
$logDir = Join-Path ([IO.Path]::GetTempPath()) 'build-new-task-logs'
$sessionId = "relay-$Slug-$ts"
$logFile = Join-Path $logDir "$sessionId-$TargetHost.log"
$lastMsgFile = Join-Path $logDir "$sessionId-last.md"
$utf8NoBom = [Text.UTF8Encoding]::new($false)

function Build-DefaultPrompt([string]$Dir, [string]$Src, [string]$Sched) {
    return @"
项目目录：$Dir
来源窗口 ID：$Src
计划触发时间（scheduledAt）：$Sched

读取项目目录 $Dir 下的 AGENTS.md 与 WORK.md，WORK.md 包含当前任务的完整状态与下一步。
若项目根存在 RUNLOG.md：接力开始时先在顶部（最新在上，# RUNLOG.md 标题正下方）追加一条「接力开始」记录（用 shell 取当前时间、来源窗口标识 $Src、目标摘要、当前状态）；结束时在顶部追加「接力结束 — 结论」（做了什么、产物清单、是否继续接力）。
严格基于 WORK.md 直接自主推进任务，不要重新提问已确定事项。
若项目启用 Vibe v4.0 门禁（Justfile/vibe.just + contracts/.lock）：严禁修改 contracts/.lock 或已锁定契约文件，结束前运行 just verify 确认通过。
每完成一个阶段就更新 WORK.md 的「已完成 / 当前状态 / 下一步 / 接力记录」。
完成后标明 DONE，不再调度下一次接力，并给出简洁的结论与产物清单。

## 失败重试协议（仅 1 次，且与正常完成区分）
若本窗口因不可恢复的硬失败无法完成接力：
1. 若 WORK.md 已含标记 ``relay-retry=1``：在 RUNLOG.md 顶部追加「接力结束：失败（重试已用尽）」并停止。
2. 否则在 WORK.md 接力记录区写入 ``relay-retry=1``，记录失败原因并停止。
注意：正常的任务成功完成 / DONE 都不写 ``relay-retry``。
"@
}

$activePromptFile = $PromptFile
if (-not [string]::IsNullOrWhiteSpace($activePromptFile)) {
    if (-not (Test-Path -LiteralPath $activePromptFile -PathType Leaf)) { throw "PromptFile not found: $activePromptFile" }
    $promptText = [IO.File]::ReadAllText($activePromptFile, $utf8NoBom)
}
else {
    $promptText = Build-DefaultPrompt $proj $SourceId $scheduledAt
    $activePromptFile = Join-Path $logDir "$sessionId-prompt.md"
}

$hasGit = Test-Path -LiteralPath (Join-Path $proj '.git')
$modelDesc = if ($Model) { " --model $Model" } else { '' }
$planCmd = switch ($TargetHost) {
    'codex'       { "codex exec -C `"$proj`" -s workspace-write --approve-for-me$(if (-not $hasGit) { ' --skip-git-repo-check' })$modelDesc -o `"$lastMsgFile`" - < `"$activePromptFile`"" }
    'pi'          { "pi -p --name `"$relayTitle`" --session-id `"$sessionId`" --approve --mode text$modelDesc -- <prompt>" }
    'antigravity' { "POST http://`$env:ANTIGRAVITY_LS_ADDRESS/product.v1.ConversationService/CreateConversation (title=`"$relayTitle`")" }
}

if ($DryRun) {
    Write-Output "[DRY-RUN] targetHost  = $TargetHost"
    Write-Output "[DRY-RUN] title       = $relayTitle"
    Write-Output "[DRY-RUN] projectDir  = $proj"
    Write-Output "[DRY-RUN] scheduledAt = $scheduledAt (delay=${DelaySec}s)"
    Write-Output "[DRY-RUN] promptFile  = $activePromptFile"
    Write-Output "[DRY-RUN] logFile     = $logFile"
    Write-Output "[DRY-RUN] command     = $planCmd"
    exit 0
}

[IO.Directory]::CreateDirectory($logDir) | Out-Null
if ([string]::IsNullOrWhiteSpace($PromptFile)) {
    [IO.File]::WriteAllText($activePromptFile, ($promptText -replace "`r`n", "`n"), $utf8NoBom)
}

if ($TargetHost -eq 'antigravity') {
    if ($DelaySec -gt 0) {
        Write-Output "[INFO] For Antigravity, prefer native schedule(DurationSeconds=$DelaySec) then ConversationService/CreateConversation."
        Write-Output "[INFO] Pass -DelaySec 0 to fire CreateConversation immediately when ANTIGRAVITY_LS_ADDRESS and ANTIGRAVITY_CSRF_TOKEN are set."
        exit 0
    }
    if (-not $env:ANTIGRAVITY_LS_ADDRESS -or -not $env:ANTIGRAVITY_CSRF_TOKEN) { throw 'Missing ANTIGRAVITY_LS_ADDRESS or ANTIGRAVITY_CSRF_TOKEN.' }
    $body = @{ projectId = $env:ANTIGRAVITY_PROJECT_ID; title = $relayTitle; model = $(if ($Model) { $Model } else { 'flash' }); tags = @('relay', 'build-new-task'); prompt = @(@{ text = $promptText }) }
    $hdrs = @{ 'Content-Type' = 'application/json; charset=utf-8'; 'Connect-Protocol-Version' = '1'; 'x-antigravity-csrf-token' = $env:ANTIGRAVITY_CSRF_TOKEN }
    $resp = Invoke-RestMethod -Method Post -Uri "http://$($env:ANTIGRAVITY_LS_ADDRESS)/product.v1.ConversationService/CreateConversation" -Headers $hdrs -Body ($utf8NoBom.GetBytes(($body | ConvertTo-Json -Depth 6))) -TimeoutSec 15
    Write-Output "[OK] Created Antigravity relay conversation: $($resp.conversation.id) ($relayTitle)"
    exit 0
}

$bin = Get-Command $TargetHost -ErrorAction SilentlyContinue
if (-not $bin) { throw "Required host CLI not found on PATH: $TargetHost" }

if (-not $Worker) {
    $wArgs = @('-NoLogo', '-NoProfile', '-File', $PSCommandPath, '-Worker', '-TargetHost', $TargetHost, '-ProjectDir', $proj, '-Slug', $Slug, '-DelaySec', "$DelaySec", '-SourceId', $SourceId, '-PromptFile', $activePromptFile)
    if ($Model) { $wArgs += @('-Model', $Model) }
    $p = Start-Process -FilePath 'pwsh' -ArgumentList $wArgs -WindowStyle Hidden -PassThru
    Write-Output "[OK] Scheduled detached $TargetHost relay '$relayTitle' (PID=$($p.Id), scheduledAt=$scheduledAt)"
    Write-Output "     promptFile = $activePromptFile"
    Write-Output "     logFile    = $logFile"
    exit 0
}

if ($DelaySec -gt 0) { Start-Sleep -Seconds $DelaySec }
$psi = [Diagnostics.ProcessStartInfo]::new()
$psi.WorkingDirectory = $proj; $psi.UseShellExecute = $false
$psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true; $psi.RedirectStandardInput = ($TargetHost -eq 'codex')
if ($TargetHost -eq 'codex') {
    $psi.FileName = $bin.Source
    foreach ($a in @('exec', '-C', $proj, '-s', 'workspace-write', '--approve-for-me')) { $psi.ArgumentList.Add($a) }
    if (-not $hasGit) { $psi.ArgumentList.Add('--skip-git-repo-check') }
    if ($Model) { $psi.ArgumentList.Add('--model'); $psi.ArgumentList.Add($Model) }
    $psi.ArgumentList.Add('-o'); $psi.ArgumentList.Add($lastMsgFile); $psi.ArgumentList.Add('-')
}
else {
    $psi.FileName = 'pwsh'
    foreach ($a in @('-NoLogo', '-NoProfile', '-File', $bin.Source, '-p', '--name', $relayTitle, '--session-id', $sessionId, '--approve', '--mode', 'text')) { $psi.ArgumentList.Add($a) }
    if ($Model) { $psi.ArgumentList.Add('--model'); $psi.ArgumentList.Add($Model) }
    $psi.ArgumentList.Add('--'); $psi.ArgumentList.Add($promptText)
}
$proc = [Diagnostics.Process]::Start($psi)
if ($TargetHost -eq 'codex') { $sw = [IO.StreamWriter]::new($proc.StandardInput.BaseStream, $utf8NoBom); $sw.Write($promptText); $sw.Dispose() }
$out = $proc.StandardOutput.ReadToEnd(); $err = $proc.StandardError.ReadToEnd()
$proc.WaitForExit()
[IO.File]::WriteAllText($logFile, "=== EXIT $($proc.ExitCode) ($scheduledAt) ===`n--- STDOUT ---`n$out`n--- STDERR ---`n$err`n", $utf8NoBom)
exit $proc.ExitCode
