#requires -Version 7.3
# 仅复核已保存的 Orca 投递回执，不发起新请求。
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Path,
    [Parameter(Mandatory)][string]$WorktreeId
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$reply = Get-Content -LiteralPath $Path -Raw -Encoding utf8 | ConvertFrom-Json -AsHashtable -NoEnumerate
if ($reply -isnot [Collections.IDictionary] -or $reply['ok'] -isnot [bool] -or !$reply.ok -or
    $reply['result'] -isnot [Collections.IDictionary]) { throw "无有效回执，禁止重发。见 $Path" }
$result = $reply.result
# agent launch 直接返回结果，部分宿主将其嵌套在 launch 字段中。
$launch = $result['launch'] ?? $result
$actual = $launch['worktreeId'] ?? $result['worktreeId'] ?? $result['worktree']?['id']
if ($actual -isnot [string] -or $actual -cne $WorktreeId) { throw "回执工作区不匹配，禁止重发。见 $Path" }
$handle = $launch['outcome']?['handle']
if ($handle -isnot [string] -or [string]::IsNullOrWhiteSpace($handle) -or
    'structured' -cne $launch.outcome['kind'] -or 'journaled' -cne $launch['prompt']?['outcome']) {
    throw "未确认原生聊天及提示词投递，禁止重发。见 $Path"
}
Write-Output "[OK] worktree = $actual"
Write-Output "[OK] handle = $handle | structured | journaled"
if ($launch.outcome['sessionId']) { Write-Output "[OK] orca_session_id:$($launch.outcome.sessionId)" }
