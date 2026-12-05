<#
.SYNOPSIS
    CleanYourPC — Read-Only System Audit, Hardware Wear, Driver Health, Security Hygiene & Traps Scanner (Win 10 & 11).
.DESCRIPTION
    100% offline, zero external dependencies, makes ZERO modifications.
    Inspects:
      - System specs, Modern Standby (S0ix) status, BIOS & GPU/Wi-Fi/BT/Chipset/LAN/Storage driver health
      - SSD/NVMe SMART health & laptop Battery Health (with explicit non-admin fallback)
      - Offline GPU AV1 hardware-decode advisory (for smooth YouTube 1080p60/4K VP9 playback)
      - Task Manager Top 5 RAM/CPU summary & read-only Security Hygiene anomaly check
      - USB power-dropout traps, orphaned OEM NDIS filters, 72h/7d Wi-Fi crash/recovery events
      - OEM power traps, low C: drive free space, StartupApproved\Run status, GameDVR, Bing search,
        HDMI refresh caps, and classic Win32 trialware.
    Optionally writes a sanitized JSON snapshot (-SaveSnapshot / -OutFile) or emits JSON directly (-Json).
#>
param(
    [switch]$SaveSnapshot,
    [string]$OutFile,
    [switch]$Json
)

$ErrorActionPreference = 'Continue'
. (Join-Path $PSScriptRoot 'lib\common.ps1')
. (Join-Path $PSScriptRoot 'lib\audit-checks.ps1')

$RepoRoot           = Get-CleanYourPCRepoRoot
$CleanYourPCVersion = Get-CleanYourPCVersion
$isAdmin            = Test-IsAdministrator
$now                = Get-Date
$quietUi            = [bool]$Json
$auditWarnings      = @()

function Write-AuditLine {
    param([string]$Text = '', [string]$Color = '')
    if ($quietUi) { return }
    if ($Color) { Write-Host $Text -ForegroundColor $Color } else { Write-Host $Text }
}

Write-AuditLine "========================================================================" 'Cyan'
Write-AuditLine ("  CleanYourPC v{0} — Read-Only PC Audit & Health Report (100% Offline)" -f $CleanYourPCVersion) 'Cyan'
Write-AuditLine "========================================================================" 'Cyan'

