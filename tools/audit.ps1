<#
.SYNOPSIS
    CleanYourPC — Read-Only System Audit, Offline Driver Health & Hidden Performance Traps Scanner (Windows 10 & 11).
.DESCRIPTION
    100% offline, zero external dependencies, makes ZERO modifications.
    Inspects system specs, BIOS & GPU/Wi-Fi/Bluetooth/Chipset/Ethernet/Storage driver health,
    non-OK PnP devices, display refresh rates, optional read-only nvidia-smi telemetry,
    OEM power traps, USB power-dropout traps, orphaned OEM NDIS filters, Wi-Fi power/crash
    health, low C: drive free space, StartupApproved\Run status, GameDVR, Bing Start Search,
    HDMI caps, and classic Win32 trialware. Optionally writes a sanitized JSON snapshot for
    `cleanyourpc.py match` and `cleanyourpc.py compare`.
#>
param(
    [switch]$SaveSnapshot,
    [string]$OutFile
)

$ErrorActionPreference = 'SilentlyContinue'
. (Join-Path $PSScriptRoot 'lib\common.ps1')

$RepoRoot           = Get-CleanYourPCRepoRoot
$CleanYourPCVersion = Get-CleanYourPCVersion
$now                = Get-Date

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
$cFreePct  = if ($cSize -gt 0) { [math]::Round(($cFree / $cSize) * 100, 1) } else { 100 }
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
Write-Host ("  C: Drive : {0} GB free / {1} GB total ({2}% free)" -f $cFree, $cSize, $cFreePct)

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

# --- 2. Inventory Counts (with StartupApproved\Run awareness) ---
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

function Test-StartupEntryEnabled {
    param([string]$ApprovedPath, [string]$EntryName)
    if (-not $ApprovedPath -or -not (Test-Path $ApprovedPath)) { return $true }
    try {
        $item = Get-Item -Path $ApprovedPath -ErrorAction Stop
        if ($item.GetValueNames() -contains $EntryName) {
            $bytes = $item.GetValue($EntryName)
            if ($bytes -is [byte[]] -and $bytes.Length -ge 1) {
                # Odd first byte (0x03, 0x05, 0x07...) means disabled in Task Manager; even (0x02/0x06) means enabled.
                return (($bytes[0] % 2) -eq 0)
            }
        }
    } catch {}
    return $true
}

$startupEntries = @()
$runPaths = @(
    @{
        Path         = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
        ApprovedPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run'
        Scope        = 'HKCU'
    },
    @{
        Path         = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run'
        ApprovedPath = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run'
        Scope        = 'HKLM'
    },
    @{
        Path         = 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'
        ApprovedPath = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run32'
        Scope        = 'HKLM32'
    }
)
foreach ($rp in $runPaths) {
    if (Test-Path $rp.Path) {
        $item = Get-Item $rp.Path
        foreach ($valName in $item.GetValueNames()) {
            if ([string]::IsNullOrWhiteSpace($valName)) { continue }
            $isEnabled = Test-StartupEntryEnabled -ApprovedPath $rp.ApprovedPath -EntryName $valName
            $startupEntries += [PSCustomObject]@{
                Name    = $valName
                Scope   = $rp.Scope
                Path    = $rp.Path
                Enabled = $isEnabled
            }
        }
    }
}
$activeStartupCount = @($startupEntries | Where-Object { $_.Enabled }).Count
$disabledStartupCount = $startupEntries.Count - $activeStartupCount
$startupLabel = if ($disabledStartupCount -gt 0) {
    "{0} active Run startup entries ({1} disabled in Task Manager)" -f $activeStartupCount, $disabledStartupCount
} else {
    "{0} active Run startup entries" -f $activeStartupCount
}
Write-Host ("  Counts   : {0} running services | {1} non-framework Store apps | {2}" -f $runningSvcCount, $appxAll.Count, $startupLabel)

# --- 3. 100% Offline Driver Health Table & Non-OK PnP Check ---
Write-Host ""
Write-Host "--- Offline Driver Health (GPU / Wi-Fi / BT / Chipset / LAN / Storage) ---" -ForegroundColor Yellow

$driverRecords = @()
$seenDriverKeys = @{}
$pnpDrivers = @(Get-CimInstance Win32_PnPSignedDriver -ErrorAction SilentlyContinue)

