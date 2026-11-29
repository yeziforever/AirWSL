<#
.SYNOPSIS
    Zero-compile USB Wi-Fi + monitor mode launcher for WSL2.
.DESCRIPTION
    Automatically detects a USB Wi-Fi adapter via usbipd-win, attaches it to WSL2,
    fixes the WSL2 root-namespace firmware & zstd decompression issues, reloads the
    in-tree kernel driver, and enables monitor mode via airmon-ng.
.EXAMPLE
    .\wsl-wifi.ps1 start
    .\wsl-wifi.ps1 start -Distro archlinux -BusId 2-1
    .\wsl-wifi.ps1 status
    .\wsl-wifi.ps1 scan
    .\wsl-wifi.ps1 stop
#>

[CmdletBinding()]
param(
    [Parameter(Position = 0)]
    [ValidateSet("start", "stop", "status", "list", "scan")]
    [string]$Action = "status",

    [string]$BusId = "",

    [string]$Distro = "",

    [switch]$NoMonitor,

    [switch]$KeepAttached
)

$ErrorActionPreference = "Stop"

function Write-Info($msg) { Write-Host "[*] $msg" -ForegroundColor Cyan }
function Write-Ok($msg)   { Write-Host "[+] $msg" -ForegroundColor Green }
function Write-Warn($msg) { Write-Host "[!] $msg" -ForegroundColor Yellow }
function Write-Err($msg)  { Write-Host "[-] $msg" -ForegroundColor Red }

function Get-UsbipdPath {
    $cmd = Get-Command usbipd -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    $default = "C:\Program Files\usbipd-win\usbipd.exe"
    if (Test-Path $default) { return $default }
    return $null
}

function Ensure-Usbipd {
    $path = Get-UsbipdPath
    if ($path) { return $path }

    Write-Warn "usbipd-win is not installed."
    $choice = Read-Host "Install usbipd-win via winget now? (Y/n)"
    if ($choice -and $choice.ToLower() -ne "y") {
        throw "usbipd-win is required. Install it from https://github.com/dorssel/usbipd-win"
    }
    winget install --exact --id dorssel.usbipd-win --accept-package-agreements --accept-source-agreements
    $path = Get-UsbipdPath
    if (-not $path) {
        throw "usbipd-win installation did not complete. Please restart PowerShell and try again."
    }
    return $path
}

function Get-UsbipdDevices($usbipd) {
    $lines = & $usbipd list
    $devices = @()
    $inConnected = $false
    foreach ($line in $lines) {
        if ($line -match "^Connected:") { $inConnected = $true; continue }
        if ($line -match "^Persisted:") { $inConnected = $false; continue }
        if (-not $inConnected) { continue }
        if ($line -match "^\s*(\d+-\d+)\s+([0-9a-fA-F]{4}:[0-9a-fA-F]{4})\s+(.+?)\s{2,}(Not shared|Shared|Attached)\s*$") {
            $devices += [PSCustomObject]@{
                BusId  = $matches[1]
                VidPid = $matches[2].ToLower()
                Name   = $matches[3].Trim()
                State  = $matches[4].Trim()
            }
        }
    }
    return $devices
}

function Resolve-WifiDevice($usbipd, $requestedBusId) {
    $devices = Get-UsbipdDevices $usbipd
    if ($devices.Count -eq 0) {
        throw "No USB devices found via usbipd."
    }

    if ($requestedBusId) {
        $match = $devices | Where-Object { $_.BusId -eq $requestedBusId } | Select-Object -First 1
        if (-not $match) {
            throw "No USB device found with BusId '$requestedBusId'. Run '.\wsl-wifi.ps1 list' to see devices."
        }
        return $match
    }

    # Auto-detect common USB Wi-Fi adapters (exclude built-in Intel Bluetooth)
    $wifiPattern = "(?i)(802\.11|wlan|wi-fi|wifi|rtl8|rtw88|mt76|mt79|ar9271|ath9k|ralink|mediatek|atheros|alfa|netis|tp-link|edimax|d-link|realtek.*wireless)"
    $matches = @($devices | Where-Object { $_.Name -match $wifiPattern -and $_.Name -notmatch "(?i)bluetooth" })

    if ($matches.Count -eq 1) {
        return $matches[0]
    }
    elseif ($matches.Count -gt 1) {
        Write-Warn "Multiple USB Wi-Fi adapters detected:"
        $matches | Format-Table BusId, VidPid, Name, State -AutoSize | Out-Host
        throw "Please specify one with -BusId <BUSID>."
    }
    else {
        Write-Warn "Could not auto-detect a USB Wi-Fi adapter. Connected USB devices:"
        $devices | Format-Table BusId, VidPid, Name, State -AutoSize | Out-Host
        throw "Plug in your USB Wi-Fi adapter or specify it manually with -BusId <BUSID>."
    }
}