# --- 1. OS & Hardware Summary ---
$os = $null; $cs = $null; $cpu = $null; $bios = $null; $cDrv = $null; $gpus = @()
try { $os   = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop } catch { $auditWarnings += "Win32_OperatingSystem unavailable: $($_.Exception.Message)" }
try { $cs   = Get-CimInstance Win32_ComputerSystem -ErrorAction Stop } catch { $auditWarnings += "Win32_ComputerSystem unavailable: $($_.Exception.Message)" }
try { $cpu  = Get-CimInstance Win32_Processor -ErrorAction Stop | Select-Object -First 1 } catch {}
try { $bios = Get-CimInstance Win32_BIOS -ErrorAction Stop | Select-Object -First 1 } catch {}
try { $cDrv = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='C:'" -ErrorAction Stop } catch {}
try { $gpus = @(Get-CimInstance Win32_VideoController -ErrorAction Stop) } catch {}

$osCaption = if ($os) { $os.Caption.Trim() } else { "Windows" }
$osBuild   = if ($os) { [int]$os.BuildNumber } else { 0 }
$osTag     = if ($osBuild -ge 22000) { "win11" } else { "win10" }
$totalRam  = if ($cs) { [math]::Round($cs.TotalPhysicalMemory / 1GB, 1) } else { 0 }
$freeRam   = if ($os) { [math]::Round($os.FreePhysicalMemory / 1MB, 2) } else { 0 }
$cFree     = if ($cDrv) { [math]::Round($cDrv.FreeSpace / 1GB, 2) } else { 0 }
$cSize     = if ($cDrv) { [math]::Round($cDrv.Size / 1GB, 1) } else { 0 }
$cFreePct  = if ($cSize -gt 0) { [math]::Round(($cFree / $cSize) * 100, 1) } else { 100 }
$vendor    = if ($cs) { $cs.Manufacturer.Trim() } else { "Unknown" }
$model     = if ($cs) { $cs.Model.Trim() } else { "Unknown" }

$powerPlatform = Get-ModernStandbyInfo

Write-AuditLine ""
Write-AuditLine "--- System Snapshot ---" 'Yellow'
Write-AuditLine ("  OS       : {0} (Build {1}, tag={2}, Admin={3})" -f $osCaption, $osBuild, $osTag, $isAdmin)
Write-AuditLine ("  Hardware : {0} {1}{2}" -f $vendor, $model, $(if ($powerPlatform.modern_standby) { ' [Modern Standby S0ix]' } else { '' }))
$cpuTelemetry = Get-CpuLiveTelemetry -CpuObj $cpu
if ($cpu)  { Write-AuditLine ("  CPU      : {0} ({1}C/{2}T)" -f $cpu.Name.Trim(), $cpu.NumberOfCores, $cpu.NumberOfLogicalProcessors) }
$cpuLiveParts = @()
if ($null -ne $cpuTelemetry.load_pct) { $cpuLiveParts += ("Load: {0}%" -f $cpuTelemetry.load_pct) }
if ($null -ne $cpuTelemetry.est_clock_mhz) {
    $clkTxt = if ($null -ne $cpuTelemetry.base_clock_mhz -and $cpuTelemetry.est_clock_mhz -ne $cpuTelemetry.base_clock_mhz) {
        "Clock: {0} MHz (Base {1} MHz)" -f $cpuTelemetry.est_clock_mhz, $cpuTelemetry.base_clock_mhz
    } else {
        "Clock: {0} MHz" -f $cpuTelemetry.est_clock_mhz
    }
    $cpuLiveParts += $clkTxt
}
if ($null -ne $cpuTelemetry.acpi_temp_c) { $cpuLiveParts += ("ACPI Thermal: {0} C" -f $cpuTelemetry.acpi_temp_c) }
if ($cpuLiveParts.Count -gt 0) {
    Write-AuditLine ("  CPU Live : {0}" -f ($cpuLiveParts -join ' | ')) 'DarkGray'
}
if ($bios) {
    $biosDateStr = if ($bios.ReleaseDate) { $bios.ReleaseDate.ToString('yyyy-MM-dd') } else { 'unknown' }
    Write-AuditLine ("  BIOS     : {0} ({1})" -f $bios.SMBIOSBIOSVersion, $biosDateStr)
}
Write-AuditLine ("  RAM      : {0} GB total | {1} GB free right now" -f $totalRam, $freeRam)
Write-AuditLine ("  C: Drive : {0} GB free / {1} GB total ({2}% free)" -f $cFree, $cSize, $cFreePct)

$gpuRecords = @()
foreach ($g in $gpus) {
    $drvDateStr = if ($g.DriverDate) { $g.DriverDate.ToString('yyyy-MM-dd') } else { 'unknown' }
    $curHz = if ($g.CurrentRefreshRate) { [int]$g.CurrentRefreshRate } else { 0 }
    $maxHz = if ($g.MaxRefreshRate) { [int]$g.MaxRefreshRate } else { 0 }
    $hzLabel = if ($curHz -gt 0 -and $maxHz -gt 0) { " | ${curHz}Hz (max ${maxHz}Hz)" } elseif ($curHz -gt 0) { " | ${curHz}Hz" } else { '' }
    Write-AuditLine ("  GPU      : {0} | Driver {1} ({2}){3}" -f $g.Name, $g.DriverVersion, $drvDateStr, $hzLabel)
    $gpuRecords += [ordered]@{
        name           = $g.Name
        driver_version = $g.DriverVersion
        driver_date    = $drvDateStr
        current_hz     = $curHz
        max_hz         = $maxHz
    }
}

$nvTelemetry = Get-NvidiaGpuTelemetry
if ($nvTelemetry) {
    $nvParts = @($nvTelemetry.name)
    if ($null -ne $nvTelemetry.temp_c) { $nvParts += ("Temp: {0} C" -f $nvTelemetry.temp_c) }
    if ($null -ne $nvTelemetry.fan_speed_pct) { $nvParts += ("Fan: {0}%" -f $nvTelemetry.fan_speed_pct) }
    if ($null -ne $nvTelemetry.utilization_pct) {
        $uTxt = if ($nvTelemetry.pstate) { "Util: {0}% ({1})" -f $nvTelemetry.utilization_pct, $nvTelemetry.pstate } else { "Util: {0}%" -f $nvTelemetry.utilization_pct }
        $nvParts += $uTxt
    } elseif ($nvTelemetry.pstate) {
        $nvParts += ("State: {0}" -f $nvTelemetry.pstate)
    }
    if ($null -ne $nvTelemetry.power_draw_w) {
        $pwrLabel = if ($nvTelemetry.power_limit_w) { "{0}W / {1}W" -f $nvTelemetry.power_draw_w, $nvTelemetry.power_limit_w } else { "{0}W" -f $nvTelemetry.power_draw_w }
        $nvParts += ("Power: {0}" -f $pwrLabel)
    }
    if ($nvTelemetry.thermal_throttl) { $nvParts += ("Thermal Throttle: {0}" -f $nvTelemetry.thermal_throttl) }
    Write-AuditLine ("  NVIDIA   : {0}" -f ($nvParts -join ' | ')) 'DarkGray'
}

# --- 2. Inventory Counts (with StartupApproved\Run awareness) ---
$appxAll = @()
try { $appxAll = @(Get-AppxPackage -ErrorAction Stop | Where-Object { -not $_.IsFramework -and $_.SignatureKind -ne 'System' }) } catch {}

$servicesAll = @()
try { $servicesAll = @(Get-CimInstance Win32_Service -ErrorAction Stop) } catch {}
if ($servicesAll.Count -eq 0) {
    try {
        $servicesAll = @(Get-Service -ErrorAction Stop | ForEach-Object {
            [PSCustomObject]@{
                Name        = $_.Name
                DisplayName = $_.DisplayName
                State       = $_.Status.ToString()
                StartMode   = $_.StartType.ToString()
            }
        })
    } catch {}
}
$runningSvcCount = @($servicesAll | Where-Object { $_.State -eq 'Running' }).Count

$telemetryTaskNames = @('Microsoft Compatibility Appraiser', 'ProgramDataUpdater', 'Consolidator', 'UsbCeip')
$tasksAll = @()
try {
    $tasksAll = @(Get-ScheduledTask -ErrorAction Stop | Where-Object {
        $_.TaskPath -notlike '\Microsoft\Windows\*' -or
        $_.TaskName -like 'OneDrive*' -or
        $_.TaskName -like 'RunPlatformExperienceHelper*' -or
        ($telemetryTaskNames -contains $_.TaskName)
    })
} catch {}

$startupEntries = @()
$runPaths = @(
    @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'; ApprovedPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run'; Scope = 'HKCU' },
    @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run'; ApprovedPath = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run'; Scope = 'HKLM' },
    @{ Path = 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'; ApprovedPath = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run32'; Scope = 'HKLM32' }
)
foreach ($rp in $runPaths) {
    if (-not (Test-Path $rp.Path)) { continue }
    try {
        $item = Get-Item -Path $rp.Path -ErrorAction Stop
        foreach ($valName in $item.GetValueNames()) {
            if ([string]::IsNullOrWhiteSpace($valName)) { continue }
            $isEnabled = Test-StartupEntryEnabled -ApprovedPath $rp.ApprovedPath -EntryName $valName
            $startupEntries += [PSCustomObject]@{
                Name    = $valName
                Scope   = $rp.Scope
                Path    = $rp.Path
                Value   = $item.GetValue($valName)
                Enabled = $isEnabled
            }
        }
    } catch {}
}
$activeStartupCount   = @($startupEntries | Where-Object { $_.Enabled }).Count
$disabledStartupCount = $startupEntries.Count - $activeStartupCount
$startupLabel = if ($disabledStartupCount -gt 0) {
    "{0} active Run startup entries ({1} disabled in Task Manager)" -f $activeStartupCount, $disabledStartupCount
} else {
    "{0} active Run startup entries" -f $activeStartupCount
}
Write-AuditLine ("  Counts   : {0} running services | {1} non-framework Store apps | {2}" -f $runningSvcCount, $appxAll.Count, $startupLabel)

