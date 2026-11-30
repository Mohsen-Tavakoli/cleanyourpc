<#
.SYNOPSIS
    CleanYourPC v0.4.0 — Read-Only System Audit & Hidden Performance Traps Scanner (Windows 10 & 11).
.DESCRIPTION
    100% offline, zero external dependencies, makes ZERO modifications.
    Inspects system specs, BIOS & GPU driver age, display refresh rates, optional read-only
    nvidia-smi telemetry, OEM power traps, GameDVR, Bing Start Search, HDMI caps, and classic
    Win32 trialware. Optionally writes a sanitized JSON snapshot for `cleanyourpc.py match`
    and `cleanyourpc.py compare`.
#>
param(
    [switch]$SaveSnapshot,
    [string]$OutFile
)

$ErrorActionPreference = 'SilentlyContinue'
$RepoRoot           = Split-Path -Parent $PSScriptRoot
$VersionFile        = Join-Path $RepoRoot 'VERSION'
$CleanYourPCVersion = if (Test-Path $VersionFile) { (Get-Content $VersionFile -Raw).Trim() } else { '0.5.1' }

Write-Host "========================================================================" -ForegroundColor Cyan
Write-Host ("  CleanYourPC v{0} — Read-Only PC Audit & Traps Report (100% Offline)" -f $CleanYourPCVersion) -ForegroundColor Cyan
Write-Host "========================================================================" -ForegroundColor Cyan

# --- 1. OS & Hardware Summary ---
$os   = Get-CimInstance Win32_OperatingSystem
$cs   = Get-CimInstance Win32_ComputerSystem
$cpu  = Get-CimInstance Win32_Processor | Select-Object -First 1
$bios = Get-CimInstance Win32_BIOS | Select-Object -First 1
$cDrv = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='C:'"
$gpus = @(Get-CimInstance Win32_VideoController)

$osCaption = if ($os) { $os.Caption.Trim() } else { "Windows" }
$osBuild   = if ($os) { [int]$os.BuildNumber } else { 0 }
$osTag     = if ($osBuild -ge 22000) { "win11" } else { "win10" }
$totalRam  = if ($cs) { [math]::Round($cs.TotalPhysicalMemory / 1GB, 1) } else { 0 }
$freeRam   = if ($os) { [math]::Round($os.FreePhysicalMemory / 1MB, 2) } else { 0 }
$cFree     = if ($cDrv) { [math]::Round($cDrv.FreeSpace / 1GB, 2) } else { 0 }
$cSize     = if ($cDrv) { [math]::Round($cDrv.Size / 1GB, 1) } else { 0 }
$vendor    = if ($cs) { $cs.Manufacturer.Trim() } else { "Unknown" }
$model     = if ($cs) { $cs.Model.Trim() } else { "Unknown" }

Write-Host ""
Write-Host "--- System Snapshot ---" -ForegroundColor Yellow
Write-Host ("  OS       : {0} (Build {1}, tag={2})" -f $osCaption, $osBuild, $osTag)
Write-Host ("  Hardware : {0} {1}" -f $vendor, $model)
if ($cpu)  { Write-Host ("  CPU      : {0} ({1}C/{2}T)" -f $cpu.Name.Trim(), $cpu.NumberOfCores, $cpu.NumberOfLogicalProcessors) }
if ($bios) {
    $biosDateStr = if ($bios.ReleaseDate) { $bios.ReleaseDate.ToString('yyyy-MM-dd') } else { 'unknown' }
    Write-Host ("  BIOS     : {0} ({1})" -f $bios.SMBIOSBIOSVersion, $biosDateStr)
}
Write-Host ("  RAM      : {0} GB total | {1} GB free right now" -f $totalRam, $freeRam)
Write-Host ("  C: Drive : {0} GB free / {1} GB total" -f $cFree, $cSize)

$gpuRecords = @()
foreach ($g in $gpus) {
    $drvDateStr = if ($g.DriverDate) { $g.DriverDate.ToString('yyyy-MM-dd') } else { 'unknown' }
    $curHz = if ($g.CurrentRefreshRate) { [int]$g.CurrentRefreshRate } else { 0 }
    $maxHz = if ($g.MaxRefreshRate) { [int]$g.MaxRefreshRate } else { 0 }
    $hzLabel = if ($curHz -gt 0 -and $maxHz -gt 0) { " | ${curHz}Hz (max ${maxHz}Hz)" } elseif ($curHz -gt 0) { " | ${curHz}Hz" } else { '' }
    Write-Host ("  GPU      : {0} | Driver {1} ({2}){3}" -f $g.Name, $g.DriverVersion, $drvDateStr, $hzLabel)
    $gpuRecords += [ordered]@{
        name           = $g.Name
        driver_version = $g.DriverVersion
        driver_date    = $drvDateStr
        current_hz     = $curHz
        max_hz         = $maxHz
    }
}

