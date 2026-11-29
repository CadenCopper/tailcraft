# TailCraft friend installer. Run via the invite line:
#   irm '<this script url>' | iex; Join-TailCraft -Address '<address>'
# (Join-Tailcat is kept as a wrapper so older invites still work.)
# This file only DEFINES functions; nothing runs until Join-TailCraft is called.
#
# tailcat CLI facts (checked against Homebrew tailcat v0.7.0 and source @ e00cdde6ff78):
#  - `tailcat genkey --list` prints one saved key NAME per line (no extension, no header);
#    nothing is printed when there are none.
#  - `tailcat genkey --client --key=client-default` writes <config>/tailcat/keys/client-default.private.json,
#    prints "# wrote file to <path>" then a line `nodekey:<64 hex>` (the public key). If the key
#    exists it refuses (exit 1) unless --force; we never pass --force.
#  - `tailcat printpub` prints `nodekey:<64 hex>` for client-default. With no client-default it prints
#    a throwaway ephemeral key instead, so we only call it after `genkey --list` shows client-default.
#  - Client modes (incl. `forward` and `printpub`) load "client-default" automatically, so we pass no --key.
#    (--key is a global flag: `tailcat --key=<file> <subcommand>`.)
#  - <config> is os.UserConfigDir: %AppData% on Windows, so keys live in %AppData%\tailcat\keys.
#  - <address> is a tailcat short address (tc...) or a DNS name with a tailcat= TXT record.
#  - A forward meows to the server once per process; after a server restart the server forgets it and
#    the old process never recovers. So the logon task runs watchdog.ps1, which restarts the forward
#    when a Minecraft status ping through it stops answering.
#
# Compatible with Windows PowerShell 5.1 (no ??, ternary or &&). ASCII only.

$TailcatVersion = '0.7.0'
$Sha256 = @{
    amd64 = 'f04cac07e3bf6c700b0b543df0d3315a3b312cd5a05ee76714e1cc848e9b2dff'
    arm64 = '1c2d081375ade2365402f9fcf611e89dbb2c5c5ee06936aaff2b205dbe427578'
}
$InstallDir = "$env:LOCALAPPDATA\TailCraft"
$TaskName   = 'TailCraft'
# The pre-rename install. Its key lives in %AppData%\tailcat\keys (tailcat's own), so it is never touched here.
$LegacyInstallDir = "$env:LOCALAPPDATA\TailcatGate"
$LegacyTaskName   = 'TailcatGate'
$LocalPort  = 25565

# Same rule as the plugin's InviteBuilder.isSafeAddress. No leading '-' so it can never be read as a flag.
function Test-TailcatAddress([string]$a) { return ($a -cmatch '\A[A-Za-z0-9._:][A-Za-z0-9._:-]*\z') }

# $wow64Architecture is PROCESSOR_ARCHITEW6432: set when 32-bit PowerShell runs on 64-bit Windows.
function Get-TailcatArch([string]$processorArchitecture, [string]$wow64Architecture) {
    if ($wow64Architecture) { $processorArchitecture = $wow64Architecture }
    switch ($processorArchitecture) {
        'AMD64' { return 'amd64' }
        'ARM64' { return 'arm64' }
        default { throw "Unsupported CPU architecture: $processorArchitecture" }
    }
}

# Wrapper so tests can mock the native call. Returns stdout+stderr lines as strings.
function Invoke-Tailcat {
    param([string]$Exe)
    $old = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    try { & $Exe @args 2>&1 | ForEach-Object { "$_" } } finally { $ErrorActionPreference = $old }
}

function Test-ClientKeyExists([string]$exe) {
    return (@(Invoke-Tailcat $exe genkey --list | ForEach-Object { $_.Trim() }) -contains 'client-default')
}

# Returns the client public key (nodekey:...). NEVER regenerates an existing client-default:
# the owner's approval is tied to that key.
function Get-OrCreateClientKey([string]$exe) {
    if (Test-ClientKeyExists $exe) {
        $out = Invoke-Tailcat $exe printpub
    } else {
        $out = Invoke-Tailcat $exe genkey --client --key=client-default
    }
    $pub = @($out | Where-Object { $_ -match '^nodekey:[0-9a-f]{64}$' })[0]
    if ($pub -notmatch '^nodekey:[0-9a-f]{64}$') { throw 'Could not read the client public key.' }
    return $pub
}