# --- 3. Hardware Wear (SSD SMART + Battery) & GPU Video Codec Advisory ---
$cpuNameStr    = if ($cpu -and $cpu.Name) { $cpu.Name.Trim() } else { '' }
$storageHealth = Get-StorageSmartHealth -IsAdmin $isAdmin
$batteryHealth = Get-LaptopBatteryHealth -IsAdmin $isAdmin
$gpuCodec      = Get-GpuCodecAdvisory -GpuRecords $gpuRecords -CpuName $cpuNameStr

Write-AuditLine ""
Write-AuditLine "--- Hardware Wear & Video Decode Health (100% Offline) ---" 'Yellow'
if ($storageHealth.disks.Count -eq 0) {
    Write-AuditLine "  [Disks]   No physical disk SMART data returned." 'DarkGray'
} else {
    foreach ($dk in $storageHealth.disks) {
        $wearTxt = if ($null -ne $dk.wear_pct) { "Wear=$($dk.wear_pct)%" } else { "Wear=n/a" }
        $tempTxt = if ($null -ne $dk.temperature_c) { "Temp=$($dk.temperature_c)C" } else { "Temp=n/a" }
        $errTxt  = if ($null -ne $dk.read_errors_total -or $null -ne $dk.write_errors_total) { "Err=$($dk.read_errors_total)r/$($dk.write_errors_total)w" } else { "Err=n/a" }
        $col = if ($dk.health_status -ne 'Healthy' -or ($null -ne $dk.wear_pct -and $dk.wear_pct -ge 80)) { 'Yellow' } else { 'Gray' }
        Write-AuditLine ("  [Disk]    {0} ({1}, {2} GB) | {3} | {4} | {5} | {6}" -f $dk.friendly_name, $dk.media_type, $dk.size_gb, $dk.health_status, $wearTxt, $tempTxt, $errTxt) $col
    }
}
if ($storageHealth.requires_admin) {
    Write-AuditLine "            Tip: Run CleanYourPC.bat as Administrator to read SSD wear %, temp & SMART error counters." 'DarkGray'
}
if ($batteryHealth.present) {
    if ($null -ne $batteryHealth.health_pct) {
        $bCol = if ($batteryHealth.health_pct -lt 70) { 'Yellow' } else { 'Gray' }
        $cycTxt = if ($null -ne $batteryHealth.cycle_count) { " | Cycles=$($batteryHealth.cycle_count)" } else { '' }
        Write-AuditLine ("  [Battery] Health: {0}% ({1} / {2} mWh) | Charge: {3}%{4}" -f $batteryHealth.health_pct, $batteryHealth.full_charge_capacity_mwh, $batteryHealth.design_capacity_mwh, $batteryHealth.charge_pct, $cycTxt) $bCol
    } else {
        Write-AuditLine ("  [Battery] Present (Charge: {0}%). Run as Administrator for design vs. full-charge mWh health %." -f $batteryHealth.charge_pct) 'DarkGray'
    }
}
if ($gpuCodec.av1_hw_decode -eq $false -and $gpuCodec.recommendation) {
    Write-AuditLine ("  [Video]   AV1 Hardware Decode: Not supported on {0} (VP9/H.264 HW decode supported)." -f ($gpuCodec.gpus_checked -join ' + ')) 'Yellow'
} elseif ($gpuCodec.av1_hw_decode -eq $true) {
    Write-AuditLine "  [Video]   AV1 & VP9 Hardware Decode: Supported." 'Gray'
}

# --- 4. 100% Offline Driver Health Table & Non-OK PnP Check ---
Write-AuditLine ""
Write-AuditLine "--- Offline Driver Health (GPU / Wi-Fi / BT / Chipset / LAN / Storage) ---" 'Yellow'

$driverRecords  = @()
$seenDriverKeys = @{}
$pnpDrivers     = @()
try { $pnpDrivers = @(Get-CimInstance Win32_PnPSignedDriver -ErrorAction Stop) } catch { $auditWarnings += "Win32_PnPSignedDriver unavailable: $($_.Exception.Message)" }
$hasAx200 = @($pnpDrivers | Where-Object { $_.DeviceName -match 'AX200' }).Count -gt 0