# Optional read-only NVIDIA telemetry (nvidia-smi ships with NVIDIA drivers — zero install)
$nvTelemetry = $null
$nvSmi = Get-Command nvidia-smi.exe -ErrorAction SilentlyContinue
if ($nvSmi) {
    $nvLine = (& $nvSmi.Source --query-gpu=name,temperature.gpu,power.draw,power.limit,clocks_throttle_reasons.sw_thermal_slowdown --format=csv,noheader,nounits 2>$null) | Select-Object -First 1
    if ($nvLine) {
        $parts = @($nvLine -split ',\s*')
        if ($parts.Count -ge 5) {
            $nvTelemetry = [ordered]@{
                name            = $parts[0]
                temp_c          = $parts[1]
                power_draw_w    = $parts[2]
                power_limit_w   = $parts[3]
                thermal_throttl = $parts[4]
            }
            $pwrLabel = if ($parts[3] -and $parts[3] -notmatch 'N/A') { "{0}W / {1}W" -f $parts[2], $parts[3] } else { "{0}W" -f $parts[2] }
            Write-Host ("  NVIDIA   : {0} | Temp: {1} C | Power: {2} | Thermal Throttle: {3}" -f $parts[0], $parts[1], $pwrLabel, $parts[4]) -ForegroundColor DarkGray
        }
    }
}

# --- 2. Inventory Counts ---
$appxAll = @(Get-AppxPackage | Where-Object { -not $_.IsFramework -and $_.SignatureKind -ne 'System' })
$servicesAll = @(Get-CimInstance Win32_Service)
if ($servicesAll.Count -eq 0) {
    $servicesAll = @(Get-Service | ForEach-Object {
        [PSCustomObject]@{
            Name        = $_.Name
            DisplayName = $_.DisplayName
            State       = $_.Status.ToString()
            StartMode   = $_.StartType.ToString()
        }
    })
}
$runningSvcCount = @($servicesAll | Where-Object { $_.State -eq 'Running' }).Count

$telemetryTaskNames = @(
    'Microsoft Compatibility Appraiser',
    'ProgramDataUpdater',
    'Consolidator',
    'UsbCeip'
)
$tasksAll = @(Get-ScheduledTask | Where-Object {
    $_.TaskPath -notlike '\Microsoft\Windows\*' -or
    $_.TaskName -like 'OneDrive*' -or
    $_.TaskName -like 'RunPlatformExperienceHelper*' -or
    ($telemetryTaskNames -contains $_.TaskName)
})

