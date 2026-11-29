# TailCraft setup for Windows: lets you join a friend's Minecraft server.
#
# What it does when you run Join-TailCraft -Address '<address>':
#   1. Checks that port 25565 on this PC is free.
#   2. Downloads tailcat, Tailscale's open-source tunnel program, from github.com/tailscale/tailcat,
#      and checks its SHA-256 fingerprint against the one written below ($Sha256).
#   3. Puts it in %LOCALAPPDATA%\TailCraft, with watchdog.ps1, which restarts the tunnel if it stops working.
#   4. Makes your key (or reuses it) and shows the public half for you to send to the server owner.
#   5. Adds a scheduled task named TailCraft that starts the tunnel when you log in.
# It needs no admin rights and changes nothing outside your own user account.
# Join-TailCraft -Uninstall removes all of it again. Nothing runs until you call Join-TailCraft.
# A plain-language guide: https://github.com/CadenCopper/tailcraft/blob/main/docs/FRIENDS.md
#
# Compatible with Windows PowerShell 5.1 (no ??, ternary or &&). ASCII only.

$TailcatVersion = '0.8.0'
$Sha256 = @{
    amd64 = '55d8c33f474fb2ecac31bc433ab9d713844e2bf80605737b1de9448ada747243'
    arm64 = '1bb88a250ba02a12b4d07cdd372cb8465991ef7dc85f2af1b5b3f649956344eb'
}
$InstallDir = "$env:LOCALAPPDATA\TailCraft"
$TaskName   = 'TailCraft'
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

function New-TailCraftTaskAction([string]$watchdog, [string]$Address) {
    return New-ScheduledTaskAction -Execute 'conhost.exe' -Argument "--headless powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$watchdog`" -Address $Address"
}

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
        if ($RemoveKey) {
            if ((Test-Path $exe) -and (Remove-ClientKey $exe)) { Write-Host 'Your tailcat key was deleted.' }
            else { Write-Host "Could not delete your tailcat key. It is still in $env:APPDATA\tailcat\keys." }
        }
        if (Test-Path $InstallDir) { Remove-Item -Recurse -Force $InstallDir }
        Write-Host "TailCraft removed: the tunnel is stopped, the '$TaskName' scheduled task is deleted, and so is $InstallDir."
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
    $installed = $false
    Write-Host ''
    Write-Host "Setting up TailCraft for the server at $Address"
    Write-Host 'No admin rights are used. Nothing outside your own user account is changed.'
    Write-Host ''
    try {
        Start-Sleep -Seconds 1
        Write-Host "[1/5] Checking that port $LocalPort on this PC is free for the tunnel..."
        if (Get-NetTCPConnection -LocalPort $LocalPort -State Listen -ErrorAction SilentlyContinue) {
            Write-Host "      Something else is already using port $LocalPort (often a Minecraft server on this PC). Close it and run the same line again."
            return
        }
        Write-Host '      OK.'

        # 3. Download and verify.
        $arch = Get-TailcatArch $env:PROCESSOR_ARCHITECTURE $env:PROCESSOR_ARCHITEW6432
        $url = "https://github.com/tailscale/tailcat/releases/download/v$TailcatVersion/tailcat_${TailcatVersion}_windows_$arch.zip"
        $zip = Join-Path ([IO.Path]::GetTempPath()) "tailcat-$TailcatVersion-$arch.zip"
        Write-Host "[2/5] Downloading tailcat $TailcatVersion, the open-source tunnel program from Tailscale:"
        Write-Host "      $url"
        Invoke-WebRequest -Uri $url -OutFile $zip -UseBasicParsing
        if ((Get-FileHash $zip -Algorithm SHA256).Hash.ToLower() -ne $Sha256[$arch]) {
            Remove-Item -Force $zip
            throw 'The downloaded tailcat does not match the fingerprint built into this script, so it was deleted and nothing was installed. Try again later, or ask the server owner.'
        }
        Write-Host '      OK: its SHA-256 fingerprint matches the one built into this script.'

        # 4. Extract, and write the watchdog next to tailcat.exe.
        Write-Host "[3/5] Putting tailcat and a small restart helper (watchdog.ps1) in $InstallDir"
        New-Item -ItemType Directory -Force $InstallDir | Out-Null
        Expand-Archive -Path $zip -DestinationPath $InstallDir -Force
        Remove-Item -Force $zip
        $watchdog = Join-Path $InstallDir 'watchdog.ps1'
        Set-Content -Path $watchdog -Value $WatchdogPs1 -Encoding ASCII

        # 5. Key.
        Write-Host '[4/5] Getting your key. Its private half stays on this PC; you only send the public half.'
        $pub = Get-OrCreateClientKey $exe

        # 6. Scheduled task: per user, at logon, no admin. Runs the watchdog, which runs the forward.
        Write-Host "[5/5] Starting the tunnel in the background: a scheduled task named '$TaskName' that runs when you log in, with no window."
        $action = New-TailCraftTaskAction $watchdog $Address
        $trigger = New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"
        $principal = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" -LogonType Interactive -RunLevel Limited
        $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero) -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1)
        Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Force | Out-Null
        Start-ScheduledTask -TaskName $TaskName
        $installed = $true
    } finally {
        # Do not leave a friend who had a working setup with nothing running.
        if ($hadTask -and -not $installed) {
            try { Start-ScheduledTask -TaskName $TaskName } catch { Write-Host "Could not restart the old TailCraft task: $_" }
        }
    }

    # 7. Hand over the key.
    Set-Clipboard -Value $pub
    Write-Host ''
    Write-Host 'Done. Your key (also copied to your clipboard):'
    Write-Host "Your key: $pub"
    Write-Host ''
    Write-Host 'Next:'
    Write-Host '  1. Send that key to the server owner. It is safe to share.'
    Write-Host '  2. In Minecraft: Multiplayer > Add Server > Server Address: localhost'
    Write-Host '  3. Join once the owner says you are added. The first time can take up to 90 seconds.'
    Write-Host "To remove TailCraft later, paste the same line again with -Address '...' replaced by -Uninstall."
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