foreach ($d in $pnpDrivers) {
    $dName  = if ($d.DeviceName) { $d.DeviceName.Trim() } else { '' }
    $dClass = if ($d.DeviceClass) { $d.DeviceClass.Trim() } else { '' }
    if (-not $dName) { continue }

    $role = $null
    if ($dClass -eq 'Display') {
        $role = 'GPU'
    } elseif ($dClass -eq 'Net') {
        if ($dName -match 'WAN Miniport|Kernel Debug|Hyper-V|TAP-|VPN|Virtual|Bluetooth Device|Wi-Fi Direct|Loopback|Teredo|6to4|ISATAP|QoS') { continue }
        if ($dName -match 'Wi-Fi|Wireless|802\.11|AX\d{3}|BE\d{3}|AC-\d+|Killer.*Wireless|Qualcomm.*Wireless|Atheros.*Wireless|Realtek.*88|MediaTek.*Wi-Fi') {
            $role = 'Wi-Fi'
        } else {
            $role = 'Ethernet'
        }
    } elseif ($dClass -eq 'Bluetooth') {
        if ($dName -notmatch 'Intel|Realtek|Qualcomm|MediaTek|Broadcom|Bluetooth Radio|Wireless Bluetooth|Adapter') { continue }
        if ($dName -match 'Enumerator|Avrcp|RFCOMM|Protocol') { continue }
        $role = 'Bluetooth'
    } elseif ($dClass -eq 'System') {
        if ($dName -match 'AMD GPIO|AMD SMBus|AMD I2C|AMD PSP|AMD PCI|Intel\(R\).*(Chipset|Management Engine|Serial IO|SMBus|LPC|Dynamic Tuning|Innovation Platform)') {
            $role = 'Chipset'
        }
    } elseif ($dClass -in @('SCSIAdapter', 'HDC')) {
        if ($dName -match 'NVMe|AHCI|RAID|Storage Spaces|AMD-RAID|Intel.*RST|VMD') {
            $role = 'Storage'
        }
    }
    if (-not $role) { continue }

    $dedup = ("{0}|{1}|{2}" -f $role, $dName, $d.DriverVersion).ToLowerInvariant()
    if ($seenDriverKeys.ContainsKey($dedup)) { continue }
    $seenDriverKeys[$dedup] = $true

    $dtObj = $null
    $dtStr = 'unknown'
    if ($d.DriverDate) {
        try {
            $dtObj = [datetime]$d.DriverDate
            $dtStr = $dtObj.ToString('yyyy-MM-dd')
        } catch {
            $dtStr = "$($d.DriverDate)"
        }
    }

    $maxAgeCutoff = if ($role -eq 'GPU') { $now.AddMonths(-18) } else { $now.AddYears(-2) }
    $status = 'OK'
    $guidance = ''
    if ($dtStr -in @('2006-06-20', '2006-06-21') -and $d.DriverVersion -like '10.0.*') {
        $status = 'Inbox (Windows)'
    } elseif ($dtObj -and $dtObj -lt $maxAgeCutoff) {
        $status = if ($role -eq 'GPU') { 'AGING (>18m)' } else { 'AGING (>2y)' }
    }

    if ($role -eq 'GPU' -and $dName -match 'GTX\s*10[5678]0|GT\s*1030|TITAN X.*Pascal|TITAN Xp') {
        $guidance = 'NVIDIA Pascal (GTX 10-series): R580 branch is the final Game Ready series; leave HAGS Off.'
    } elseif ($role -eq 'Wi-Fi' -and $dName -match 'AX200') {
        $guidance = 'Intel AX200 Wi-Fi: recommended final Wi-Fi branch is 24.20.2.1.'
    } elseif ($role -eq 'Bluetooth' -and $hasAx200 -and $dName -match 'Intel.*Wireless Bluetooth') {
        $guidance = 'Intel AX200 Bluetooth: 24.10.0.4 is the final EOL Bluetooth branch for AX200.'
    }

    $driverRecords += [ordered]@{
        role           = $role
        device         = $dName
        manufacturer   = if ($d.Manufacturer) { $d.Manufacturer.Trim() } else { 'Unknown' }
        driver_version = if ($d.DriverVersion) { $d.DriverVersion } else { 'unknown' }
        driver_date    = $dtStr
        inf_name       = if ($d.InfName) { $d.InfName } else { '' }
        status         = $status
        guidance       = $guidance
    }
}

$driverRecords = @($driverRecords | Sort-Object { $_.role }, { $_.device })
if ($driverRecords.Count -eq 0) {
    Write-AuditLine "  No matching signed hardware drivers reported." 'DarkGray'
} else {
    foreach ($dr in $driverRecords) {
        $color = if ($dr.status -like 'AGING*') { 'Yellow' } elseif ($dr.status -like 'Inbox*') { 'DarkGray' } else { 'Gray' }
        Write-AuditLine ("  [{0,-9}] {1} | v{2} ({3}) | {4}" -f $dr.role, $dr.device, $dr.driver_version, $dr.driver_date, $dr.status) $color
        if ($dr.guidance) {
            Write-AuditLine ("              Note: {0}" -f $dr.guidance) 'DarkCyan'
        }
    }
}

$pnpErrors = @()
try {
    # Exclude CM_PROB_DISABLED (code 22) — devices intentionally disabled by the user in Device Manager
    $badDevs = @(Get-PnpDevice -PresentOnly -ErrorAction Stop | Where-Object {
        $_.Status -ne 'OK' -and "$($_.Problem)" -notin @('22', 'CM_PROB_DISABLED')
    })
    foreach ($bd in $badDevs) {
        $pnpErrors += [ordered]@{
            class         = if ($bd.Class) { $bd.Class } else { 'Unknown' }
            friendly_name = if ($bd.FriendlyName) { $bd.FriendlyName } else { $bd.InstanceId }
            status        = $bd.Status
            problem_code  = $bd.Problem
        }
    }
} catch {}
if ($pnpErrors.Count -gt 0) {
    Write-AuditLine ("  [WARN] {0} present PnP device(s) reporting non-OK status (yellow-bang / error):" -f $pnpErrors.Count) 'Yellow'
    foreach ($pe in $pnpErrors) {
        Write-AuditLine ("         [{0}] {1} (Status={2}, Code={3})" -f $pe.class, $pe.friendly_name, $pe.status, $pe.problem_code) 'Yellow'
    }
}