foreach ($d in $pnpDrivers) {
    $dName = if ($d.DeviceName) { $d.DeviceName.Trim() } else { '' }
    $dClass = if ($d.DeviceClass) { $d.DeviceClass.Trim() } else { '' }
    if (-not $dName) { continue }

    $role = $null
    if ($dClass -eq 'Display') {
        $role = 'GPU'
    } elseif ($dClass -eq 'Net') {
        if ($dName -match 'WAN Miniport|Kernel Debug|Hyper-V|TAP-|VPN|Virtual|Bluetooth Device|Wi-Fi Direct|Loopback|Teredeo|6to4|ISATAP|QoS') { continue }
        if ($dName -match 'Wi-Fi|Wireless|802\.11|AX\d{3}|AC-\d+|Killer.*Wireless|Qualcomm.*Wireless|Atheros.*Wireless|Realtek.*88|MediaTek.*Wi-Fi') {
            $role = 'Wi-Fi'
        } else {
            $role = 'Ethernet'
        }
    } elseif ($dClass -eq 'Bluetooth') {
        if ($dName -notmatch 'Intel|Realtek|Qualcomm|MediaTek|Broadcom|Bluetooth Radio|Wireless Bluetooth|Adapter|Enumerator') { continue }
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
        # Microsoft intentionally timestamps built-in Windows inbox drivers as 2006-06-21 so OEM drivers rank higher.
        $status = 'Inbox (Windows)'
    } elseif ($dtObj -and $dtObj -lt $maxAgeCutoff) {
        $status = if ($role -eq 'GPU') { 'AGING (>18m)' } else { 'AGING (>2y)' }
    }

    # Vendor-specific 100% offline guidance
    if ($role -eq 'GPU' -and $dName -match 'GTX\s*10[5678]0|GT\s*1030|TITAN X.*Pascal|TITAN Xp') {
        $guidance = 'NVIDIA Pascal (GTX 10-series): R580 branch is the final Game Ready series; leave HAGS Off.'
    } elseif ($role -eq 'Wi-Fi' -and $dName -match 'AX200') {
        $guidance = 'Intel AX200 Wi-Fi: recommended final Wi-Fi branch is 24.20.2.1.'
    } elseif ($role -eq 'Bluetooth' -and $dName -match 'Intel.*Wireless Bluetooth') {
        $guidance = 'Intel AX200/Wireless Bluetooth: 24.10.0.4 is the final EOL Bluetooth branch for AX200.'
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
    Write-Host "  No matching signed hardware drivers reported." -ForegroundColor DarkGray
} else {
    foreach ($dr in $driverRecords) {
        $color = if ($dr.status -like 'AGING*') { 'Yellow' } elseif ($dr.status -like 'Inbox*') { 'DarkGray' } else { 'Gray' }
        Write-Host ("  [{0,-9}] {1} | v{2} ({3}) | {4}" -f $dr.role, $dr.device, $dr.driver_version, $dr.driver_date, $dr.status) -ForegroundColor $color
        if ($dr.guidance) {
            Write-Host ("              Note: {0}" -f $dr.guidance) -ForegroundColor DarkCyan
        }
    }
}

$pnpErrors = @()
try {
    $badDevs = @(Get-PnpDevice -PresentOnly -ErrorAction Stop | Where-Object { $_.Status -ne 'OK' })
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
    Write-Host ("  [WARN] {0} present PnP device(s) reporting non-OK status (yellow-bang / error):" -f $pnpErrors.Count) -ForegroundColor Yellow
    foreach ($pe in $pnpErrors) {
        Write-Host ("         [{0}] {1} (Status={2}, Code={3})" -f $pe.class, $pe.friendly_name, $pe.status, $pe.problem_code) -ForegroundColor Yellow
    }
}

# --- 4. Hidden Performance Traps Check (Read-Only) ---
Write-Host ""
Write-Host "--- Hidden Performance Traps Check (Read-Only) ---" -ForegroundColor Yellow
$traps = @()

# 4a. Power Plan: AC PCIe ASPM, AC Min Processor State, AC USB Selective Suspend
$activePlan = Get-ActivePowerPlan
$usbSuspendAc = $null
if ($activePlan) {
    $activeGuid = $activePlan.Guid
    Write-Host ("  Active Power Plan: {0} ({1})" -f $activePlan.Name, $activeGuid) -ForegroundColor DarkGray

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

# 4b. Low C: Drive Free Space Trap (< 15% or < 20 GB)
if ($cSize -gt 0 -and ($cFree -lt 20 -or $cFreePct -lt 15)) {
    $traps += ("Low C: drive free space ({0} GB / {1}% free). SSDs lose SLC write cache and Windows/shader caches stutter when nearly full — run [7] Safe Storage Cleanup or free space above 15-20%." -f $cFree, $cFreePct)
}

# 4c. BIOS Age Check (> 2 years old)
if ($bios -and $bios.ReleaseDate -and ($bios.ReleaseDate -lt $now.AddYears(-2))) {
    $traps += ("BIOS version {0} is from {1} (>2 years old). Check your PC/motherboard vendor's official support page for newer firmware stability and security updates." -f $bios.SMBIOSBIOSVersion, $bios.ReleaseDate.ToString('yyyy-MM-dd'))
}

# 4d. GPU Driver Age (> 18 months) & Refresh Rate Mismatch Check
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

# 4e. Wi-Fi / Bluetooth / Chipset Aging Drivers (> 2 years) & Non-OK PnP Devices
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

# 4f. USB Power-Dropout Traps (MSPower_DeviceEnable on USB hubs/controllers + VID_0000 / Code 43 history)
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
            $cleanId = ($pi.InstanceName -replace '_0$', '').ToUpperInvariant()
            if ($usbHubIds.ContainsKey($cleanId) -and $pi.Enable -eq $true) {
                $usbPowerOffCount++
            }
        }
    }
} catch {}
if ($usbPowerOffCount -gt 0) {
    $traps += ("{0} USB Root Hub / Host Controller(s) have Windows power-off enabled (MSPower_DeviceEnable=True). If mice/keyboards drop out, run tools\usb-wifi-tune.ps1 or see docs\USB-AND-WIFI-HEALTH.md." -f $usbPowerOffCount)
}
if ($usbErrorDevices.Count -gt 0) {
    $traps += ("USB device error / Code 43 detected: {0}. Split high-draw peripherals across separate USB controllers and check docs\USB-AND-WIFI-HEALTH.md." -f (($usbErrorDevices | Select-Object -Unique) -join ', '))
}

