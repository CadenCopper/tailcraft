BeforeAll {
    . "$PSScriptRoot/join.ps1"
    # The watchdog ships as a here-string; dot-source exactly that text (no -Address, so it only defines functions).
    . ([scriptblock]::Create($WatchdogPs1))
    # Windows-only cmdlets do not exist under pwsh on a Mac; stub them so Mock can replace them.
    foreach ($n in 'Get-ScheduledTask', 'Stop-ScheduledTask', 'Unregister-ScheduledTask', 'New-ScheduledTaskAction', 'Get-CimInstance', 'Start-ScheduledTask', 'Register-ScheduledTask', 'New-ScheduledTaskTrigger', 'New-ScheduledTaskPrincipal', 'New-ScheduledTaskSettingsSet', 'Get-NetTCPConnection', 'Set-Clipboard', 'Expand-Archive') {
        if (-not (Get-Command $n -ErrorAction SilentlyContinue)) { Set-Item "function:global:$n" { param($TaskName, $Execute, $Argument, $Confirm, $ErrorAction, $Filter) } }
    }
}

Describe 'join.ps1' {
    It 'is ASCII only' {
        @([IO.File]::ReadAllBytes("$PSScriptRoot/join.ps1") | Where-Object { $_ -gt 127 }).Count | Should -Be 0
    }
}

Describe 'Test-TailcatAddress' {
    It 'rejects <a>' -ForEach @(
        @{ a = "a'b" }, @{ a = 'a b' }, @{ a = 'a;b' }, @{ a = 'a`b' }, @{ a = 'a"b' }, @{ a = '' },
        @{ a = '-x' }, @{ a = '--bind=0.0.0.0' }, @{ a = "tcAbC`n" }
    ) { Test-TailcatAddress $a | Should -BeFalse }
    It 'accepts <a>' -ForEach @(@{ a = 'tcAbC-_9' }, @{ a = 'mc.example.com' }, @{ a = '_x-' }) {
        Test-TailcatAddress $a | Should -BeTrue
    }
}

Describe 'Get-TailcatArch' {
    It 'maps AMD64' { Get-TailcatArch 'AMD64' | Should -Be 'amd64' }
    It 'maps ARM64' { Get-TailcatArch 'ARM64' | Should -Be 'arm64' }
    It 'throws on x86' { { Get-TailcatArch 'x86' } | Should -Throw }
    It 'prefers ARCHITEW6432 (32-bit PowerShell on 64-bit Windows)' { Get-TailcatArch 'x86' 'AMD64' | Should -Be 'amd64' }
    It 'prefers ARCHITEW6432 on ARM64' { Get-TailcatArch 'x86' 'ARM64' | Should -Be 'arm64' }
}

Describe 'Join-TailCraft parameters' {
    It '-Uninstall does not require -Address' {
        $p = (Get-Command Join-TailCraft).Parameters
        $p['Address'].ParameterSets.Keys | Should -Not -Contain 'Uninstall'
        $p['Uninstall'].ParameterSets.Keys | Should -Contain 'Uninstall'
        $p['RemoveKey'].ParameterSets.Keys | Should -Contain 'Uninstall'
    }
}

Describe 'Get-OrCreateClientKey' {
    BeforeEach { $script:pub = 'nodekey:' + ('ab' * 32) }

    It 'keeps an existing client-default, reads it with printpub and never generates' {
        Mock Invoke-Tailcat {
            if ($args -contains '--list') { 'other'; 'client-default' }
            elseif ($args -contains 'printpub') { $script:pub }
        }
        Get-OrCreateClientKey 'tailcat.exe' | Should -Be $script:pub
        Should -Invoke Invoke-Tailcat -Times 0 -ParameterFilter { $args -contains '--client' }
    }
    It 'generates when absent, parses the nodekey line and never calls printpub' {
        Mock Invoke-Tailcat {
            if ($args -contains '--list') { 'other' }
            elseif ($args -contains '--client') { '# wrote file to C:\x.json'; $script:pub }
        }
        Get-OrCreateClientKey 'tailcat.exe' | Should -Be $script:pub
        Should -Invoke Invoke-Tailcat -Times 1 -ParameterFilter { $args -contains '--client' }
        Should -Invoke Invoke-Tailcat -Times 0 -ParameterFilter { $args -contains 'printpub' }
    }
}

Describe 'Remove-ClientKey' {
    It 'returns true when client-default is gone afterwards' {
        Mock Invoke-Tailcat { if ($args -contains '--list') { 'other' } }
        Remove-ClientKey 'tailcat.exe' | Should -BeTrue
        Should -Invoke Invoke-Tailcat -Times 1 -ParameterFilter { $args -contains '--delete' }
    }
    It 'returns false when client-default is still listed' {
        Mock Invoke-Tailcat { if ($args -contains '--list') { 'client-default' } }
        Remove-ClientKey 'tailcat.exe' | Should -BeFalse
    }
}