# --- 5. Task Manager Summary & Read-Only Security Hygiene ---
$procSummary = Get-TaskManagerSummary
$secHygiene  = Get-SecurityHygieneCheck -StartupEntries $startupEntries

Write-AuditLine ""
Write-AuditLine "--- Task Manager Summary & Read-Only Security Hygiene ---" 'Yellow'
Write-AuditLine ("  Processes : {0} running | Top RAM: {1}" -f $procSummary.total_processes, (($procSummary.top_ram | ForEach-Object { "$($_.name) ($($_.ram_mb) MB)" }) -join ', ')) 'Gray'
Write-AuditLine ("  Top CPU   : {0}" -f (($procSummary.top_cpu | ForEach-Object { "$($_.name) ($($_.cpu_sec)s)" }) -join ', ')) 'DarkGray'
$avLabel = if ($secHygiene.defender.active_antivirus.Count -gt 0) { $secHygiene.defender.active_antivirus -join ', ' } else { 'Not reported' }
Write-AuditLine ("  Antivirus : {0} | Hygiene Alerts: {1} (read-only check; does not replace antivirus)" -f $avLabel, $secHygiene.alert_count) $(if ($secHygiene.alert_count -gt 0) { 'Yellow' } else { 'Green' })

# --- 6. Hidden Performance Traps Check (Read-Only) ---
Write-AuditLine ""
Write-AuditLine "--- Hidden Performance Traps Check (Read-Only) ---" 'Yellow'
$traps = @()
foreach ($t in @($storageHealth.traps)) { $traps += $t }
foreach ($t in @($batteryHealth.traps)) { $traps += $t }
foreach ($t in @($gpuCodec.traps))      { $traps += $t }
foreach ($t in @($secHygiene.traps))    { $traps += $t }

# 6a. Power Plan: AC PCIe ASPM, AC Min Processor State, AC USB Selective Suspend (Modern Standby aware)
$activePlan = Get-ActivePowerPlan
$usbSuspendAc = $null
if ($activePlan) {
    $activeGuid = $activePlan.Guid
    Write-AuditLine ("  Active Power Plan: {0} ({1})" -f $activePlan.Name, $activeGuid) 'DarkGray'

    $aspmAc = Get-PowerAcIndex -SchemeGuid $activeGuid -Subgroup 'SUB_PCIEXPRESS' -Setting 'ASPM'
    if ($null -ne $aspmAc -and $aspmAc -gt 0) {
        $traps += "AC PCIe Link State Power Management (ASPM) is enabled (index=$aspmAc). OEM plans sometimes force Max Power Savings while plugged in, hurting GPU/NVMe latency."
    }

    $minCpuAc = Get-PowerAcIndex -SchemeGuid $activeGuid -Subgroup 'SUB_PROCESSOR' -Setting 'PROCTHROTTLEMIN'
    if ($null -ne $minCpuAc -and $minCpuAc -gt 20) {
        $traps += "AC Minimum Processor State is locked at ${minCpuAc}%. Lowering AC Min CPU to 5% keeps idle temps and fan noise lower without reducing peak boost."
    }

    $usbSuspendAc = Get-PowerAcIndex -SchemeGuid $activeGuid -Subgroup '2a737441-1930-4402-8d77-b2bebba308a3' -Setting '48e6b7a6-50f5-4782-a5d4-53bb8f07e226'
    if ($null -ne $usbSuspendAc -and $usbSuspendAc -gt 0) {
        $traps += "AC USB Selective Suspend is Enabled. On laptops with RGB keyboards/mice/DACs, disabling it on wall power (tweak:disable-ac-usb-selective-suspend) prevents random USB disconnects."
    }
}

# 6b. Low C: Drive Free Space Trap (< 15% or < 20 GB)
if ($cSize -gt 0 -and ($cFree -lt 20 -or $cFreePct -lt 15)) {
    $traps += ("Low C: drive free space ({0} GB / {1}% free). SSDs lose SLC write cache and Windows/shader caches stutter when nearly full — run [7] Safe Storage Cleanup or free space above 15-20%." -f $cFree, $cFreePct)
}

# 6c. BIOS Age Check (> 2 years old)
if ($bios -and $bios.ReleaseDate -and ($bios.ReleaseDate -lt $now.AddYears(-2))) {
    $traps += ("BIOS version {0} is from {1} (>2 years old). Check your PC/motherboard vendor's official support page for newer firmware stability and security updates." -f $bios.SMBIOSBIOSVersion, $bios.ReleaseDate.ToString('yyyy-MM-dd'))
}