# 4g. Orphaned OEM NDIS Packet Filters & Wi-Fi Power-Saving / Crash Checks
$oemFilterHits = @()
$wifiPowerWarnings = @()
$wifiCrashCount = 0
$wifiRecoveryCount = 0
try {
    $adapters = @(Get-NetAdapter -ErrorAction Stop | Where-Object { $_.Status -in @('Up', 'Disconnected') })
    $disabledSvcNames = @{}
    foreach ($sv in $servicesAll) {
        if ($sv.StartMode -eq 'Disabled' -or $sv.State -eq 'Stopped') {
            $disabledSvcNames[$sv.Name.ToLowerInvariant()] = $true
        }
    }
    foreach ($ad in $adapters) {
        $bindings = @(Get-NetAdapterBinding -Name $ad.Name -ErrorAction SilentlyContinue | Where-Object {
            $_.Enabled -and $_.ComponentID -match 'nt_rtf64|cfos|killer|bwc|smartbyte'
        })
        foreach ($b in $bindings) {
            $mismatchNote = ''
            if ($b.ComponentID -eq 'nt_rtf64' -and $ad.InterfaceDescription -notmatch 'Realtek') {
                $mismatchNote = ' (bound to non-Realtek adapter!)'
            }
            $oemFilterHits += [ordered]@{
                adapter      = $ad.Name
                description  = $ad.InterfaceDescription
                component_id = $b.ComponentID
                display_name = $b.DisplayName
            }
            $traps += ("OEM NDIS packet filter '{0}' ({1}) is bound to '{2}'{3}. Orphaned or aggressive packet-shaping filters can cause Wi-Fi/LAN ping spikes — review or unbind via tools\usb-wifi-tune.ps1." -f $b.ComponentID, $b.DisplayName, $ad.Name, $mismatchNote)
        }

        if ($ad.PhysicalMediaType -match '802\.11|Wireless' -or $ad.Name -like '*Wi-Fi*') {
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
    if ($wifiPowerWarnings.Count -gt 0) {
        $traps += ("Wi-Fi latency-sensitive power saving active ({0}). For lower gaming jitter, tune opt-in via tools\usb-wifi-tune.ps1." -f ($wifiPowerWarnings -join '; '))
    }

    $since = $now.AddDays(-7)
    $sysEvents = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; Id = @(5002, 5005); StartTime = $since } -MaxEvents 15 -ErrorAction SilentlyContinue | Where-Object {
        $_.ProviderName -match 'Netwtw|rtwlane|mtkwl|Qcamain'
    })
    $wifiCrashCount = $sysEvents.Count
    if ($wifiCrashCount -gt 0) {
        $traps += ("Detected {0} Wi-Fi adapter reset/crash event(s) (Event ID 5002/5005) in the last 7 days. Update Wi-Fi drivers (back up first!) and check docs\USB-AND-WIFI-HEALTH.md." -f $wifiCrashCount)
    }

    $wlanEvents = @(Get-WinEvent -FilterHashtable @{ LogName = 'Microsoft-Windows-WLAN-AutoConfig/Operational'; Id = @(4003, 10002); StartTime = $since } -MaxEvents 15 -ErrorAction SilentlyContinue)
    $wifiRecoveryCount = $wlanEvents.Count
    if ($wifiRecoveryCount -ge 3) {
        $traps += ("Detected {0} WLAN-AutoConfig disconnect/recovery events (ID 4003/10002) in the last 7 days — check Wi-Fi roaming aggressiveness and router 5 GHz channel." -f $wifiRecoveryCount)
    }
} catch {}

