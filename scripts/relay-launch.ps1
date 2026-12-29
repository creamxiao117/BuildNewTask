[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][ValidateSet('orca', 'codex', 'pi', 'antigravity')][string]$TargetHost,
    [Parameter(Mandatory = $true)][string]$ProjectDir,
    [Parameter(Mandatory = $true)][string]$Slug,
    [int]$DelaySec = 30,
    [string]$SourceId = 'manual',
    [string]$HandoffFile = '',
    [string]$PromptFile = '',
    [string]$Model = '',
    [switch]$Standalone,
    [switch]$ReadOnlyReceipt,
    [switch]$DryRun,
    [switch]$Worker
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if (-not (Test-Path -LiteralPath $ProjectDir -PathType Container)) { throw "ProjectDir not found: $ProjectDir" }
$proj = [IO.Path]::TrimEndingDirectorySeparator((Resolve-Path -LiteralPath $ProjectDir).Path)

function Resolve-HandoffFile([string]$Dir, [string]$Explicit) {
    if (-not [string]::IsNullOrWhiteSpace($Explicit)) {
        $candidate = if ([IO.Path]::IsPathRooted($Explicit)) { $Explicit } else { Join-Path $Dir $Explicit }
        if (-not (Test-Path -LiteralPath $candidate -PathType Leaf)) {
            throw "HandoffFile not found (fail-closed): $candidate"
        }
        return (Resolve-Path -LiteralPath $candidate).Path
    }
    $matched = [Collections.Generic.List[object]]::new()
    foreach ($f in (Get-ChildItem -LiteralPath $Dir -File -ErrorAction Stop)) {
        if ($f.Name -match '^HANDOFF-v(\d+)\.md$') {
            $matched.Add([PSCustomObject]@{ Version = [int]$Matches[1]; Path = $f.FullName })
        }
    }
    if ($matched.Count -eq 0) {
        throw "No HANDOFF-v*.md found in ProjectDir (fail-closed): $Dir"
    }
    return ($matched | Sort-Object -Property Version | Select-Object -Last 1).Path
}

$resolvedHandoff = Resolve-HandoffFile $proj $HandoffFile
$handoffName = [IO.Path]::GetFileName($resolvedHandoff)
$handoffVer = if ($handoffName -match '^HANDOFF-v(\d+)\.md$') { "v$($Matches[1])" } else { 'custom' }

$ts = [DateTimeOffset]::Now.ToString('yyyyMMdd-HHmmss')
$scheduledAt = [DateTimeOffset]::Now.AddSeconds([Math]::Max(0, $DelaySec)).ToString('yyyy-MM-ddTHH:mm:ss')
$relayTitle = "接力-$Slug"
$logDir = Join-Path ([IO.Path]::GetTempPath()) 'build-new-task-logs'
$sessionId = "relay-$Slug-$ts"
$logFile = Join-Path $logDir "$sessionId-$TargetHost.log"
$lastMsgFile = Join-Path $logDir "$sessionId-last.md"
$utf8NoBom = [Text.UTF8Encoding]::new($false)

if ($Standalone -and $TargetHost -ne 'codex') { throw '-Standalone 仅用于独立 Codex CLI。' }
if ($TargetHost -eq 'codex' -and $env:ORCA_STRUCTURED_SESSION -eq '1' -and !$Standalone -and !$Worker) {
    $TargetHost = 'orca'
}
if ($TargetHost -eq 'orca') {
    if ($Worker -or $Model) { throw 'Orca 原生接力使用 Codex 默认模型，不接受 -Worker 或 -Model。' }
    if ($SourceId -eq 'manual' -and $env:ORCA_AGENT_SESSION_ID) { $SourceId = $env:ORCA_AGENT_SESSION_ID }
    & "$PSScriptRoot/relay-orca.ps1" -ProjectDir $proj -HandoffFile $resolvedHandoff -Version $handoffVer `
        -SourceId $SourceId -ScheduledAt $scheduledAt -DelaySec $DelaySec -LogDir $logDir `
        -PromptFile $PromptFile -DryRun:$DryRun -ReadOnlyReceipt:$ReadOnlyReceipt
    return
}
if ($ReadOnlyReceipt) { throw '-ReadOnlyReceipt 仅用于 Orca 原生接力。' }