$startupEntries = @()
$runPaths = @(
    @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'; Scope = 'HKCU' },
    @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run'; Scope = 'HKLM' },
    @{ Path = 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'; Scope = 'HKLM32' }
)
foreach ($rp in $runPaths) {
    if (Test-Path $rp.Path) {
        $item = Get-Item $rp.Path
        foreach ($valName in $item.GetValueNames()) {
            if ([string]::IsNullOrWhiteSpace($valName)) { continue }
            $startupEntries += [PSCustomObject]@{
                Name  = $valName
                Scope = $rp.Scope
                Path  = $rp.Path
            }
        }
    }
}

Write-Host ("  Counts   : {0} running services | {1} non-framework Store apps | {2} Run startup entries" -f $runningSvcCount, $appxAll.Count, $startupEntries.Count)

# --- 3. Hidden Performance Traps Check (Read-Only) ---
Write-Host ""
Write-Host "--- Hidden Performance Traps Check (Read-Only) ---" -ForegroundColor Yellow
$traps = @()
$now = Get-Date

# 3a. Power Plan: AC PCIe ASPM & AC Min Processor State
$activeLine = powercfg /getactivescheme 2>$null
if ($activeLine -match '([0-9a-fA-F-]{36})') {
    $activeGuid = $matches[1]
    $planName = ($activeLine -replace '.*\((.+)\).*', '$1').Trim()
    Write-Host ("  Active Power Plan: {0} ({1})" -f $planName, $activeGuid) -ForegroundColor DarkGray

    $aspmOut = (powercfg /query $activeGuid SUB_PCIEXPRESS ASPM 2>$null) -join "`n"
    if ($aspmOut -match 'Current AC Power Setting Index:\s*0x([0-9a-fA-F]+)') {
        $aspmAc = [Convert]::ToInt32($matches[1], 16)
        if ($aspmAc -gt 0) {
            $traps += "AC PCIe Link State Power Management (ASPM) is enabled (index=$aspmAc). OEM plans sometimes force Max Power Savings while plugged in, hurting GPU/NVMe latency."
        }
    }

    $minCpuOut = (powercfg /query $activeGuid SUB_PROCESSOR PROCTHROTTLEMIN 2>$null) -join "`n"
    if ($minCpuOut -match 'Current AC Power Setting Index:\s*0x([0-9a-fA-F]+)') {
        $minCpuAc = [Convert]::ToInt32($matches[1], 16)
        if ($minCpuAc -gt 20) {
            $traps += "AC Minimum Processor State is locked at ${minCpuAc}%. Lowering AC Min CPU to 5% keeps idle temps and fan noise lower without reducing peak boost."
        }
    }
}

# 3b. BIOS Age Check (> 2 years old)
if ($bios -and $bios.ReleaseDate -and ($bios.ReleaseDate -lt $now.AddYears(-2))) {
    $traps += ("BIOS version {0} is from {1} (>2 years old). Check your PC/motherboard vendor's official support page for newer firmware stability and security updates." -f $bios.SMBIOSBIOSVersion, $bios.ReleaseDate.ToString('yyyy-MM-dd'))
}

# 3c. GPU Driver Age (> 18 months) & Refresh Rate Mismatch Check
$isHybridGpu = ($gpus.Count -ge 2)
foreach ($g in $gpus) {
    if ($g.DriverDate -and ($g.DriverDate -lt $now.AddMonths(-18))) {
        $extraTip = if ($isHybridGpu -and ($g.Name -match 'Radeon|Intel')) { " (Tip: select 'Driver Only' for a secondary iGPU to avoid extra overlay bloat.)" } else { "" }
        $traps += ("GPU driver for '{0}' is from {1} (>18 months old).{2}" -f $g.Name, $g.DriverDate.ToString('yyyy-MM-dd'), $extraTip)
    }
    if ($g.CurrentRefreshRate -and $g.MaxRefreshRate -and ([int]$g.MaxRefreshRate -gt [int]$g.CurrentRefreshRate) -and ([int]$g.CurrentRefreshRate -le 60)) {
        $traps += ("Display on '{0}' is running at {1}Hz, below its reported {2}Hz max. Check Settings -> System -> Display -> Advanced display." -f $g.Name, $g.CurrentRefreshRate, $g.MaxRefreshRate)
    }
}

# 3d. GameDVR & Bing Search
$gdvr = (Get-ItemProperty 'HKCU:\System\GameConfigStore' -Name GameDVR_Enabled).GameDVR_Enabled
if ($gdvr -eq 1) {
    $traps += "Xbox GameDVR background capture is ON (GameDVR_Enabled=1). Disabling it avoids unnecessary GPU encoder overhead in games."
}
$bingSearch = (Get-ItemProperty 'HKCU:\Software\Policies\Microsoft\Windows\Explorer' -Name DisableSearchBoxSuggestions).DisableSearchBoxSuggestions
if ($bingSearch -ne 1) {
    $traps += "Start Menu Bing web search suggestions are enabled. Turning them off makes Start Menu search instant and private."
}

# 3e. External high-res display over HDMI check
$monitors = @(Get-CimInstance -Namespace root\wmi -ClassName WmiMonitorConnectionParams)
foreach ($m in $monitors) {
    if ($m.VideoOutputTechnology -eq 5) {
        $monCode = if ($m.InstanceName -match 'DISPLAY\\([^\\]+)\\') { $matches[1] } else { 'External Display' }
        $traps += "External monitor detected over HDMI ($monCode). If your monitor supports 120Hz-240Hz or G-Sync/FreeSync at 1440p/Ultrawide/4K, check whether a DisplayPort 1.4 / Mini-DP cable unlocks a higher refresh rate."
    }
}

# 3f. Read-Only Classic Win32 OEM Trialware Check
$win32Trialware = @()
$trialPatterns = @('*McAfee*', '*ExpressVPN*', '*WildTangent*', '*CyberLink*', '*Dropbox Promotion*', '*Booking.com*')
$uninstallPaths = @(
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
    'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
    'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*'
)
foreach ($up in $uninstallPaths) {
    Get-ItemProperty -Path $up -ErrorAction SilentlyContinue | ForEach-Object {
        $dn = $_.DisplayName
        if ($dn) {
            foreach ($tp in $trialPatterns) {
                if ($dn -like $tp) {
                    if ($win32Trialware -notcontains $dn) { $win32Trialware += $dn }
                    break
                }
            }
        }
    }
}
foreach ($wt in $win32Trialware) {
    $traps += "Classic Win32 trial/promo program detected: '$wt'. Review in Settings -> Installed apps if you do not actively use or pay for it."
}

if ($traps.Count -eq 0) {
    Write-Host "  [OK] No common OEM power/driver/capture/display traps detected!" -ForegroundColor Green
} else {
    foreach ($t in $traps) {
        Write-Host ("  [TIP] {0}" -f $t) -ForegroundColor Yellow
    }
}

# --- 4. Optional Sanitized JSON Snapshot ---
if ($SaveSnapshot -or $OutFile) {
    if (-not $OutFile) {
        $snapDir = Join-Path $RepoRoot 'snapshots'
        try {
            New-Item -ItemType Directory -Path $snapDir -Force -ErrorAction Stop | Out-Null
            $probe = Join-Path $snapDir ".write-test-$PID"
            [System.IO.File]::WriteAllText($probe, '')
            Remove-Item -LiteralPath $probe -Force -ErrorAction SilentlyContinue
        } catch {
            $snapDir = Join-Path (Join-Path $env:LOCALAPPDATA 'CleanYourPC') 'snapshots'
            New-Item -ItemType Directory -Path $snapDir -Force | Out-Null
        }
        $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
        $OutFile = Join-Path $snapDir "snapshot-$stamp.json"
    } else {
        $parentDir = Split-Path -Parent $OutFile
        if ($parentDir) { New-Item -ItemType Directory -Path $parentDir -Force | Out-Null }
    }

    $snapshot = [ordered]@{
        schema_version  = 2
        captured_at     = (Get-Date -Format 'o')
        os              = [ordered]@{
            caption = $osCaption
            build   = $osBuild
            tag     = $osTag
        }
        hardware        = [ordered]@{
            vendor = $vendor
            model  = $model
            ram_gb = $totalRam
            gpus   = @($gpuRecords)
        }
        metrics         = [ordered]@{
            ram_total_gb     = $totalRam
            ram_free_gb      = $freeRam
            c_free_gb        = $cFree
            c_total_gb       = $cSize
            running_services = $runningSvcCount
            appx_count       = $appxAll.Count
            startup_count    = $startupEntries.Count
        }
        nvidia_smi      = $nvTelemetry
        appx            = @($appxAll | ForEach-Object { $_.Name } | Sort-Object -Unique)
        services        = @($servicesAll | ForEach-Object {
            [ordered]@{
                name         = $_.Name
                display_name = $_.DisplayName
                start_mode   = $_.StartMode
                state        = $_.State
            }
        } | Sort-Object { $_.name })
        tasks           = @($tasksAll | ForEach-Object {
            [ordered]@{
                name  = $_.TaskName
                path  = $_.TaskPath
                state = $_.State.ToString()
            }
        } | Sort-Object { $_.name })
        startup         = @($startupEntries | ForEach-Object {
            [ordered]@{
                name  = $_.Name
                scope = $_.Scope
            }
        } | Sort-Object { $_.name })
        win32_trialware = @($win32Trialware | Sort-Object -Unique)
        traps           = @($traps)
    }

    $json = $snapshot | ConvertTo-Json -Depth 6
    [System.IO.File]::WriteAllText($OutFile, $json, (New-Object System.Text.UTF8Encoding($false)))
    Write-Host ""
    Write-Host ("  [SAVED] Sanitized offline snapshot written to: {0}" -f $OutFile) -ForegroundColor Green
    Write-Host "          (Contains no username, IP, MAC, or serial numbers.)" -ForegroundColor DarkGray
}