# 4h. GameDVR & Bing Search
$gdvr = (Get-ItemProperty 'HKCU:\System\GameConfigStore' -Name GameDVR_Enabled).GameDVR_Enabled
if ($gdvr -eq 1) {
    $traps += "Xbox GameDVR background capture is ON (GameDVR_Enabled=1). Disabling it avoids unnecessary GPU encoder overhead in games."
}
$bingSearch = (Get-ItemProperty 'HKCU:\Software\Policies\Microsoft\Windows\Explorer' -Name DisableSearchBoxSuggestions).DisableSearchBoxSuggestions
if ($bingSearch -ne 1) {
    $traps += "Start Menu Bing web search suggestions are enabled. Turning them off makes Start Menu search instant and private."
}

# 4i. External high-res display over HDMI check
$monitors = @(Get-CimInstance -Namespace root\wmi -ClassName WmiMonitorConnectionParams)
foreach ($m in $monitors) {
    if ($m.VideoOutputTechnology -eq 5) {
        $monCode = if ($m.InstanceName -match 'DISPLAY\\([^\\]+)\\') { $matches[1] } else { 'External Display' }
        $traps += "External monitor detected over HDMI ($monCode). If your monitor supports 120Hz-240Hz or G-Sync/FreeSync at 1440p/Ultrawide/4K, check whether a DisplayPort 1.4 / Mini-DP cable unlocks a higher refresh rate."
    }
}

# 4j. Read-Only Classic Win32 OEM Trialware Check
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
    Write-Host "  [OK] No common OEM power/driver/USB/Wi-Fi/capture/display traps detected!" -ForegroundColor Green
} else {
    foreach ($t in $traps) {
        Write-Host ("  [TIP] {0}" -f $t) -ForegroundColor Yellow
    }
}

# --- 5. Optional Sanitized JSON Snapshot ---
if ($SaveSnapshot -or $OutFile) {
    if (-not $OutFile) {
        $snapDir = Resolve-WritableDir -PreferredPath (Join-Path $RepoRoot 'snapshots') -FallbackLeaf 'snapshots' -Quiet
        $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
        $OutFile = Get-UniquePath -BasePath (Join-Path $snapDir "snapshot-$stamp") -Extension '.json'
    } else {
        $parentDir = Split-Path -Parent $OutFile
        if ($parentDir) { New-Item -ItemType Directory -Path $parentDir -Force | Out-Null }
    }

    $snapshot = [ordered]@{
        schema_version  = 3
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
            ram_total_gb      = $totalRam
            ram_free_gb       = $freeRam
            c_free_gb         = $cFree
            c_total_gb        = $cSize
            c_free_pct        = $cFreePct
            running_services  = $runningSvcCount
            appx_count        = $appxAll.Count
            startup_count     = $activeStartupCount
            startup_disabled  = $disabledStartupCount
        }
        nvidia_smi      = $nvTelemetry
        drivers         = @($driverRecords)
        pnp_errors      = @($pnpErrors)
        usb_wifi_health = [ordered]@{
            ac_usb_selective_suspend = $usbSuspendAc
            usb_hub_power_off_count  = $usbPowerOffCount
            usb_error_devices        = @($usbErrorDevices | Sort-Object -Unique)
            oem_ndis_filters         = @($oemFilterHits)
            wifi_power_warnings      = @($wifiPowerWarnings)
            wifi_crashes_7d          = $wifiCrashCount
            wifi_recoveries_7d       = $wifiRecoveryCount
        }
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
                name  = (Protect-SanitizedText -Text $_.TaskName)
                path  = (Protect-SanitizedText -Text $_.TaskPath)
                state = $_.State.ToString()
            }
        } | Sort-Object { $_.name })
        startup         = @($startupEntries | ForEach-Object {
            [ordered]@{
                name    = $_.Name
                scope   = $_.Scope
                enabled = $_.Enabled
            }
        } | Sort-Object { $_.name })
        win32_trialware = @($win32Trialware | Sort-Object -Unique)
        traps           = @($traps)
    }

    $json = Protect-SanitizedText -Text ($snapshot | ConvertTo-Json -Depth 6)
    Write-Utf8NoBomFile -Path $OutFile -Content $json
    Write-Host ""
    Write-Host ("  [SAVED] Sanitized offline snapshot written to: {0}" -f $OutFile) -ForegroundColor Green
    Write-Host "          (Contains no username, SID, IP, MAC, or serial numbers.)" -ForegroundColor DarkGray
}