Describe 'Get-SlpRequest' {
    It 'builds handshake (next state 1) + status request' {
        # Same bytes as deploy/slp.py for 127.0.0.1:25565.
        $want = [byte[]](0x13, 0x00, 0xff, 0xff, 0xff, 0xff, 0x0f, 0x09, 0x31, 0x32, 0x37, 0x2e, 0x30, 0x2e, 0x30, 0x2e, 0x31, 0x63, 0xdd, 0x01, 0x01, 0x00)
        $got = Get-SlpRequest 25565
        $got.GetType() | Should -Be ([byte[]])
        ($got -join ',') | Should -Be ($want -join ',')
    }
    It 'encodes varints' {
        ((ConvertTo-VarInt 300) -join ',') | Should -Be '172,2'
        ((ConvertTo-VarInt 0) -join ',') | Should -Be '0'
    }
}

Describe 'Test-SlpResponse' {
    BeforeAll {
        function New-Packet([byte]$id, [string]$json) {
            $s = [Text.Encoding]::UTF8.GetBytes($json)
            $body = [byte[]](@($id) + (ConvertTo-VarInt $s.Length) + $s)
            return , [byte[]]((ConvertTo-VarInt $body.Length) + $body)
        }
        $script:ok = New-Packet 0 ('{"version":{"name":"Paper 1.21.8","protocol":772},"description":"' + ('x' * 200) + '"}')
    }
    It 'accepts a full status response' { Test-SlpResponse $script:ok | Should -BeTrue }
    It 'rejects a truncated response' { Test-SlpResponse $script:ok[0..($script:ok.Length - 2)] | Should -BeFalse }
    It 'rejects an empty buffer' { Test-SlpResponse ([byte[]]@()) | Should -BeFalse }
    It 'rejects a wrong packet id' { Test-SlpResponse (New-Packet 1 '{"version":{}}') | Should -BeFalse }
    It 'rejects non-JSON' { Test-SlpResponse (New-Packet 0 'hello') | Should -BeFalse }
    It 'rejects JSON without version' { Test-SlpResponse (New-Packet 0 '{"players":{}}') | Should -BeFalse }
}

Describe 'Test-Slp' {
    It 'fails fast on a closed port' {
        $l = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0); $l.Start(); $port = $l.LocalEndpoint.Port; $l.Stop()
        Test-Slp $port | Should -BeFalse
    }
    It 'fails within the timeout when the listener never answers (a dead tunnel)' {
        $l = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0); $l.Start()
        try {
            $t = [Diagnostics.Stopwatch]::StartNew()
            Test-Slp $l.LocalEndpoint.Port 1000 | Should -BeFalse
            $t.ElapsedMilliseconds | Should -BeLessThan 3000
        } finally { $l.Stop() }
    }
}

Describe 'Get-WatchdogAction' {
    It '<alive>/<f> -> <want>' -ForEach @(
        @{ alive = $true; f = 0; want = 'keep' },
        @{ alive = $true; f = 1; want = 'keep' },
        @{ alive = $true; f = 2; want = 'restart' },
        @{ alive = $true; f = 5; want = 'restart' },
        @{ alive = $false; f = 0; want = 'restart' }
    ) { Get-WatchdogAction $alive $f | Should -Be $want }
}

Describe 'Remove-LegacyTailcatGate' {
    BeforeEach {
        Mock Stop-ScheduledTask { }
        Mock Unregister-ScheduledTask { }
        Mock Get-CimInstance { }
        Mock Get-Process { }
        Mock Remove-Item { }
    }
    It 'unregisters the TailcatGate task when it exists' {
        Mock Get-ScheduledTask { [pscustomobject]@{ TaskName = 'TailcatGate' } }
        Remove-LegacyTailcatGate
        Should -Invoke Stop-ScheduledTask -Times 1 -ParameterFilter { $TaskName -eq 'TailcatGate' }
        Should -Invoke Unregister-ScheduledTask -Times 1 -ParameterFilter { $TaskName -eq 'TailcatGate' }
    }
    It 'does nothing when there is no legacy task or folder' {
        Mock Get-ScheduledTask { }
        Mock Test-Path { $false }
        Remove-LegacyTailcatGate
        Should -Invoke Unregister-ScheduledTask -Times 0
        Should -Invoke Remove-Item -Times 0
    }
    It 'kills only tailcat processes under the legacy folder' {
        Mock Get-ScheduledTask { }
        Mock Stop-Process { }
        Mock Get-Process {
            [pscustomobject]@{ Id = 1; Path = "$LegacyInstallDir\tailcat.exe" }
            [pscustomobject]@{ Id = 2; Path = "$InstallDir\tailcat.exe" }
        }
        Remove-LegacyTailcatGate
        Should -Invoke Stop-Process -Times 1 -ParameterFilter { $Id -eq 1 }
        Should -Invoke Stop-Process -Times 0 -ParameterFilter { $Id -eq 2 }
    }
    It 'deletes the legacy folder when present' {
        Mock Get-ScheduledTask { }
        Mock Test-Path { $true }
        Remove-LegacyTailcatGate
        Should -Invoke Remove-Item -Times 1 -ParameterFilter { $Path -eq $LegacyInstallDir }
    }
}