# 6d. GPU Driver Age (> 18 months, skipping Windows Inbox 2006-06-20/21) & Refresh Rate Mismatch
$isHybridGpu = ($gpus.Count -ge 2)
foreach ($g in $gpus) {
    $gDateStr = if ($g.DriverDate) { $g.DriverDate.ToString('yyyy-MM-dd') } else { '' }
    $isInboxDisplay = ($gDateStr -in @('2006-06-20', '2006-06-21') -and $g.DriverVersion -like '10.0.*')
    if (-not $isInboxDisplay -and $g.DriverDate -and ($g.DriverDate -lt $now.AddMonths(-18))) {
        $extraTip = if ($isHybridGpu -and ($g.Name -match 'Radeon|Intel')) { " (Tip: select 'Driver Only' for a secondary iGPU to avoid extra overlay bloat.)" } else { "" }
        $traps += ("GPU driver for '{0}' is from {1} (>18 months old).{2}" -f $g.Name, $gDateStr, $extraTip)
    }
    if ($g.CurrentRefreshRate -and $g.MaxRefreshRate -and ([int]$g.MaxRefreshRate -gt [int]$g.CurrentRefreshRate) -and ([int]$g.CurrentRefreshRate -le 60)) {
        $traps += ("Display on '{0}' is running at {1}Hz, below its reported {2}Hz max. Check Settings -> System -> Display -> Advanced display." -f $g.Name, $g.CurrentRefreshRate, $g.MaxRefreshRate)
    }
}
foreach ($nvt in (Get-NvidiaGpuTraps -NvidiaTelemetry $nvTelemetry)) { $traps += $nvt }

# 6e. Wi-Fi / Bluetooth / Chipset Aging Drivers (> 2 years) & Non-OK PnP Devices
foreach ($dr in $driverRecords) {
    if ($dr.role -in @('Wi-Fi', 'Bluetooth', 'Chipset') -and $dr.status -like 'AGING*') {
        $noteSuffix = if ($dr.guidance) { " $($dr.guidance)" } else { "" }
        $traps += ("{0} driver '{1}' (v{2}) is from {3} (>2 years old). Back up drivers first via tools\driver-backup.ps1 before updating.{4}" -f $dr.role, $dr.device, $dr.driver_version, $dr.driver_date, $noteSuffix)
    }
}
if ($pnpErrors.Count -gt 0) {
    $errSummary = ($pnpErrors | Select-Object -First 3 | ForEach-Object { "$($_.friendly_name) (Code $($_.problem_code))" }) -join '; '
    $traps += ("{0} present hardware device(s) have a Windows error / yellow-bang status: {1}." -f $pnpErrors.Count, $errSummary)
}

# 6f. USB Power-Dropout Traps
$usbPowerOffCount = 0
$usbErrorDevices  = @()
try {
    $usbDevs = @(Get-PnpDevice -Class USB -PresentOnly -ErrorAction Stop)
    $usbHubIds = @{}
    foreach ($ud in $usbDevs) {
        if ($ud.FriendlyName -match 'Root Hub|Host Controller|Generic.*USB Hub' -and $ud.InstanceId) {
            $usbHubIds[$ud.InstanceId.ToUpperInvariant()] = $true
        }
        if ($ud.Status -eq 'Error' -or $ud.InstanceId -match 'VID_0000' -or $ud.FriendlyName -match 'Unknown USB Device') {
            $usbErrorDevices += $ud.FriendlyName
        }
    }
    if ($usbHubIds.Count -gt 0) {
        $pwrItems = @(Get-CimInstance -Namespace root\wmi -ClassName MSPower_DeviceEnable -ErrorAction SilentlyContinue)
        foreach ($pi in $pwrItems) {
            if (-not $pi.InstanceName) { continue }
            $cleanId = ($pi.InstanceName -replace '_\d+$', '').ToUpperInvariant()
            if ($usbHubIds.ContainsKey($cleanId) -and $pi.Enable -eq $true) {
                $usbPowerOffCount++
            }
        }
    }
} catch {}
if ($usbPowerOffCount -gt 0 -and -not $powerPlatform.modern_standby) {
    $traps += ("{0} USB Root Hub / Host Controller(s) have Windows power-off enabled (MSPower_DeviceEnable=True). If mice/keyboards drop out, run tools\usb-wifi-tune.ps1 or see docs\USB-AND-WIFI-HEALTH.md." -f $usbPowerOffCount)
}
if ($usbErrorDevices.Count -gt 0) {
    $traps += ("USB device error / Code 43 detected: {0}. Split high-draw peripherals across separate USB controllers and check docs\USB-AND-WIFI-HEALTH.md." -f (($usbErrorDevices | Select-Object -Unique) -join ', '))
}

# 6g. Orphaned OEM NDIS Packet Filters, Wi-Fi Power-Saving & 72h/7d Event Health
$oemNdisRegex      = '^(nt_rtf64|cfos.*|bwcw.*|bwcfilter.*|killer.*filter.*|smartbyte.*)$'
$oemFilterHits     = @()
$wifiPowerWarnings = @()
$wifiCrashCount    = 0
$wifiRecoveryCount = 0
$wifiEvent72h      = Get-WifiEventHealth72h -Now $now
foreach ($t in @($wifiEvent72h.traps)) { $traps += $t }