function Build-DefaultPrompt([string]$Dir, [string]$HandoffPath, [string]$Ver, [string]$Src, [string]$Sched) {
    return @"
交接文档：$HandoffPath
交接版本：$Ver
项目目录：$Dir
来源窗口 ID：$Src
计划触发时间（scheduledAt）：$Sched

先完整读取上方绝对路径的交接文档（以及项目根存在的 AGENTS.md / WORK.md）；不要依赖 @ 文件引用。
若项目根存在 RUNLOG.md：接力开始时先在顶部（最新在上，# RUNLOG.md 标题正下方）追加一条「接力开始」记录（用 shell 取当前时间、来源窗口标识 $Src、交接版本 $Ver、目标摘要、当前状态）；结束时在顶部追加「接力结束 — 结论」（做了什么、产物清单、是否继续接力）。
若项目启用 Vibe v4.0 + AutoDeBug（存在 Justfile 与 .autodebug/）：接盘后先运行 ``just audit-check`` 核对现场凭证是否新鲜；严禁修改 ``contracts/.lock``、已锁定契约文件或 ``.autodebug/``；交付前运行 ``just verify`` / ``just audit`` 确认通过。
严格基于交接文档直接自主推进任务，不要重新提问已拍板事项。
每完成一个阶段更新当前交接文档（若项目使用 WORK.md 同步更新）；如需再次换窗口接力，必须先用 ``handoff-manager.ps1 -Action next`` 生成递增版本的新 ``HANDOFF-v<N+1>.md``，并在新对话首行写入新文档绝对路径。
提交并推送后，运行 ``handoff-manager.ps1 -Action prune -ProjectDir "$Dir"`` 清理历史中间版本，仅保留最新基线 ``HANDOFF-v<N>.md``。
完成后标明 DONE，不再调度下一次接力，并给出简洁的结论与产物清单。

## 失败重试协议（仅 1 次，且与正常完成区分）
若本窗口因不可恢复的硬失败无法完成接力：
1. 若交接文档 $HandoffPath 已含标记 ``relay-retry=1``：在 RUNLOG.md 顶部追加「接力结束：失败（重试已用尽）」并停止。
2. 否则在交接文档 $HandoffPath 的接力记录区写入 ``relay-retry=1``，记录失败原因并停止。
注意：正常的任务成功完成 / 链式接力 / DONE 都不写 ``relay-retry``。
"@
}

$activePromptFile = $PromptFile
if (-not [string]::IsNullOrWhiteSpace($activePromptFile)) {
    if (-not (Test-Path -LiteralPath $activePromptFile -PathType Leaf)) { throw "PromptFile not found: $activePromptFile" }
    $promptText = [IO.File]::ReadAllText($activePromptFile, $utf8NoBom)
}
else {
    $promptText = Build-DefaultPrompt -Dir $proj -HandoffPath $resolvedHandoff -Ver $handoffVer -Src $SourceId -Sched $scheduledAt
    $activePromptFile = Join-Path $logDir "$sessionId-prompt.md"
}

$hasGit = Test-Path -LiteralPath (Join-Path $proj '.git')
$modelDesc = if ($Model) { " --model $Model" } else { '' }
$planCmd = switch ($TargetHost) {
    'codex'       { "codex exec -C `"$proj`" --approve-for-me$(if (-not $hasGit) { ' --skip-git-repo-check' })$modelDesc -o `"$lastMsgFile`" - < `"$activePromptFile`"" }
    'pi'          { "pi -p --name `"$relayTitle`" --session-id `"$sessionId`" --approve --mode text$modelDesc -- <prompt>" }
    'antigravity' { "POST http://`$env:ANTIGRAVITY_LS_ADDRESS/product.v1.ConversationService/CreateConversation (title=`"$relayTitle`")" }
}

if ($DryRun) {
    Write-Output "[DRY-RUN] targetHost  = $TargetHost"
    Write-Output "[DRY-RUN] title       = $relayTitle"
    Write-Output "[DRY-RUN] projectDir  = $proj"
    Write-Output "[DRY-RUN] handoffFile = $resolvedHandoff ($handoffVer)"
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
    $wArgs = @('-NoLogo', '-NoProfile', '-File', $PSCommandPath, '-Worker', '-TargetHost', $TargetHost, '-ProjectDir', $proj, '-Slug', $Slug, '-DelaySec', "$DelaySec", '-SourceId', $SourceId, '-HandoffFile', $resolvedHandoff, '-PromptFile', $activePromptFile)
    if ($Model) { $wArgs += @('-Model', $Model) }
    $p = Start-Process -FilePath 'pwsh' -ArgumentList $wArgs -WindowStyle Hidden -PassThru
    Write-Output "[OK] Scheduled detached $TargetHost relay '$relayTitle' (PID=$($p.Id), scheduledAt=$scheduledAt)"
    Write-Output "     handoffFile = $resolvedHandoff ($handoffVer)"
    Write-Output "     promptFile  = $activePromptFile"
    Write-Output "     logFile     = $logFile"
    exit 0
}

if ($DelaySec -gt 0) { Start-Sleep -Seconds $DelaySec }
$psi = [Diagnostics.ProcessStartInfo]::new()
$psi.WorkingDirectory = $proj; $psi.UseShellExecute = $false
$psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true; $psi.RedirectStandardInput = ($TargetHost -eq 'codex')
if ($TargetHost -eq 'codex') {
    $psi.FileName = $bin.Source
    foreach ($a in @('exec', '-C', $proj, '--approve-for-me')) { $psi.ArgumentList.Add($a) }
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
