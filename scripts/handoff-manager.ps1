[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][ValidateSet('next', 'latest', 'prune')][string]$Action,
    [Parameter(Mandatory = $true)][string]$ProjectDir,
    [string]$BaselineCommit = '',
    [switch]$DryRun
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if (-not (Test-Path -LiteralPath $ProjectDir -PathType Container)) {
    throw "ProjectDir not found: $ProjectDir"
}

$proj = (Resolve-Path -LiteralPath $ProjectDir).Path
$utf8NoBom = [Text.UTF8Encoding]::new($false)

function Get-HandoffItems([string]$Dir) {
    $matched = [Collections.Generic.List[object]]::new()
    foreach ($f in (Get-ChildItem -LiteralPath $Dir -File -ErrorAction Stop)) {
        if ($f.Name -match '^HANDOFF-v(\d+)\.md$') {
            $matched.Add([PSCustomObject]@{
                Version = [int]$Matches[1]
                File    = $f
            })
        }
    }
    return @($matched | Sort-Object -Property Version)
}

function Resolve-BaselineSha([string]$Dir, [string]$ExplicitCommit) {
    if (-not [string]::IsNullOrWhiteSpace($ExplicitCommit)) {
        return $ExplicitCommit.Trim()
    }
    if (Test-Path -LiteralPath (Join-Path $Dir '.git')) {
        $sha = (& git -C $Dir rev-parse --short HEAD 2>$null)
        if ($LASTEXITCODE -eq 0 -and -not [string]::IsNullOrWhiteSpace($sha)) {
            return $sha.Trim()
        }
    }
    return 'uncommitted'
}

$items = @(Get-HandoffItems $proj)

switch ($Action) {
    'next' {
        $nextNum = if ($items.Count -gt 0) { $items[-1].Version + 1 } else { 1 }
        $latestFile = if ($items.Count -gt 0) { $items[-1].File.FullName } else { '' }
        Write-Output "NEXT_VERSION=v$nextNum"
        Write-Output "NEXT_FILE=$(Join-Path $proj "HANDOFF-v$nextNum.md")"
        Write-Output "LATEST_FILE=$latestFile"
    }
    'latest' {
        if ($items.Count -eq 0) {
            throw "No HANDOFF-v*.md found in $proj"
        }
        $latest = $items[-1]
        Write-Output "LATEST_VERSION=v$($latest.Version)"
        Write-Output "LATEST_FILE=$($latest.File.FullName)"
    }
    'prune' {
        if ($items.Count -eq 0) {
            Write-Output "[INFO] No HANDOFF-v*.md found in $proj; nothing to prune."
            exit 0
        }
        $latest = $items[-1]
        $older = if ($items.Count -gt 1) { @($items[0..($items.Count - 2)]) } else { @() }
        $sha = Resolve-BaselineSha $proj $BaselineCommit

        if ($DryRun) {
            Write-Output "[DRY-RUN] keep baseline = $($latest.File.FullName) (commit=$sha)"
            foreach ($o in $older) {
                Write-Output "[DRY-RUN] remove = $($o.File.FullName)"
            }
            exit 0
        }

        foreach ($o in $older) {
            Remove-Item -LiteralPath $o.File.FullName -Force
        }

        $raw = [IO.File]::ReadAllText($latest.File.FullName, [Text.Encoding]::UTF8)
        $content = $raw -replace "`r`n", "`n"
        $content = $content.Replace('（`active`）', '（`baseline`）')
        $content = [regex]::Replace($content, '(?m)^(- \*\*状态\*\*：\s*)`?active`?.*$', '${1}`baseline`')
        if ($content -match '(?m)^- \*\*基线提交（Base Commit）\*\*：.*$') {
            $content = [regex]::Replace(
                $content,
                '(?m)^- \*\*基线提交（Base Commit）\*\*：.*$',
                "- **基线提交（Base Commit）**：``$sha``"
            )
        }
        [IO.File]::WriteAllText($latest.File.FullName, $content, $utf8NoBom)
        Write-Output "[OK] Baseline retained: $($latest.File.FullName) (removed $($older.Count) older version(s), commit=$sha)"
    }
}