Describe 'Join-Tailcat wrapper' {
    It 'forwards -Address to Join-TailCraft' {
        Mock Join-TailCraft { }
        Join-Tailcat -Address 'tcAbC'
        Should -Invoke Join-TailCraft -Times 1 -ParameterFilter { $Address -eq 'tcAbC' }
    }
    It 'forwards -Uninstall -RemoveKey' {
        Mock Join-TailCraft { }
        Join-Tailcat -Uninstall -RemoveKey
        Should -Invoke Join-TailCraft -Times 1 -ParameterFilter { $Uninstall -and $RemoveKey }
    }
}

Describe 'TailCraft install location' {
    It 'uses the TailCraft folder and task name' {
        $InstallDir | Should -BeLike '*\TailCraft'
        $TaskName | Should -Be 'TailCraft'
    }
    It 'points the task action at TailCraft\watchdog.ps1' {
        Mock New-ScheduledTaskAction { $Argument }
        $arg = New-TailCraftTaskAction "$InstallDir\watchdog.ps1" 'tcAbC'
        $arg | Should -BeLike '*\TailCraft\watchdog.ps1*'
        $arg | Should -Not -BeLike '*TailcatGate*'
    }
}

Describe 'Remove-LegacyTailcatGate failures' {
    It 'warns instead of throwing when the folder cannot be deleted' {
        Mock Get-ScheduledTask { }
        Mock Get-CimInstance { }
        Mock Get-Process { }
        Mock Test-Path { $true }
        Mock Remove-Item { throw 'locked' }
        Mock Write-Host { }
        { Remove-LegacyTailcatGate } | Should -Not -Throw
        Should -Invoke Write-Host -ParameterFilter { "$Object" -like '*Could not fully remove*' }
    }
}

Describe 'Join-TailCraft migration' {
    BeforeEach {
        $script:unregistered = @()
        $script:started = @()
        Mock Get-ScheduledTask { if ($TaskName -eq 'TailcatGate') { [pscustomobject]@{ TaskName = 'TailcatGate' } } }
        Mock Stop-ScheduledTask { }
        Mock Unregister-ScheduledTask { $script:unregistered += $TaskName }
        Mock Start-ScheduledTask { $script:started += $TaskName }
        Mock Get-CimInstance { }
        Mock Get-Process { }
        Mock Start-Sleep { }
        Mock Get-NetTCPConnection { }
        Mock Get-TailcatArch { 'amd64' }
        Mock Test-Path { $true }
        Mock Remove-Item { }
        Mock Write-Host { }
        Mock New-Item { }
        Mock Expand-Archive { }
        Mock Set-Content { }
        Mock Set-Clipboard { }
        Mock Get-OrCreateClientKey { 'nodekey:' + ('ab' * 32) }
        Mock Get-FileHash { [pscustomobject]@{ Hash = $Sha256['amd64'].ToUpper() } }
        Mock New-ScheduledTaskAction { }
        Mock New-ScheduledTaskTrigger { }
        Mock New-ScheduledTaskPrincipal { }
        Mock New-ScheduledTaskSettingsSet { }
        # The real cmdlet rejects the null -Action the New-ScheduledTask* mocks return; a loose stub lets the mock bind.
        function Register-ScheduledTask { param($TaskName, $Action, $Trigger, $Principal, $Settings, [switch]$Force) }
        Mock Register-ScheduledTask { }
    }
    It 'keeps the old install and restarts it when the download fails' {
        Mock Invoke-WebRequest { throw 'offline' }
        { Join-TailCraft -Address 'tcAbC' } | Should -Throw
        $script:unregistered | Should -Not -Contain 'TailcatGate'
        Should -Invoke Remove-Item -Times 0 -ParameterFilter { $Path -eq $LegacyInstallDir }
        $script:started | Should -Contain 'TailcatGate'
    }
    It 'removes the old install once the new one works' {
        Mock Invoke-WebRequest { }
        Join-TailCraft -Address 'tcAbC'
        $script:unregistered | Should -Contain 'TailcatGate'
        Should -Invoke Remove-Item -Times 1 -ParameterFilter { $Path -eq $LegacyInstallDir }
        $script:started | Should -Not -Contain 'TailcatGate'
    }
}