# Returns $true only if client-default is gone afterwards.
function Remove-ClientKey([string]$exe) {
    Invoke-Tailcat $exe genkey --delete --key=client-default | Out-Null
    return (-not (Test-ClientKeyExists $exe))
}

# Stops the task, its watchdog and any forward it left behind.
function Stop-TailCraft([string]$exe) {
    if (Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue) {
        Stop-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
    }
    # Stopping the task may not reach the watchdog's own process; never leave one running.
    Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue |
        Where-Object { $_.CommandLine -like "*$InstallDir\watchdog.ps1*" } |
        ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
    Get-Process tailcat -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $exe } | Stop-Process -Force
}

# Stops the old TailcatGate task, watchdog and forward (frees the port) but keeps them installed.
function Stop-LegacyTailcatGate {
    if (Get-ScheduledTask -TaskName $LegacyTaskName -ErrorAction SilentlyContinue) {
        Stop-ScheduledTask -TaskName $LegacyTaskName -ErrorAction SilentlyContinue
    }
    Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue |
        Where-Object { $_.CommandLine -like "*$LegacyInstallDir\watchdog.ps1*" } |
        ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
    $old = @(Get-Process tailcat -ErrorAction SilentlyContinue |
        Where-Object { $_.Path -and $_.Path.StartsWith("$LegacyInstallDir\", [StringComparison]::OrdinalIgnoreCase) })
    $old | ForEach-Object { Stop-Process -Id $_.Id -Force -ErrorAction SilentlyContinue }
    # Stop-Process returns before the process is gone; wait so the folder is not locked.
    $old | ForEach-Object { Wait-Process -Id $_.Id -Timeout 5 -ErrorAction SilentlyContinue }
}

# Removes the old TailcatGate task, its forward and its folder. Safe to run when none exist.
# Never throws: by the time this runs the new install already works.
function Remove-LegacyTailcatGate {
    Stop-LegacyTailcatGate
    try {
        if (Get-ScheduledTask -TaskName $LegacyTaskName -ErrorAction SilentlyContinue) {
            Unregister-ScheduledTask -TaskName $LegacyTaskName -Confirm:$false
        }
        if (Test-Path $LegacyInstallDir) { Remove-Item -Recurse -Force $LegacyInstallDir }
    } catch {
        Write-Host "Could not fully remove the old TailcatGate install ($_). TailCraft is installed; you can delete $LegacyInstallDir yourself."
    }
}

function New-TailCraftTaskAction([string]$watchdog, [string]$Address) {
    return New-ScheduledTaskAction -Execute 'conhost.exe' -Argument "--headless powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$watchdog`" -Address $Address"
}

# Old invites say Join-Tailcat; keep them working.
function Join-Tailcat { Join-TailCraft @args }

function Join-TailCraft {
    [CmdletBinding(DefaultParameterSetName = 'Install')]
    param(
        [Parameter(Mandatory, ParameterSetName = 'Install')][string]$Address,
        [Parameter(Mandatory, ParameterSetName = 'Uninstall')][switch]$Uninstall,
        [Parameter(ParameterSetName = 'Uninstall')][switch]$RemoveKey
    )
    $ErrorActionPreference = 'Stop'
    $ProgressPreference = 'SilentlyContinue'  # the progress bar makes Invoke-WebRequest very slow on 5.1
    $exe = Join-Path $InstallDir 'tailcat.exe'

    if ($Uninstall) {
        Stop-TailCraft $exe
        if (Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue) {
            Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false
        }
        $keyExe = @($exe, (Join-Path $LegacyInstallDir 'tailcat.exe')) | Where-Object { Test-Path $_ } | Select-Object -First 1
        if ($RemoveKey) {
            if ($keyExe -and (Remove-ClientKey $keyExe)) { Write-Host 'Your tailcat key was deleted.' }
            else { Write-Host "Could not delete your tailcat key. It is still in $env:APPDATA\tailcat\keys." }
        }
        Remove-LegacyTailcatGate
        if (Test-Path $InstallDir) { Remove-Item -Recurse -Force $InstallDir }
        Write-Host 'TailCraft removed.'
        return
    }

    # 1. Validate.
    if (-not (Test-TailcatAddress $Address)) {
        Write-Host "That address has characters that are not allowed. Ask the server owner for a new invite."
        return
    }

    # 2. Port check. Stop our own task first so it does not count as a conflict.
    $hadTask = [bool](Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue)
    Stop-TailCraft $exe
    # The old forward holds the port, so stop it before the port check. It is only removed once the
    # new install works, so a failed install does not leave a migrating friend with nothing.
    $hadLegacy = [bool](Get-ScheduledTask -TaskName $LegacyTaskName -ErrorAction SilentlyContinue)
    Stop-LegacyTailcatGate
    $installed = $false
    try {
        Start-Sleep -Seconds 1
        if (Get-NetTCPConnection -LocalPort $LocalPort -State Listen -ErrorAction SilentlyContinue) {
            Write-Host "Something else is already using port $LocalPort on this PC (a Minecraft server?). Close it and run this again."
            return
        }

        # 3. Download and verify.
        $arch = Get-TailcatArch $env:PROCESSOR_ARCHITECTURE $env:PROCESSOR_ARCHITEW6432
        $url = "https://github.com/tailscale/tailcat/releases/download/v$TailcatVersion/tailcat_${TailcatVersion}_windows_$arch.zip"
        $zip = Join-Path ([IO.Path]::GetTempPath()) "tailcat-$TailcatVersion-$arch.zip"
        Invoke-WebRequest -Uri $url -OutFile $zip -UseBasicParsing
        if ((Get-FileHash $zip -Algorithm SHA256).Hash.ToLower() -ne $Sha256[$arch]) {
            Remove-Item -Force $zip
            throw 'Downloaded tailcat does not match the expected checksum. Nothing was installed.'
        }

        # 4. Extract, and write the watchdog next to tailcat.exe.
        New-Item -ItemType Directory -Force $InstallDir | Out-Null
        Expand-Archive -Path $zip -DestinationPath $InstallDir -Force
        Remove-Item -Force $zip
        $watchdog = Join-Path $InstallDir 'watchdog.ps1'
        Set-Content -Path $watchdog -Value $WatchdogPs1 -Encoding ASCII

        # 5. Key.
        $pub = Get-OrCreateClientKey $exe

        # 6. Scheduled task: per user, at logon, no admin. Runs the watchdog, which runs the forward.
        $action = New-TailCraftTaskAction $watchdog $Address
        $trigger = New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"
        $principal = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" -LogonType Interactive -RunLevel Limited
        $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero) -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1)
        Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Force | Out-Null
        Start-ScheduledTask -TaskName $TaskName
        $installed = $true
        Remove-LegacyTailcatGate
    } finally {
        # Do not leave a friend who had a working setup with nothing running.
        if ($hadTask -and -not $installed) {
            try { Start-ScheduledTask -TaskName $TaskName } catch { Write-Host "Could not restart the old TailCraft task: $_" }
        }
        if ($hadLegacy -and -not $installed -and (Get-ScheduledTask -TaskName $LegacyTaskName -ErrorAction SilentlyContinue)) {
            Write-Host 'The TailCraft install did not finish, so your old TailcatGate setup was started again. Run this again to retry.'
            try { Start-ScheduledTask -TaskName $LegacyTaskName } catch { Write-Host "Could not restart the old TailcatGate task: $_" }
        }
    }

    # 7. Hand over the key.
    Write-Host "Your key: $pub"
    Set-Clipboard -Value $pub
    Write-Host 'Your key is on the clipboard. Send it to the server owner.'
    Write-Host 'In Minecraft: Multiplayer > Add Server > Server Address: localhost'
}

# Written to $InstallDir\watchdog.ps1 by Join-TailCraft. Without -Address it only defines its functions (tests).
$WatchdogPs1 = @'
# TailCraft watchdog: runs `tailcat forward` and restarts it when a Minecraft status ping
# through it stops answering (the server forgets old clients when it restarts).
param(
    [string]$Address,
    [string]$TailcatPath = "$PSScriptRoot\tailcat.exe",
    [string]$KeyPath,
    [int]$IntervalSeconds = 30,
    [int]$Port = 25565
)

function ConvertTo-VarInt([long]$n) {
    $out = New-Object System.Collections.Generic.List[byte]
    do {
        $b = $n -band 0x7F; $n = $n -shr 7
        if ($n) { $b = $b -bor 0x80 }
        $out.Add([byte]$b)
    } while ($n)
    return , $out.ToArray()
}

# Returns @(value, nextIndex), or $null if the buffer ends first.
function Read-VarInt([byte[]]$b, [int]$i) {
    [long]$n = 0; $shift = 0
    while ($i -lt $b.Length -and $shift -le 28) {
        $x = $b[$i]; $i++
        $n = $n -bor ([long]($x -band 0x7F) -shl $shift)
        if (-not ($x -band 0x80)) { return @($n, $i) }
        $shift += 7
    }
    return $null
}

# Handshake (protocol -1, next state 1 = status) followed by a status request.
function Get-SlpRequest([int]$Port) {
    $h = [Text.Encoding]::ASCII.GetBytes('127.0.0.1')
    $body = [byte[]](@(0) + (ConvertTo-VarInt 4294967295) + (ConvertTo-VarInt $h.Length) + $h + @((($Port -shr 8) -band 0xFF), ($Port -band 0xFF), 1))
    return , [byte[]]((ConvertTo-VarInt $body.Length) + $body + @(1, 0))
}

# True if $Bytes holds a complete status response: packet id 0 and a JSON string with a version.
function Test-SlpResponse([byte[]]$Bytes) {
    $len = Read-VarInt $Bytes 0
    if (-not $len) { return $false }
    $end = $len[1] + $len[0]
    if ($len[0] -lt 2 -or $Bytes.Length -lt $end -or $Bytes[$len[1]] -ne 0) { return $false }
    $s = Read-VarInt $Bytes ($len[1] + 1)
    if (-not $s -or ($s[1] + $s[0]) -ne $end) { return $false }
    try { $j = [Text.Encoding]::UTF8.GetString($Bytes, $s[1], $s[0]) | ConvertFrom-Json } catch { return $false }
    return [bool]$j.version
}

# A plain TCP connect always succeeds (the listener is local), so ask Minecraft for its status.
function Test-Slp([int]$Port, [int]$TimeoutMs = 5000) {
    $client = New-Object Net.Sockets.TcpClient
    try {
        $deadline = [DateTime]::UtcNow.AddMilliseconds($TimeoutMs)
        if (-not $client.ConnectAsync('127.0.0.1', $Port).Wait($TimeoutMs)) { return $false }
        $stream = $client.GetStream()
        $req = Get-SlpRequest $Port
        $stream.Write($req, 0, $req.Length)
        $buf = New-Object byte[] 65536
        $got = New-Object IO.MemoryStream
        while ([DateTime]::UtcNow -lt $deadline) {
            $stream.ReadTimeout = [Math]::Max(1, [int]($deadline - [DateTime]::UtcNow).TotalMilliseconds)
            $n = $stream.Read($buf, 0, $buf.Length)
            if ($n -le 0) { return $false }
            $got.Write($buf, 0, $n)
            if (Test-SlpResponse $got.ToArray()) { return $true }
        }
        return $false
    } catch { return $false } finally { $client.Close() }
}

function Get-WatchdogAction([bool]$ForwardAlive, [int]$Failures) {
    if (-not $ForwardAlive -or $Failures -ge 2) { return 'restart' }
    return 'keep'
}

if (-not $Address) { return }

$fwdArgs = @()
if ($KeyPath) { $fwdArgs += "--key=$KeyPath" }  # shortcut: unquoted, for testing only; a path with spaces breaks
$fwdArgs += @('forward', $Address, "$Port")
# A forward orphaned by a killed watchdog would hold the port: never run two.
Get-Process tailcat -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $TailcatPath } | Stop-Process -Force
$proc = $null
$failures = 0
try {
    while ($true) {
        $alive = [bool]($proc -and -not $proc.HasExited)
        if ($alive) {
            if (Test-Slp $Port) { $failures = 0 } else { $failures++ }
        }
        if ((Get-WatchdogAction $alive $failures) -eq 'restart') {
            if ($alive) { Stop-Process -Id $proc.Id -Force; $proc.WaitForExit() }
            Write-Host "$(Get-Date -Format s) starting tailcat forward (was running: $alive, failed pings: $failures)"
            $proc = Start-Process -FilePath $TailcatPath -ArgumentList $fwdArgs -NoNewWindow -PassThru
            $failures = 0
        }
        Start-Sleep -Seconds $IntervalSeconds
    }
} finally {
    if ($proc -and -not $proc.HasExited) { Stop-Process -Id $proc.Id -Force }
}
'@
