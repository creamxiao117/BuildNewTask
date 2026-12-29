#requires -Version 7.3
# 离线回归仅预演或使用模拟 CLI，不启动真实聊天。
Describe 'Orca 原生接力' {
    BeforeAll {
        $script:launcher = Join-Path $PSScriptRoot '../scripts/relay-launch.ps1'
        $folder = (New-Item -ItemType Directory -Path "$TestDrive/中文 项目").FullName
        foreach ($n in 2, 10) { Set-Content -LiteralPath "$folder/HANDOFF-v$n.md" -Value "v$n" }
        $script:options = @{ ProjectDir = $folder; Slug = 'check'; DryRun = $true }
        $script:oldCli = $env:ORCA_CLI_COMMAND
        $script:oldSession = $env:ORCA_STRUCTURED_SESSION
        $env:ORCA_CLI_COMMAND = (Get-Command pwsh -CommandType Application | Select-Object -First 1).Source
        $env:ORCA_STRUCTURED_SESSION = '1'
    }
    AfterAll {
        $env:ORCA_CLI_COMMAND = $oldCli
        $env:ORCA_STRUCTURED_SESSION = $oldSession
    }
    It '按数值选最新版本，首行保留中文和空格' {
        $preview = & $launcher @options -TargetHost orca -ReadOnlyReceipt
        ($preview[-1] -split "\r?\n")[0] | Should Be "交接文档：$(Join-Path $folder 'HANDOFF-v10.md')"
        $preview[-1] | Should Match '禁止写入'
        $preview[0] | Should Match '--surface chat'
    }
    It '原生会话内旧命令默认进入聊天，允许锁定旧版本' {
        $preview = & $launcher @options -TargetHost codex -HandoffFile HANDOFF-v2.md
        $preview[0] | Should Match 'agent launch'
        $preview[-1] | Should Match '交接版本：v2'
    }
    It '根目录允许尾部分隔符，子目录的同名文档不能冒充根文档' {
        $preview = & $launcher -ProjectDir "$folder/" -Slug check -TargetHost orca -DryRun
        $preview[-1] | Should Match '交接版本：v10'
        $child = New-Item -ItemType Directory -Path "$folder/child"
        Set-Content -LiteralPath "$child/HANDOFF-v3.md" -Value 'v3'
        { & $launcher @options -TargetHost orca -HandoffFile child/HANDOFF-v3.md } | Should Throw '项目根目录'
    }
    It '独立 CLI 不同时使用冲突的沙箱参数' {
        $preview = & $launcher @options -TargetHost codex -Standalone
        $preview[-1] | Should Match 'codex exec.*--approve-for-me'
        $preview[-1] | Should Not Match ' -s |--sandbox'
    }
    It '指定文档缺失时停止' {
        { & $launcher @options -TargetHost orca -HandoffFile HANDOFF-v3.md } | Should Throw 'HandoffFile not found'
    }
    It '拒绝首行不匹配和只读模式下的自定义提示' {
        { & $launcher @options -TargetHost orca -PromptFile "$folder/HANDOFF-v2.md" } | Should Throw '首行'
        { & $launcher @options -TargetHost orca -PromptFile "$folder/HANDOFF-v2.md" -ReadOnlyReceipt } | Should Throw '只读'
    }
    It '原生接力拒绝覆盖默认模型' {
        { & $launcher @options -TargetHost orca -Model 'other' } | Should Throw '默认模型'
    }
    It '模拟完整投递，同一版本第二次调用不能重复启动' {
        $env:ORCA_CLI_COMMAND = 'offline-orca-test'
        Mock Get-Command {
            @{ Source = {
                if ($args[0] -eq 'worktree') {
                    $wt = @{ id = 'wt'; hostId = 'local'; path = $folder }
                    @{ ok = $true; result = @{worktree=$wt} } | ConvertTo-Json -Depth 5
                } elseif ($args[0] -eq 'agent' -and $args[1] -eq 'launch') {
                    $args[[array]::IndexOf($args, '--prompt') + 1] | Add-Content -LiteralPath "$folder/sent.txt"
                    '{"ok":true,"result":{"worktreeId":"wt","outcome":{"kind":"structured","handle":"chat-1"},"prompt":{"outcome":"journaled"}}}'
                } else { throw '意外的 CLI 命令' }
            } }
        } -ParameterFilter { $Name -eq 'offline-orca-test' }
        $LASTEXITCODE = 0
        $native = Join-Path $PSScriptRoot '../scripts/relay-orca.ps1'
        $request = @{
            ProjectDir = $folder; HandoffFile = (Join-Path $folder 'HANDOFF-v2.md'); Version = 'v2'
            SourceId = 'source'; ScheduledAt = 'now'; DelaySec = 0; LogDir = $folder
        }
        $reply = & $native @request
        $reply[-1] | Should Match 'chat-1'
        $sent = Get-Content -LiteralPath "$folder/sent.txt"
        $sent[0] | Should Be "交接文档：$($request.HandoffFile)"
        { & $native @request } | Should Throw '禁止重复启动'
        @(Select-String -LiteralPath "$folder/sent.txt" -Pattern '^交接文档：').Count | Should Be 1
    }
}

Describe 'Orca 离线回执校验' {
    BeforeEach {
        $script:reader = Join-Path $PSScriptRoot '../scripts/read-orca-receipt.ps1'
        $script:file = "$TestDrive/receipt.json"
        $script:record = @{
            worktreeId = 'wt'
            outcome = @{ kind = 'structured'; handle = 'chat-1'; sessionId = 'one' }
            prompt = @{ outcome = 'journaled' }
        }
    }
    It '接受本机 agent launch 直接返回的投递回执' {
        @{ok=$true; result=$record} | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $file
        (& $reader -Path $file -WorktreeId wt)[-1] | Should Match 'orca_session_id:one'
    }
    It '兼容 launch 嵌套回执' {
        @{ok=$true; result=@{launch=$record}} | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $file
        (& $reader -Path $file -WorktreeId wt)[1] | Should Match 'chat-1'
    }
    It '拒绝错误的工作区' {
        @{ok=$true; result=$record} | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $file
        { & $reader -Path $file -WorktreeId other } | Should Throw '不匹配'
    }
    It '拒绝纯空白和非字符串句柄' {
        foreach ($value in '   ', $true) {
            $record.outcome.handle = $value
            @{ok=$true; result=$record} | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $file
            { & $reader -Path $file -WorktreeId wt } | Should Throw '未确认'
        }
    }
    It '拒绝空回执和未成功的请求' {
        foreach ($raw in '', '{"ok":false}', '{"ok":"false"}') {
            Set-Content -LiteralPath $file -Value $raw
            { & $reader -Path $file -WorktreeId wt } | Should Throw '无有效回执'
        }
    }
    It '拒绝终端回退和未投递' {
        $record.outcome.kind = 'terminal'
        @{ok=$true; result=$record} | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $file
        { & $reader -Path $file -WorktreeId wt } | Should Throw '未确认'
        $record.outcome.kind = 'structured'
        $record.Remove('prompt')
        @{ok=$true; result=$record} | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $file
        { & $reader -Path $file -WorktreeId wt } | Should Throw '未确认'
    }
}