try {
    $adapters = @(Get-NetAdapter -ErrorAction Stop | Where-Object { $_.Status -in @('Up', 'Disconnected') })
    foreach ($ad in $adapters) {
        $bindings = @(Get-NetAdapterBinding -Name $ad.Name -ErrorAction SilentlyContinue | Where-Object {
            $_.Enabled -and $_.ComponentID -notmatch '^ms_' -and $_.ComponentID -match $oemNdisRegex
        })
        foreach ($b in $bindings) {
            $mismatchNote = if ($b.ComponentID -eq 'nt_rtf64' -and $ad.InterfaceDescription -notmatch 'Realtek') { ' (bound to non-Realtek adapter!)' } else { '' }
            $oemFilterHits += [ordered]@{
                adapter      = $ad.Name
                description  = $ad.InterfaceDescription
                component_id = $b.ComponentID
                display_name = $b.DisplayName
            }
            $traps += ("OEM NDIS packet filter '{0}' ({1}) is bound to '{2}'{3}. Orphaned or aggressive packet-shaping filters can cause Wi-Fi/LAN ping spikes — review or unbind via tools\usb-wifi-tune.ps1." -f $b.ComponentID, $b.DisplayName, $ad.Name, $mismatchNote)
        }

        if ($ad.PhysicalMediaType -match '802\.11|Wireless' -or $ad.Name -like '*Wi-Fi*' -or $ad.InterfaceDescription -match 'Wi-Fi|Wireless|AX\d{3}|BE\d{3}|802\.11') {
            $advProps = @(Get-NetAdapterAdvancedProperty -Name $ad.Name -ErrorAction SilentlyContinue)
            foreach ($ap in $advProps) {
                if ($ap.RegistryKeyword -eq 'MIMOPowerSaveMode' -and "$($ap.RegistryValue)" -eq '0') {
                    $wifiPowerWarnings += "$($ad.Name): MIMO Power Save Mode = Auto SMPS"
                } elseif ($ap.RegistryKeyword -eq '*PacketCoalescing' -and "$($ap.RegistryValue)" -eq '1') {
                    $wifiPowerWarnings += "$($ad.Name): Packet Coalescing = Enabled"
                }
            }
        }
    }
    if ($wifiPowerWarnings.Count -gt 0 -and -not $powerPlatform.modern_standby) {
        $traps += ("Wi-Fi latency-sensitive power saving active ({0}). For lower gaming jitter, tune opt-in via tools\usb-wifi-tune.ps1." -f ($wifiPowerWarnings -join '; '))
    }

    $since7d = $now.AddDays(-7)
    $sysEvents = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; Id = @(5002, 5005, 5007); StartTime = $since7d } -MaxEvents 100 -ErrorAction SilentlyContinue | Where-Object {
        $_.ProviderName -match 'Netwtw|rtwlane|mtkwl|Qcamain|QcaWlan|athr|Killer'
    })
    $wifiCrashCount = $sysEvents.Count
    $wlanEvents = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-WLAN-AutoConfig'; Id = @(4003, 10002); StartTime = $since7d } -MaxEvents 25 -ErrorAction SilentlyContinue)
    $wifiRecoveryCount = $wlanEvents.Count
} catch {}

# 6h. GameDVR & Bing Search
$gdvr = Get-RegValueState -Path 'HKCU:\System\GameConfigStore' -Name 'GameDVR_Enabled'
if ($gdvr.HasValue -and $gdvr.Value -eq 1) {
    $traps += "Xbox GameDVR background capture is ON (GameDVR_Enabled=1). Disabling it avoids unnecessary GPU encoder overhead in games."
}
$bingSearch = Get-RegValueState -Path 'HKCU:\Software\Policies\Microsoft\Windows\Explorer' -Name 'DisableSearchBoxSuggestions'
if (-not ($bingSearch.HasValue -and $bingSearch.Value -eq 1)) {
    $traps += "Start Menu Bing web search suggestions are enabled. Turning them off makes Start Menu search instant and private."
}

# 6i. External high-res display over HDMI check
try {
    $monitors = @(Get-CimInstance -Namespace root\wmi -ClassName WmiMonitorConnectionParams -ErrorAction Stop)
    foreach ($m in $monitors) {
        if ($m.VideoOutputTechnology -eq 5) {
            $monCode = if ($m.InstanceName -match 'DISPLAY\\([^\\]+)\\') { $matches[1] } else { 'External Display' }
            $traps += "External monitor detected over HDMI ($monCode). If your monitor supports 120Hz-240Hz or G-Sync/FreeSync at 1440p/Ultrawide/4K, check whether a DisplayPort 1.4 / Mini-DP cable unlocks a higher refresh rate."
        }
    }
} catch {}

# 6j. Read-Only Classic Win32 OEM Trialware Check
$win32Trialware = @()
$trialPatterns = @('*McAfee*', '*ExpressVPN*', '*WildTangent*', '*CyberLink*', '*Dropbox Promotion*', '*Booking.com*')
$uninstallPaths = @(
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
    'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
    'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*'
)
foreach ($up in $uninstallPaths) {
    try {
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
    } catch {}
}
foreach ($wt in $win32Trialware) {
    $traps += "Classic Win32 trial/promo program detected: '$wt'. Review in Settings -> Installed apps if you do not actively use or pay for it."
}

if ($traps.Count -eq 0) {
    Write-AuditLine "  [OK] No common OEM power/driver/wear/USB/Wi-Fi/security traps detected!" 'Green'
} else {
    foreach ($t in $traps) {
        Write-AuditLine ("  [TIP] {0}" -f $t) 'Yellow'
    }
}