function Convert-ToWslPath([string]$winPath) {
    $full = (Resolve-Path $winPath).Path
    $drive = $full.Substring(0, 1).ToLower()
    $rest = $full.Substring(2) -replace "\\", "/"
    return "/mnt/$drive$rest"
}

function Invoke-WslLinuxScript([string]$linuxAction, [bool]$noMon = $false) {
    $scriptWinPath = Join-Path $PSScriptRoot "scripts\wsl-wifi-linux.sh"
    if (-not (Test-Path $scriptWinPath)) {
        throw "Missing Linux helper script at $scriptWinPath"
    }

    $wslScript = Convert-ToWslPath $scriptWinPath
    $wslArgs = @()
    if ($Distro) { $wslArgs += @("-d", $Distro) }
    $noMonFlag = if ($noMon) { "1" } else { "0" }
    $runCmd = "sed '1s/^\xef\xbb\xbf//; s/\r`$//' '$wslScript' | bash -s -- $linuxAction $noMonFlag"
    $wslArgs += @("-u", "root", "bash", "-c", $runCmd)

    & wsl.exe @wslArgs
    if ($LASTEXITCODE -ne 0) {
        throw "WSL Linux script exited with code $LASTEXITCODE"
    }
}

$usbipd = Ensure-Usbipd

switch ($Action) {
    "list" {
        $devices = Get-UsbipdDevices $usbipd
        $devices | Format-Table BusId, VidPid, Name, State -AutoSize
    }

    "start" {
        $dev = Resolve-WifiDevice $usbipd $BusId
        Write-Info "Selected USB Wi-Fi adapter: $($dev.Name) [$($dev.VidPid)] on BUSID $($dev.BusId) (State: $($dev.State))"

        if ($dev.State -eq "Not shared") {
            Write-Info "Device is not bound yet. Binding BUSID $($dev.BusId)..."
            & $usbipd bind --busid $dev.BusId
            if ($LASTEXITCODE -ne 0) {
                Write-Err "Binding requires Administrator privileges (one-time per adapter)."
                Write-Host "Run this once in an Administrator PowerShell, then re-run '.\wsl-wifi.ps1 start':" -ForegroundColor Yellow
                Write-Host "    usbipd bind --busid $($dev.BusId)" -ForegroundColor White
                exit 1
            }
            Write-Ok "Bound BUSID $($dev.BusId)."
        }

        # Ensure WSL2 VM is awake before attaching
        Write-Info "Ensuring WSL2 is running..."
        $wakeArgs = @()
        if ($Distro) { $wakeArgs += @("-d", $Distro) }
        $wakeArgs += @("true")
        & wsl.exe @wakeArgs

        if ($dev.State -ne "Attached") {
            Write-Info "Attaching BUSID $($dev.BusId) to WSL2..."
            & $usbipd attach --wsl --busid $dev.BusId
            if ($LASTEXITCODE -ne 0) {
                throw "Failed to attach BUSID $($dev.BusId) to WSL2."
            }
            Write-Ok "Attached BUSID $($dev.BusId) to WSL2."
            Start-Sleep -Seconds 2
        }
        else {
            Write-Ok "BUSID $($dev.BusId) is already attached to WSL2."
        }

        Write-Info "Configuring firmware and wireless interface inside WSL2..."
        Invoke-WslLinuxScript "start" $NoMonitor.IsPresent
        Write-Ok "Done! You can now run '.\wsl-wifi.ps1 scan' or use 'airodump-ng' inside WSL."
    }

    "stop" {
        Write-Info "Stopping monitor mode inside WSL2..."
        Invoke-WslLinuxScript "stop"

        if (-not $KeepAttached) {
            try {
                $dev = Resolve-WifiDevice $usbipd $BusId
                if ($dev.State -eq "Attached") {
                    Write-Info "Detaching BUSID $($dev.BusId) back to Windows..."
                    & $usbipd detach --busid $dev.BusId
                    Write-Ok "Detached BUSID $($dev.BusId)."
                }
            }
            catch {
                Write-Warn "Skipping USB detach: $_"
            }
        }
    }

    "status" {
        Write-Info "Windows USB devices (usbipd):"
        $devices = Get-UsbipdDevices $usbipd
        $devices | Format-Table BusId, VidPid, Name, State -AutoSize | Out-Host

        Write-Info "WSL2 Wireless Status:"
        Invoke-WslLinuxScript "status"
    }

    "scan" {
        $wslArgs = @()
        if ($Distro) { $wslArgs += @("-d", $Distro) }
        $scanCmd = 'IFACE=$(iw dev | awk ''$1=="Interface"{print $2; exit}''); [ -n "$IFACE" ] && exec airodump-ng "$IFACE" || { echo "No Wi-Fi interface found. Run wsl-wifi.ps1 start first."; exit 1; }'
        $wslArgs += @("-u", "root", "bash", "-c", $scanCmd)
        & wsl.exe @wslArgs
    }
}