# --- 7. Build Sanitized Snapshot Object (Schema v4 — backwards compatible with v3) ---
$snapshot = [ordered]@{
    schema_version    = 4
    version           = $CleanYourPCVersion
    captured_at       = (Get-Date -Format 'o')
    is_admin          = $isAdmin
    os                = [ordered]@{
        caption = $osCaption
        build   = $osBuild
        tag     = $osTag
    }
    hardware          = [ordered]@{
        vendor         = $vendor
        model          = $model
        ram_gb         = $totalRam
        modern_standby = $powerPlatform.modern_standby
        gpus           = @($gpuRecords)
    }
    power_platform    = $powerPlatform
    metrics           = [ordered]@{
        ram_total_gb     = $totalRam
        ram_free_gb      = $freeRam
        c_free_gb        = $cFree
        c_total_gb       = $cSize
        c_free_pct       = $cFreePct
        running_services = $runningSvcCount
        appx_count       = $appxAll.Count
        startup_count    = $activeStartupCount
        startup_disabled = $disabledStartupCount
    }
    storage_health    = [ordered]@{
        disks          = @($storageHealth.disks)
        requires_admin = $storageHealth.requires_admin
        error          = $storageHealth.error
    }
    battery_health    = [ordered]@{
        present                  = $batteryHealth.present
        charge_pct               = if ($batteryHealth.Contains('charge_pct')) { $batteryHealth.charge_pct } else { $null }
        design_capacity_mwh      = if ($batteryHealth.Contains('design_capacity_mwh')) { $batteryHealth.design_capacity_mwh } else { $null }
        full_charge_capacity_mwh = if ($batteryHealth.Contains('full_charge_capacity_mwh')) { $batteryHealth.full_charge_capacity_mwh } else { $null }
        health_pct               = if ($batteryHealth.Contains('health_pct')) { $batteryHealth.health_pct } else { $null }
        cycle_count              = if ($batteryHealth.Contains('cycle_count')) { $batteryHealth.cycle_count } else { $null }
        requires_admin           = $batteryHealth.requires_admin
    }
    gpu_codec_advisory = [ordered]@{
        av1_hw_decode  = $gpuCodec.av1_hw_decode
        vp9_hw_decode  = $gpuCodec.vp9_hw_decode
        gpus_checked   = @($gpuCodec.gpus_checked)
        recommendation = $gpuCodec.recommendation
    }
    cpu_telemetry     = $cpuTelemetry
    nvidia_smi        = $nvTelemetry
    drivers           = @($driverRecords)
    pnp_errors        = @($pnpErrors)
    usb_wifi_health   = [ordered]@{
        ac_usb_selective_suspend = $usbSuspendAc
        usb_hub_power_off_count  = $usbPowerOffCount
        usb_error_devices        = @($usbErrorDevices | Sort-Object -Unique)
        oem_ndis_filters         = @($oemFilterHits)
        wifi_power_warnings      = @($wifiPowerWarnings)
        wifi_crashes_7d          = $wifiCrashCount
        wifi_recoveries_7d       = $wifiRecoveryCount
    }
    wifi_event_health = [ordered]@{
        window_hours             = $wifiEvent72h.window_hours
        wlan_4003_count          = $wifiEvent72h.wlan_4003_count
        wlan_10002_count         = $wifiEvent72h.wlan_10002_count
        miniport_halt_8000_count = $wifiEvent72h.miniport_halt_8000_count
        firmware_crash_count     = $wifiEvent72h.firmware_crash_count
        driver_disconnect_count  = $wifiEvent72h.driver_disconnect_count
        total_events             = $wifiEvent72h.total_events
    }
    process_summary   = $procSummary
    security_hygiene  = [ordered]@{
        disclaimer         = $secHygiene.disclaimer
        alert_count        = $secHygiene.alert_count
        masquerading_bins  = @($secHygiene.masquerading_bins)
        unsigned_staging   = @($secHygiene.unsigned_staging)
        suspicious_scripts = @($secHygiene.suspicious_scripts)
        defender           = $secHygiene.defender
        defender_warnings  = @($secHygiene.defender_warnings)
    }
    appx              = @($appxAll | ForEach-Object { $_.Name } | Sort-Object -Unique)
    services          = @($servicesAll | ForEach-Object {
        [ordered]@{
            name         = $_.Name
            display_name = $_.DisplayName
            start_mode   = $_.StartMode
            state        = $_.State
        }
    } | Sort-Object { $_.name })
    tasks             = @($tasksAll | ForEach-Object {
        [ordered]@{
            name  = (Protect-SanitizedText -Text $_.TaskName)
            path  = (Protect-SanitizedText -Text $_.TaskPath)
            state = $_.State.ToString()
        }
    } | Sort-Object { $_.name })
    startup           = @($startupEntries | ForEach-Object {
        [ordered]@{
            name    = $_.Name
            scope   = $_.Scope
            enabled = $_.Enabled
        }
    } | Sort-Object { $_.name })
    win32_trialware   = @($win32Trialware | Sort-Object -Unique)
    warnings          = @($auditWarnings)
    traps             = @($traps)
}

$sanitizedSnapshot = Protect-SanitizedObject -InputObject $snapshot
$jsonText = $sanitizedSnapshot | ConvertTo-Json -Depth 7

if ($SaveSnapshot -or $OutFile) {
    if (-not $OutFile) {
        $snapDir = Resolve-WritableDir -PreferredPath (Join-Path $RepoRoot 'snapshots') -FallbackLeaf 'snapshots' -Quiet
        $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
        $OutFile = Get-UniquePath -BasePath (Join-Path $snapDir "snapshot-$stamp") -Extension '.json'
    } else {
        $parentDir = Split-Path -Parent $OutFile
        if ($parentDir) { New-Item -ItemType Directory -Path $parentDir -Force | Out-Null }
    }
    Write-Utf8NoBomFile -Path $OutFile -Content $jsonText
    Write-AuditLine ""
    Write-AuditLine ("  [SAVED] Sanitized offline snapshot written to: {0}" -f $OutFile) 'Green'
    Write-AuditLine "          (Contains no username, SID, IP, MAC, or serial numbers.)" 'DarkGray'
    Write-AuditLine ("  [NEXT]  Skip rescanning when planning: powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\cleanyourpc.ps1 -FromSnapshot `"{0}`" -DryRun" -f $OutFile) 'DarkCyan'
}

if ($Json) {
    Write-Output $jsonText
}
