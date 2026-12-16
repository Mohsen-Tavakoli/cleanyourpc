<#
.SYNOPSIS
    CleanYourPC modular, 100% offline, read-only hardware & security hygiene audit checks.
.DESCRIPTION
    Dot-sourced by tools\audit.ps1. Never modifies the host OS and uses scoped try/catch
    blocks instead of global SilentlyContinue so permission limits and probe warnings are
    surfaced honestly.
#>

function Get-ModernStandbyInfo {
    $modernStandby = $false
    $hibernateAvail = $false
    $rawStates = @()
    try {
        $lines = @(powercfg /a 2>$null)
        $sectionCount = 0
        foreach ($ln in $lines) {
            $t = $ln.Trim()
            if (-not $t) { continue }
            # powercfg /a prints two section headers ending with ':':
            #   1) "The following sleep states are available on this system:"
            #   2) "The following sleep states are not available on this system:"
            # Stop immediately upon reaching the 2nd header (works across Windows locales too).
            if ($t.EndsWith(':')) {
                $sectionCount++
                if ($sectionCount -ge 2) { break }
                continue
            }
            if ($sectionCount -eq 1) {
                $rawStates += $t
                if ($t -match 'Standby\s*\(S0 Low Power Idle\)') {
                    $modernStandby = $true
                } elseif ($t -match '^Hibernate\b') {
                    $hibernateAvail = $true
                }
            }
        }
    } catch {}
    return [ordered]@{
        modern_standby        = $modernStandby
        hibernation_available = $hibernateAvail
        available_states      = @($rawStates)
    }
}

function Get-StorageSmartHealth {
    param([bool]$IsAdmin)
    $disks = @()
    $traps = @()
    $needsAdminForCounters = $false

    try {
        $phys = @(Get-PhysicalDisk -ErrorAction Stop)
        foreach ($d in $phys) {
            $rel = $null
            try {
                $rel = $d | Get-StorageReliabilityCounter -ErrorAction Stop
            } catch {}

            $wear = if ($rel -and $null -ne $rel.Wear) { [int]$rel.Wear } else { $null }
            $temp = if ($rel -and $null -ne $rel.Temperature -and [int]$rel.Temperature -gt 0) { [int]$rel.Temperature } else { $null }
            $rErr = if ($rel -and $null -ne $rel.ReadErrorsTotal) { [long]$rel.ReadErrorsTotal } else { $null }
            $wErr = if ($rel -and $null -ne $rel.WriteErrorsTotal) { [long]$rel.WriteErrorsTotal } else { $null }
            $pHrs = if ($rel -and $null -ne $rel.PowerOnHours) { [long]$rel.PowerOnHours } else { $null }

            if ($null -eq $wear -and $null -eq $temp -and $null -eq $rErr -and -not $IsAdmin) {
                $needsAdminForCounters = $true
            }

            $sizeGb = if ($d.Size) { [math]::Round($d.Size / 1GB, 1) } else { $null }
            $diskReason = $null
            if ($null -eq $wear -and $null -eq $rErr -and $null -eq $pHrs) {
                $diskReason = if (-not $IsAdmin) { 'Run as Administrator to read SSD wear, temp & SMART counters.' } else { 'Controller/driver does not expose extended SMART counters via Windows Storage API.' }
            }
            $disks += [ordered]@{
                friendly_name      = if ($d.FriendlyName) { $d.FriendlyName.Trim() } else { 'Unknown Disk' }
                media_type         = if ($d.MediaType) { "$($d.MediaType)" } else { 'Unspecified' }
                bus_type           = if ($d.BusType) { "$($d.BusType)" } else { 'Unknown' }
                size_gb            = $sizeGb
                health_status      = if ($d.HealthStatus) { "$($d.HealthStatus)" } else { 'Unknown' }
                wear_pct           = $wear
                temperature_c      = $temp
                read_errors_total  = $rErr
                write_errors_total = $wErr
                power_on_hours     = $pHrs
                unavailable_reason = $diskReason
            }

            $dLabel = if ($d.FriendlyName) { $d.FriendlyName.Trim() } else { 'Storage disk' }
            if ($d.HealthStatus -and "$($d.HealthStatus)" -ne 'Healthy') {
                $traps += ("Storage disk '{0}' reports HealthStatus='{1}'. Back up important files immediately!" -f $dLabel, $d.HealthStatus)
            }
            if ($null -ne $wear -and $wear -ge 80) {
                $traps += ("SSD '{0}' wear level is {1}% (>= 80%). Plan a backup and eventual drive replacement." -f $dLabel, $wear)
            }
            if ($null -ne $temp -and $temp -ge 70) {
                $traps += ("SSD '{0}' temperature is {1} C (>= 70 C). Check airflow or thermal pad contact." -f $dLabel, $temp)
            }
            if (($null -ne $rErr -and $rErr -gt 0) -or ($null -ne $wErr -and $wErr -gt 0)) {
                $traps += ("Storage disk '{0}' reports SMART media errors (ReadErrors={1}, WriteErrors={2}). Back up your data and monitor closely." -f $dLabel, $rErr, $wErr)
            }
        }
    } catch {
        return [ordered]@{
            disks          = @()
            requires_admin = (-not $IsAdmin)
            error          = $_.Exception.Message
            traps          = @()
        }
    }

    return [ordered]@{
        disks          = @($disks)
        requires_admin = $needsAdminForCounters
        error          = $null
        traps          = @($traps)
    }
}

function ConvertFrom-BatteryReportXml {
    param([string]$XmlText)
    if ([string]::IsNullOrWhiteSpace($XmlText)) { return $null }
    try {
        [xml]$doc = $XmlText
        $bats = @($doc.BatteryReport.Batteries.Battery)
        if ($bats.Count -eq 0) { return $null }
        $design = 0
        $full   = 0
        $cycles = 0
        $hasCyc = $false
        foreach ($b in $bats) {
            if (-not $b) { continue }
            $dVal = 0; $fVal = 0; $cVal = 0
            $hasD = ($b.DesignCapacity -and [int]::TryParse("$($b.DesignCapacity)".Trim(), [ref]$dVal) -and $dVal -gt 0)
            $hasF = ($b.FullChargeCapacity -and [int]::TryParse("$($b.FullChargeCapacity)".Trim(), [ref]$fVal) -and $fVal -gt 0)
            if ($hasD -and $hasF) {
                $design += $dVal
                $full   += $fVal
            }
            if ($b.CycleCount -and [int]::TryParse("$($b.CycleCount)".Trim(), [ref]$cVal) -and $cVal -gt 0) { $cycles += $cVal; $hasCyc = $true }
        }
        if ($design -gt 0 -and $full -gt 0) {
            return [ordered]@{
                design_capacity_mwh      = $design
                full_charge_capacity_mwh = $full
                health_pct               = [math]::Round((100.0 * $full / $design), 1)
                cycle_count              = $(if ($hasCyc) { $cycles } else { $null })
            }
        }
    } catch {}
    return $null
}

function Get-LaptopBatteryHealth {
    param([bool]$IsAdmin)
    $traps = @()
    $win32Bat = @()
    try {
        $win32Bat = @(Get-CimInstance Win32_Battery -ErrorAction Stop)
    } catch {}

    if ($win32Bat.Count -eq 0) {
        return [ordered]@{
            present            = $false
            requires_admin     = $false
            unavailable_reason = $null
            source             = $null
            traps              = @()
        }
    }

    $b0 = $win32Bat[0]
    $chargePct  = if ($null -ne $b0.EstimatedChargeRemaining) { [int]$b0.EstimatedChargeRemaining } else { $null }
    $designMwh  = $null
    $fullMwh    = $null
    $healthPct  = $null
    $cycleCnt   = $null
    $needsAdmin = $false
    $source     = $null

    try {
        $bStat = Get-CimInstance -Namespace root\wmi -ClassName BatteryStaticData -ErrorAction Stop | Select-Object -First 1
        $bFull = Get-CimInstance -Namespace root\wmi -ClassName BatteryFullChargedCapacity -ErrorAction Stop | Select-Object -First 1
        if ($bStat -and $bFull -and $bStat.DesignedCapacity -gt 0 -and $bFull.FullChargedCapacity -gt 0) {
            $designMwh = [int]$bStat.DesignedCapacity
            $fullMwh   = [int]$bFull.FullChargedCapacity
            $healthPct = [math]::Round((100.0 * $fullMwh / $designMwh), 1)
            $source    = 'wmi'
        }
        try {
            $bCyc = Get-CimInstance -Namespace root\wmi -ClassName BatteryCycleCount -ErrorAction Stop | Select-Object -First 1
            if ($bCyc -and $null -ne $bCyc.CycleCount -and [int]$bCyc.CycleCount -gt 0) {
                $cycleCnt = [int]$bCyc.CycleCount
            }
        } catch {}
    } catch {
        if (-not $IsAdmin) { $needsAdmin = $true }
    }

    # Zero-dependency fallback for Surface / Modern Standby laptops where root\wmi battery classes return empty
    if ($null -eq $healthPct) {
        $tmpXml = Join-Path ([System.IO.Path]::GetTempPath()) ("cyp-bat-{0}.xml" -f ([guid]::NewGuid().ToString('N')))
        try {
            $null = powercfg /batteryreport /xml /output "$tmpXml" 2>$null
            if ($LASTEXITCODE -eq 0 -and (Test-Path -LiteralPath $tmpXml)) {
                $xmlRaw = [System.IO.File]::ReadAllText($tmpXml)
                $parsed = ConvertFrom-BatteryReportXml -XmlText $xmlRaw
                if ($parsed) {
                    $designMwh  = $parsed.design_capacity_mwh
                    $fullMwh    = $parsed.full_charge_capacity_mwh
                    $healthPct  = $parsed.health_pct
                    if ($null -eq $cycleCnt -and $null -ne $parsed.cycle_count) { $cycleCnt = $parsed.cycle_count }
                    $needsAdmin = $false
                    $source     = 'powercfg-batteryreport'
                }
            }
        } catch {
        } finally {
            if (Test-Path -LiteralPath $tmpXml) { Remove-Item -LiteralPath $tmpXml -Force -ErrorAction SilentlyContinue }
        }
    }

    $unavailReason = $null
    if ($null -eq $healthPct) {
        if (-not $IsAdmin) {
            $needsAdmin = $true
            $unavailReason = 'Run as Administrator to read design vs. full-charge mWh battery capacity.'
        } else {
            $unavailReason = 'Battery capacity counters are not exposed by this firmware/driver.'
        }
    }

    if ($null -ne $healthPct -and $healthPct -lt 70.0) {
        $traps += ("Laptop battery health is degraded ({0}% of original design capacity: {1} / {2} mWh). Expect shorter battery life; consider battery replacement." -f $healthPct, $fullMwh, $designMwh)
    }

    return [ordered]@{
        present                  = $true
        charge_pct               = $chargePct
        design_capacity_mwh      = $designMwh
        full_charge_capacity_mwh = $fullMwh
        health_pct               = $healthPct
        cycle_count              = $cycleCnt
        requires_admin           = $needsAdmin
        source                   = $source
        unavailable_reason       = $unavailReason
        traps                    = @($traps)
    }
}

function Get-GpuCodecAdvisory {
    param(
        [array]$GpuRecords,
        [string]$CpuName = ''
    )
    $gpuNames = @($GpuRecords | ForEach-Object { "$($_.name)" } | Where-Object { $_ })
    if ($gpuNames.Count -eq 0) {
        return [ordered]@{
            av1_hw_decode  = $null
            vp9_hw_decode  = $null
            gpus_checked   = @()
            recommendation = ''
            traps          = @()
        }
    }

    # Known GPUs WITH native AV1 hardware decode (RTX 30/40/50, RX 6600+/7000/8000/9000 excl. Navi 24 6400/6500, Intel 11th+/Arc, Snapdragon X1)
    $av1CapableRegex = 'RTX\s*(30|40|50)\d{2}|RTX\s*A\d{3,4}|RTX\s*\d{4}\s*Ada|RX\s*(6[6-9]\d{2}|[789]\d{3})|Radeon\s*(660M|680M|740M|760M|780M|860M|880M|890M)|Intel\(R\)\s*Arc|Iris\(R\)\s*Xe|UHD\s*Graphics\s*7\d{2}|Adreno.*X1'
    # Ryzen 6000/7000/8000/9000 RDNA2/RDNA3 iGPUs also report as "AMD Radeon(TM) Graphics" and DO support AV1 HW decode
    $amdAv1CpuRegex  = 'Ryzen\s+[3579]\s+[6789]\d{3}|Ryzen\s+AI'
    # Known pre-AV1 GPUs (hardware-decode VP9/H.264 on Pascal+/Vega+/Kaby+/Ice Lake, except Maxwell GTX 970/980/980 Ti)
    $preAv1Regex     = 'GTX\s*(9|10|16)\d{2}|RTX\s*20\d{2}|GT\s*1030|TITAN\s*X|RX\s*(4|5)\d{2}|RX\s*5\d{3}|RX\s*6[45]00|Vega|Iris\(R\)\s*Plus|UHD\s*Graphics\s*6\d{2}|HD\s*Graphics'
    $noVp9Regex      = 'GTX\s*9(70|80)|TITAN\s*X\b'

    $hasAv1Hw = $false
    $hasKnownPreAv1 = $false
    $hasVp9Hw = $false
    foreach ($gn in $gpuNames) {
        if ($gn -match $av1CapableRegex) {
            $hasAv1Hw = $true
            $hasVp9Hw = $true
        } elseif ($gn -match 'Radeon\(TM\)\s*Graphics') {
            if ($CpuName -and $CpuName -match $amdAv1CpuRegex) {
                $hasAv1Hw = $true
                $hasVp9Hw = $true
            } elseif ($CpuName -and $CpuName -match 'Ryzen\s+[3579]\s+[2345]\d{3}') {
                $hasKnownPreAv1 = $true
                $hasVp9Hw = $true
            }
        } elseif ($gn -match $preAv1Regex) {
            $hasKnownPreAv1 = $true
            if ($gn -notmatch $noVp9Regex) { $hasVp9Hw = $true }
        }
    }

    $av1Result = if ($hasAv1Hw) { $true } elseif ($hasKnownPreAv1) { $false } else { $null }
    $vp9Result = if ($hasVp9Hw) { $true } elseif ($hasKnownPreAv1) { $false } else { $null }

    $traps = @()
    $rec = ''
    if ($av1Result -eq $false) {
        $rec = 'None of your detected GPUs support hardware AV1 decoding (they hardware-decode VP9/H.264). If YouTube 1080p60/4K streams stutter or drop frames on CPU, install enhanced-h264ify and check ONLY "Block AV1" so YouTube serves hardware-decoded VP9.'
        $traps += ("GPU AV1 hardware decode not detected ({0}): YouTube 1080p60/4K AV1 streams will software-decode on CPU and may drop frames. Tip: block AV1 only (keep VP9 enabled) so your GPU hardware-decodes smoothly." -f ($gpuNames -join ' + '))
    }

    return [ordered]@{
        av1_hw_decode  = $av1Result
        vp9_hw_decode  = $vp9Result
        gpus_checked   = @($gpuNames)
        recommendation = $rec
        traps          = @($traps)
    }
}

function Get-WifiEventHealth72h {
    param([datetime]$Now = (Get-Date))
    $since72 = $Now.AddHours(-72)
    $wlan4003 = 0
    $wlan10002 = 0
    $halt8000 = 0
    $fwCrash = 0
    $driverDisconnect = 0
    $traps = @()

    try {
        $sysEv = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; StartTime = $since72; Id = @(4003, 5002, 5005, 5007, 8000, 10002) } -MaxEvents 200 -ErrorAction Stop)
        foreach ($ev in $sysEv) {
            $prov = "$($ev.ProviderName)"
            if ($prov -eq 'Microsoft-Windows-WLAN-AutoConfig') {
                if ($ev.Id -eq 4003) { $wlan4003++ }
                elseif ($ev.Id -eq 10002) { $wlan10002++ }
            } elseif ($prov -match 'Netwtw|rtwlane|mtkwl|Qcamain|QcaWlan|athr|Killer') {
                if ($ev.Id -eq 8000) { $halt8000++ }
                elseif ($ev.Id -in @(5002, 5005, 5007)) { $fwCrash++ }
            }
        }
    } catch {}

    try {
        $opEv = @(Get-WinEvent -FilterHashtable @{ LogName = 'Microsoft-Windows-WLAN-AutoConfig/Operational'; StartTime = $since72; Id = @(8003) } -MaxEvents 100 -ErrorAction Stop)
        foreach ($ev in $opEv) {
            if ($ev.Message -match 'disconnected by the driver') { $driverDisconnect++ }
        }
    } catch {}

    if ($fwCrash -gt 0) {
        $traps += ("Detected {0} Wi-Fi firmware crash/reset event(s) (ID 5002/5005/5007) in the last 72 hours. Back up drivers via tools\driver-backup.ps1 and update your Wi-Fi driver." -f $fwCrash)
    }
    if ($wlan4003 -ge 2) {
        $traps += ("Detected {0} WLAN-AutoConfig limited-connectivity auto-recovery resets (Event 4003) in the last 72 hours (often triggered after sleep/hibernate wake). Check Wi-Fi driver version, WoWLAN offloads, and router 5 GHz channel." -f $wlan4003)
    }

    return [ordered]@{
        window_hours            = 72
        wlan_4003_count         = $wlan4003
        wlan_10002_count        = $wlan10002
        miniport_halt_8000_count = $halt8000
        firmware_crash_count    = $fwCrash
        driver_disconnect_count = $driverDisconnect
        total_events            = ($wlan4003 + $fwCrash + $halt8000)
        traps                   = @($traps)
    }
}

function Get-TaskManagerSummary {
    $topRam = @()
    $topCpu = @()
    $totalProcs = 0
    try {
        $procs = @(Get-Process -ErrorAction Stop)
        $totalProcs = $procs.Count
        $grouped = @($procs | Group-Object ProcessName | ForEach-Object {
            $sumWs  = ($_.Group | Measure-Object -Property WorkingSet64 -Sum).Sum
            $sumCpu = ($_.Group | Where-Object { $null -ne $_.CPU } | Measure-Object -Property CPU -Sum).Sum
            [PSCustomObject]@{
                name      = $_.Name
                instances = $_.Count
                ram_mb    = [math]::Round($sumWs / 1MB, 1)
                cpu_sec   = if ($null -ne $sumCpu) { [math]::Round($sumCpu, 1) } else { 0.0 }
            }
        })
        $topRam = @($grouped | Sort-Object ram_mb -Descending | Select-Object -First 5 | ForEach-Object {
            [ordered]@{ name = $_.name; instances = $_.instances; ram_mb = $_.ram_mb; cpu_sec = $_.cpu_sec }
        })
        $topCpu = @($grouped | Sort-Object cpu_sec -Descending | Select-Object -First 5 | ForEach-Object {
            [ordered]@{ name = $_.name; instances = $_.instances; cpu_sec = $_.cpu_sec; ram_mb = $_.ram_mb }
        })
    } catch {}

    return [ordered]@{
        total_processes = $totalProcs
        top_ram         = @($topRam)
        top_cpu         = @($topCpu)
    }
}

function Get-MultiAntivirusWarning {
    <#
    .SYNOPSIS
        Returns a read-only hygiene warning when Windows Security Center reports 2+ active AV products.
        Deduplicates case-insensitively and ignores passive Microsoft/Windows Defender when realtime protection is off.
    #>
    param(
        [object[]]$ActiveAntivirusNames = @(),
        $DefenderRealtimeProtection = $null
    )
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    $clean = @()
    foreach ($entry in @($ActiveAntivirusNames)) {
        if ($null -eq $entry) { continue }
        $trimmed = "$entry".Trim()
        if (-not $trimmed) { continue }
        if ($DefenderRealtimeProtection -eq $false -and $trimmed -match 'Windows Defender|Microsoft Defender') { continue }
        if ($seen.Add($trimmed)) {
            $clean += $trimmed
        }
    }
    if ($clean.Count -ge 2) {
        return ("Multiple active antivirus products reported by Windows Security Center ({0}). Running two real-time AV engines degrades CPU/disk responsiveness, or one entry may be an orphaned WMI registration from a previous uninstall — review installed AV apps and run the vendor removal tool if needed." -f ($clean -join ', '))
    }
    return $null
}

function Get-SecurityHygieneCheck {
    <#
    .SYNOPSIS
        100% read-only, privacy-scrubbed process & persistence anomaly scanner.
        Never kills processes and explicitly notes it does NOT replace dedicated antivirus.
    #>
    param([array]$StartupEntries = @())

    $masquerading = @()
    $unsignedTemp = @()
    $suspiciousScripts = @()
    $defenderWarnings = @()
    $activeAvNames = @()
    $traps = @()

    $winRoot = if ($env:SystemRoot) { $env:SystemRoot.TrimEnd('\').ToLowerInvariant() } else { 'c:\windows' }
    $sysBinNames = @('svchost', 'lsass', 'csrss', 'smss', 'services', 'winlogon', 'explorer', 'taskhostw', 'spoolsv', 'dllhost')
    $stagingRegex = '(?i)(\\AppData\\Local\\Temp\\|\\Windows\\Temp\\|\\Users\\Public\\|\\\$Recycle\.Bin\\)'
    # Avoid false positives on benign standalone "-WindowStyle Hidden": flag encoded commands, download-cradle/IEX, or hidden+execution combos
    $suspCmdRegex = '(?i)(-enc(odedcommand)?\s+[A-Za-z0-9+/=]{16,}|DownloadString\s*\(|Invoke-Expression|\bIEX\s*\(|-w(indowstyle)?\s+hidden.*(http|https|download|iex|frombase64|-enc))'

    function Format-RedactedIndicator {
        param([string]$Cmd)
        $indicators = @()
        if ($Cmd -match '(?i)-enc(odedcommand)?\s+[A-Za-z0-9+/=]{16,}') { $indicators += 'EncodedCommand(<REDACTED-BASE64>)' }
        if ($Cmd -match '(?i)DownloadString\s*\(') { $indicators += 'DownloadString' }
        if ($Cmd -match '(?i)(Invoke-Expression|\bIEX\s*\()') { $indicators += 'Invoke-Expression/IEX' }
        if ($Cmd -match '(?i)-w(indowstyle)?\s+hidden') { $indicators += 'HiddenWindow' }
        return ($indicators -join ' + ')
    }

    # 1 & 2 & 3a: Inspect running processes via Win32_Process (read-only)
    try {
        $wmiProcs = @(Get-CimInstance Win32_Process -ErrorAction Stop)
        $ancestorPids = @{}
        $procMap = @{}
        foreach ($wp in $wmiProcs) { $procMap[$wp.ProcessId] = $wp }
        $curPid = $PID
        for ($depth = 0; $depth -lt 6 -and $curPid -and $procMap.ContainsKey($curPid); $depth++) {
            $ancestorPids[$curPid] = $true
            $curPid = $procMap[$curPid].ParentProcessId
        }

        foreach ($p in $wmiProcs) {
            if ($ancestorPids.ContainsKey($p.ProcessId)) { continue }
            $pName = if ($p.Name) { $p.Name.Trim() } else { '' }
            $baseName = ($pName -replace '\.exe$', '').ToLowerInvariant()
            $exePath = if ($p.ExecutablePath) { $p.ExecutablePath.Trim() } else { '' }
            $cmdLine = if ($p.CommandLine) { $p.CommandLine.Trim() } else { '' }

            # 1. Masquerading Windows system binaries running outside C:\Windows\...
            if ($exePath -and ($sysBinNames -contains $baseName)) {
                $normPath = $exePath.ToLowerInvariant()
                $allowed = (
                    $normPath -eq "$winRoot\$baseName.exe" -or
                    $normPath -eq "$winRoot\system32\$baseName.exe" -or
                    $normPath -eq "$winRoot\syswow64\$baseName.exe"
                )
                if (-not $allowed) {
                    $masquerading += [ordered]@{
                        name = $pName
                        path = (Protect-SanitizedText -Text $exePath)
                    }
                }
            }

            # 2. Unsigned .exe running from staging/temp paths
            if ($exePath -and $exePath -match '\.exe$' -and $exePath -match $stagingRegex -and (Test-Path -LiteralPath $exePath)) {
                try {
                    $sig = Get-AuthenticodeSignature -LiteralPath $exePath -ErrorAction Stop
                    if ($sig.Status -ne 'Valid') {
                        $unsignedTemp += [ordered]@{
                            name       = $pName
                            path       = (Protect-SanitizedText -Text $exePath)
                            sig_status = "$($sig.Status)"
                        }
                    }
                } catch {}
            }

            # 3a. Encoded/hidden script hosts (store redacted indicator only — never leak raw tokens/base64 into shareable snapshots)
            if ($cmdLine -and $baseName -in @('powershell', 'pwsh', 'cmd', 'wscript', 'cscript', 'mshta') -and $cmdLine -match $suspCmdRegex) {
                $suspiciousScripts += [ordered]@{
                    source  = "process:$pName"
                    command = (Format-RedactedIndicator -Cmd $cmdLine)
                }
            }
        }
    } catch {}

    # 3b. Startup Run keys with encoded/hidden script patterns
    foreach ($st in $StartupEntries) {
        $val = if ($st.PSObject.Properties['Value'] -and $st.Value) { "$($st.Value)" } else { '' }
        if ($val -and $val -match $suspCmdRegex) {
            $suspiciousScripts += [ordered]@{
                source  = "startup:$($st.Name)"
                command = (Format-RedactedIndicator -Cmd $val)
            }
        }
    }

    # 3c. Enabled Scheduled Tasks with encoded/hidden script patterns
    try {
        $enTasks = @(Get-ScheduledTask -ErrorAction Stop | Where-Object { $_.State -ne 'Disabled' })
        foreach ($tk in $enTasks) {
            foreach ($act in @($tk.Actions)) {
                $exec = if ($act.PSObject.Properties['Execute']) { "$($act.Execute)" } else { '' }
                $args = if ($act.PSObject.Properties['Arguments']) { "$($act.Arguments)" } else { '' }
                $combined = "$exec $args".Trim()
                if ($combined -and $combined -match $suspCmdRegex) {
                    $suspiciousScripts += [ordered]@{
                        source  = ("task:{0}{1}" -f (Protect-SanitizedText -Text $tk.TaskPath), (Protect-SanitizedText -Text $tk.TaskName))
                        command = (Format-RedactedIndicator -Cmd $combined)
                    }
                }
            }
        }
    } catch {}

    # 4. Active Antivirus & Windows Defender Health + Broad Exclusion Check
    $hasActiveThirdPartyAv = $false
    $seenAv = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    try {
        $avProds = @(Get-CimInstance -Namespace root\SecurityCenter2 -ClassName AntiVirusProduct -ErrorAction Stop)
        foreach ($av in $avProds) {
            if (-not $av.displayName) { continue }
            $dName = $av.displayName.Trim()
            # Nibble 0xF000 == 0x1000 indicates active AV scanner (excludes Off 0x0000, Snoozed 0x2000, Expired 0x3000)
            $isEnabledAv = ($null -eq $av.productState) -or ((([int]$av.productState) -band 0xF000) -eq 0x1000)
            if ($isEnabledAv) {
                if ($seenAv.Add($dName)) {
                    $activeAvNames += $dName
                }
                if ($dName -notmatch 'Windows Defender|Microsoft Defender') {
                    $hasActiveThirdPartyAv = $true
                }
            }
        }
    } catch {}

    $hasThirdPartyAv = $hasActiveThirdPartyAv
    $defenderState = [ordered]@{
        active_antivirus    = @($activeAvNames)
        third_party_av      = $hasThirdPartyAv
        realtime_protection = $null
        signature_age_days  = $null
        broad_exclusions    = @()
    }

    try {
        $mp = Get-MpComputerStatus -ErrorAction Stop
        $defenderState.realtime_protection = [bool]$mp.RealTimeProtectionEnabled
        $defenderState.signature_age_days  = if ($null -ne $mp.AntivirusSignatureAge) { [int]$mp.AntivirusSignatureAge } else { $null }

        if (-not $hasThirdPartyAv) {
            if ($mp.RealTimeProtectionEnabled -eq $false) {
                $defenderWarnings += 'Windows Defender Real-Time Protection is OFF and no third-party antivirus was detected.'
            }
            if ($null -ne $mp.AntivirusSignatureAge -and [int]$mp.AntivirusSignatureAge -gt 7) {
                $defenderWarnings += ("Windows Defender virus definitions are {0} days old (> 7 days). Run Windows Security -> Check for updates." -f $mp.AntivirusSignatureAge)
            }
        }
    } catch {}

    $multiAvWarning = Get-MultiAntivirusWarning -ActiveAntivirusNames $activeAvNames -DefenderRealtimeProtection $defenderState.realtime_protection
    if ($multiAvWarning) {
        $defenderWarnings += $multiAvWarning
    }

    try {
        $pref = Get-MpPreference -ErrorAction Stop
        $broadList = @()
        foreach ($ex in @($pref.ExclusionPath)) {
            if (-not $ex) { continue }
            $norm = $ex.Trim().TrimEnd('\').ToLowerInvariant()
            if ($norm -in @('c:', 'd:', 'c:\users', 'c:\windows', 'c:\programdata') -or $norm -match '(\\appdata|\\temp|\\downloads)$') {
                $broadList += (Protect-SanitizedText -Text $ex)
            }
        }
        $defenderState.broad_exclusions = @($broadList)
        if ($broadList.Count -gt 0) {
            $defenderWarnings += ("Suspiciously broad Windows Defender ExclusionPath(s) detected: {0}. Review in Windows Security -> Virus & threat protection -> Exclusions." -f ($broadList -join ', '))
        }
    } catch {}

    if ($masquerading.Count -gt 0) {
        $traps += ("[SECURITY HYGIENE] {0} process(es) with Windows system names running outside C:\Windows: {1}. Inspect before trusting." -f $masquerading.Count, (($masquerading | ForEach-Object { "$($_.name) ($($_.path))" }) -join '; '))
    }
    if ($unsignedTemp.Count -gt 0) {
        $traps += ("[SECURITY HYGIENE] {0} unsigned executable(s) running from Temp/Public/Recycle.Bin: {1}." -f $unsignedTemp.Count, (($unsignedTemp | ForEach-Object { $_.name }) -join ', '))
    }
    if ($suspiciousScripts.Count -gt 0) {
        $traps += ("[SECURITY HYGIENE] {0} encoded/hidden script command(s) found across processes, startup, or scheduled tasks — review the Security Hygiene section." -f $suspiciousScripts.Count)
    }
    foreach ($dw in $defenderWarnings) {
        $traps += ("[SECURITY HYGIENE] {0}" -f $dw)
    }

    $totalAlerts = $masquerading.Count + $unsignedTemp.Count + $suspiciousScripts.Count + $defenderWarnings.Count

    return [ordered]@{
        disclaimer         = 'Read-only hygiene check (never kills processes; does not replace dedicated antivirus).'
        alert_count        = $totalAlerts
        masquerading_bins  = @($masquerading)
        unsigned_staging   = @($unsignedTemp)
        suspicious_scripts = @($suspiciousScripts)
        defender           = $defenderState
        defender_warnings  = @($defenderWarnings)
        traps              = @($traps)
    }
}

function Get-CpuLiveTelemetry {
    <#
    .SYNOPSIS
        Read-only live CPU load, clock speed, and best-effort ACPI thermal zone telemetry.
    .DESCRIPTION
        Uses stock Windows CIM/WMI only (zero kernel drivers). Honestly reports $null for
        unavailable sensors; per-core CPU temps, package wattage (RAPL), and motherboard
        fan RPMs require a sensor utility such as HWiNFO64.
    #>
    param($CpuObj = $null)

    $cpuName = if ($CpuObj -and $CpuObj.Name) { $CpuObj.Name.Trim() } else { '' }
    $cores   = if ($CpuObj -and $null -ne $CpuObj.NumberOfCores) { [int]$CpuObj.NumberOfCores } else { $null }
    $logical = if ($CpuObj -and $null -ne $CpuObj.NumberOfLogicalProcessors) { [int]$CpuObj.NumberOfLogicalProcessors } else { $null }
    $baseMhz = if ($CpuObj -and $null -ne $CpuObj.MaxClockSpeed -and [int]$CpuObj.MaxClockSpeed -gt 0) { [int]$CpuObj.MaxClockSpeed } else { $null }
    $curMhz  = if ($CpuObj -and $null -ne $CpuObj.CurrentClockSpeed -and [int]$CpuObj.CurrentClockSpeed -gt 0) { [int]$CpuObj.CurrentClockSpeed } else { $null }
    $loadPct = if ($CpuObj -and $null -ne $CpuObj.LoadPercentage) { [int]$CpuObj.LoadPercentage } else { $null }

    $perfPct = $null
    $estMhz  = $curMhz
    try {
        $perf = Get-CimInstance Win32_PerfFormattedData_Counters_ProcessorInformation -Filter "Name='_Total'" -ErrorAction Stop | Select-Object -First 1
        if ($perf) {
            if ($null -ne $perf.PercentProcessorPerformance -and [double]$perf.PercentProcessorPerformance -gt 0) {
                $perfPct = [math]::Round([double]$perf.PercentProcessorPerformance, 1)
                if ($baseMhz) {
                    $estMhz = [int][math]::Round($baseMhz * ($perfPct / 100.0))
                }
            }
            if ($null -eq $loadPct -and $null -ne $perf.PercentProcessorUtility) {
                $loadPct = [int][math]::Min(100, [math]::Round([double]$perf.PercentProcessorUtility))
            }
        }
    } catch {}

    # Best-effort ACPI thermal zone reading (often requires Admin; many desktops omit CPU die temp from ACPI)
    $acpiTempC = $null
    try {
        $zones = @(Get-CimInstance -Namespace root\wmi -ClassName MSAcpi_ThermalZoneTemperature -ErrorAction Stop)
        $validTemps = @()
        foreach ($z in $zones) {
            if ($null -ne $z.CurrentTemperature -and [double]$z.CurrentTemperature -gt 0) {
                $c = [math]::Round(([double]$z.CurrentTemperature / 10.0) - 273.15, 1)
                if ($c -ge 5.0 -and $c -le 125.0) {
                    $validTemps += $c
                }
            }
        }
        if ($validTemps.Count -gt 0) {
            $acpiTempC = ($validTemps | Measure-Object -Maximum).Maximum
        }
    } catch {}

    return [ordered]@{
        name               = $cpuName
        cores              = $cores
        logical_processors = $logical
        load_pct           = $loadPct
        base_clock_mhz     = $baseMhz
        current_clock_mhz  = $curMhz
        est_clock_mhz      = $estMhz
        perf_pct           = $perfPct
        acpi_temp_c        = $acpiTempC
    }
}

function ConvertFrom-NvidiaSmiLine {
    <#
    .SYNOPSIS
        Parses a 7- or 8-column nvidia-smi CSV line (name, temp, fan, power draw, power limit, util, pstate[, sw thermal throttle]).
    #>
    param([string]$CsvLine)

    if ([string]::IsNullOrWhiteSpace($CsvLine)) { return $null }
    $parts = @($CsvLine -split ',\s*')
    if ($parts.Count -lt 7) { return $null }

    function Convert-NvField {
        param([string]$Raw)
        if ($null -eq $Raw) { return $null }
        $t = $Raw.Trim()
        if (-not $t -or $t -match '^\[?(N/A|Not Supported|Unknown Error|Insufficient Permissions)\]?$') { return $null }
        return $t
    }

    $gpuName = Convert-NvField -Raw $parts[0]
    if (-not $gpuName) { return $null }

    return [ordered]@{
        name            = $gpuName
        temp_c          = (Convert-NvField -Raw $parts[1])
        fan_speed_pct   = (Convert-NvField -Raw $parts[2])
        power_draw_w    = (Convert-NvField -Raw $parts[3])
        power_limit_w   = (Convert-NvField -Raw $parts[4])
        utilization_pct = (Convert-NvField -Raw $parts[5])
        pstate          = (Convert-NvField -Raw $parts[6])
        thermal_throttl = $(if ($parts.Count -ge 8) { Convert-NvField -Raw $parts[7] } else { $null })
    }
}

function Get-NvidiaGpuTelemetry {
    $nvSmi = Get-Command nvidia-smi.exe -ErrorAction SilentlyContinue
    if (-not $nvSmi) { return $null }

    # Prefer modern R535+ clocks_event_reasons, fall back to legacy clocks_throttle_reasons, then 7-column query
    $queries = @(
        'name,temperature.gpu,fan.speed,power.draw,power.limit,utilization.gpu,pstate,clocks_event_reasons.sw_thermal_slowdown',
        'name,temperature.gpu,fan.speed,power.draw,power.limit,utilization.gpu,pstate,clocks_throttle_reasons.sw_thermal_slowdown',
        'name,temperature.gpu,fan.speed,power.draw,power.limit,utilization.gpu,pstate'
    )
    foreach ($q in $queries) {
        try {
            $rawLines = @(& $nvSmi.Source "--query-gpu=$q" --format=csv,noheader,nounits 2>$null)
            if ($LASTEXITCODE -ne 0) { continue }
            $nvLine = $rawLines | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -First 1
            if ($nvLine) {
                $parsed = ConvertFrom-NvidiaSmiLine -CsvLine $nvLine
                if ($parsed) { return $parsed }
            }
        } catch {}
    }
    return $null
}

function Get-NvidiaGpuTraps {
    param($NvidiaTelemetry)
    $traps = @()
    if (-not $NvidiaTelemetry) { return @($traps) }

    function Convert-InvariantDouble {
        param($Val)
        if ($null -eq $Val) { return $null }
        $parsed = 0.0
        if ([double]::TryParse("$Val".Trim(), [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$parsed)) {
            return $parsed
        }
        return $null
    }

    $gName   = if ($NvidiaTelemetry.name) { $NvidiaTelemetry.name } else { 'NVIDIA GPU' }
    $tempNum = Convert-InvariantDouble -Val $NvidiaTelemetry.temp_c
    $fanNum  = Convert-InvariantDouble -Val $NvidiaTelemetry.fan_speed_pct
    $utilNum = Convert-InvariantDouble -Val $NvidiaTelemetry.utilization_pct

    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    $tempTxt = if ($null -ne $tempNum) { $tempNum.ToString($inv) } else { $null }
    $fanTxt  = if ($null -ne $fanNum)  { $fanNum.ToString($inv) }  else { $null }
    $utilTxt = if ($null -ne $utilNum) { $utilNum.ToString($inv) } else { $null }

    if ($NvidiaTelemetry.thermal_throttl -and "$($NvidiaTelemetry.thermal_throttl)".Trim() -eq 'Active') {
        $tLbl = if ($null -ne $tempTxt) { " at $tempTxt C" } else { '' }
        $traps += ("NVIDIA GPU thermal throttling is ACTIVE ({0}{1}). Check airflow, dust buildup, fan curve, or dried thermal paste." -f $gName, $tLbl)
    } elseif ($null -ne $tempNum -and $tempNum -ge 83) {
        $traps += ("NVIDIA GPU temperature is elevated ({0} at {1} C). Check airflow, dust, or thermal paste (use HWiNFO64 to log temps & fan RPM)." -f $gName, $tempTxt)
    }

    if ($null -ne $fanNum -and $fanNum -ge 80 -and $null -ne $utilNum -and $utilNum -le 15) {
        $tLbl = if ($null -ne $tempTxt) { ", $tempTxt C" } else { '' }
        $traps += ("NVIDIA GPU fan is running high ({0}%) despite low GPU load ({1}%{2}). Check fan curve, dust buildup, or dried thermal paste." -f $fanTxt, $utilTxt, $tLbl)
    }

    return @($traps)
}

function Resolve-DriverHealthRecords {
    <#
    .SYNOPSIS
        Classifies and deduplicates signed hardware drivers (filtering pre-1990 INF stub dates,
        collapsing duplicate Chipset .inf packages, and adding Surface/OEM Windows Update guidance).
    #>
    param(
        [AllowEmptyCollection()][array]$RawDrivers = @(),
        [datetime]$Now = (Get-Date),
        [bool]$IsSurfaceOem = $false
    )

    $hasAx200 = @($RawDrivers | Where-Object { $_.DeviceName -match 'AX200' }).Count -gt 0
    $seenDriverKeys = @{}
    $records = @()

    foreach ($d in $RawDrivers) {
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

        $verStr = if ($d.DriverVersion) { "$($d.DriverVersion)".Trim() } else { 'unknown' }
        $infStr = if ($d.InfName) { "$($d.InfName)".Trim().ToLowerInvariant() } else { '' }
        $dedup = ("{0}|{1}|{2}" -f $role, $dName, $verStr).ToLowerInvariant()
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

        $maxAgeCutoff = if ($role -eq 'GPU') { $Now.AddMonths(-18) } else { $Now.AddYears(-2) }
        $status   = 'OK'
        $guidance = ''
        if ($dtStr -in @('2006-06-20', '2006-06-21') -and $verStr -like '10.0.*') {
            $status = 'Inbox (Windows)'
        } elseif ($dtObj -and $dtObj.Year -lt 1990) {
            # Intel chipset INF stubs intentionally use 1968-07-17 (Intel founding date) or epoch placeholders
            $status   = 'Stub (Chipset)'
            $guidance = 'Vendor INF placeholder date (not an actual driver age).'
        } elseif ($dtObj -and $dtObj -lt $maxAgeCutoff) {
            if ($IsSurfaceOem) {
                $status   = 'OEM-Managed (Windows Update)'
                $guidance = 'Surface drivers ship via Windows Update (Optional Updates) / Surface Driver Pack — ignore date-only age if Windows Update is current.'
            } else {
                $status = if ($role -eq 'GPU') { 'AGING (>18m)' } else { 'AGING (>2y)' }
            }
        }

        if ($role -eq 'GPU' -and $dName -match 'GTX\s*10[5678]0|GT\s*1030|TITAN X.*Pascal|TITAN Xp') {
            $guidance = 'NVIDIA Pascal (GTX 10-series): R580 branch is the final Game Ready series; leave HAGS Off.'
        } elseif ($role -eq 'Wi-Fi' -and $dName -match 'AX200') {
            $guidance = 'Intel AX200 Wi-Fi: recommended final Wi-Fi branch is 24.20.2.1.'
        } elseif ($role -eq 'Bluetooth' -and $hasAx200 -and $dName -match 'Intel.*Wireless Bluetooth') {
            $guidance = 'Intel AX200 Bluetooth: 24.10.0.4 is the final EOL Bluetooth branch for AX200.'
        } elseif (-not $guidance -and $status -like 'AGING*') {
            $guidance = 'Back up drivers via tools\driver-backup.ps1 before updating from official vendor support.'
        }

        $records += [ordered]@{
            role           = $role
            device         = $dName
            manufacturer   = if ($d.Manufacturer) { $d.Manufacturer.Trim() } else { 'Unknown' }
            driver_version = $verStr
            driver_date    = $dtStr
            inf_name       = $infStr
            status         = $status
            guidance       = $guidance
            device_count   = 1
        }
    }

    # Collapse repeated Chipset sub-devices sharing the same INF + version (e.g., 5x Intel Dynamic Tuning or 4x Serial IO)
    $finalRecords = @()
    $chipsetGroups = @{}
    foreach ($rec in $records) {
        if ($rec.role -eq 'Chipset' -and $rec.inf_name) {
            $gk = ("{0}|{1}|{2}" -f $rec.inf_name, $rec.driver_version, $rec.status).ToLowerInvariant()
            if (-not $chipsetGroups.ContainsKey($gk)) {
                $chipsetGroups[$gk] = [System.Collections.ArrayList]@()
            }
            [void]$chipsetGroups[$gk].Add($rec)
        } else {
            $finalRecords += $rec
        }
    }
    foreach ($gk in $chipsetGroups.Keys) {
        $grp = @($chipsetGroups[$gk])
        if ($grp.Count -eq 1) {
            $finalRecords += $grp[0]
        } else {
            $first = $grp[0]
            $label = $first.device
            if ($label -match 'Intel\(R\)\s+Dynamic Tuning') {
                $label = 'Intel(R) Dynamic Tuning Framework'
            } elseif ($label -match 'Intel\(R\)\s+Serial IO') {
                $label = 'Intel(R) Serial IO Host Controllers'
            }
            $finalRecords += [ordered]@{
                role           = $first.role
                device         = ("{0} (x{1} devices)" -f $label, $grp.Count)
                manufacturer   = $first.manufacturer
                driver_version = $first.driver_version
                driver_date    = $first.driver_date
                inf_name       = $first.inf_name
                status         = $first.status
                guidance       = $first.guidance
                device_count   = $grp.Count
            }
        }
    }

    return @($finalRecords | Sort-Object { $_.role }, { $_.device })
}

function ConvertFrom-NetshWlanInterfaces {
    <#
    .SYNOPSIS
        Parses `netsh wlan show interfaces` output into connected state, signal %, channel, and band.
        Optionally scopes parsing to a specific Windows interface name (e.g., "Wi-Fi").
    #>
    param(
        [AllowEmptyCollection()][string[]]$Lines = @(),
        [string]$InterfaceName = ''
    )

    $connected = $false
    $signalPct = $null
    $channel   = $null
    $band      = $null
    $inTarget  = [string]::IsNullOrWhiteSpace($InterfaceName)
    $foundAny  = $false

    foreach ($ln in $Lines) {
        if (-not $ln) { continue }
        if ($ln -match '^\s*Name\s*:\s*(.+)$') {
            $curIf = $matches[1].Trim()
            if (-not [string]::IsNullOrWhiteSpace($InterfaceName)) {
                if ($foundAny) { break }
                $inTarget = ($curIf -ieq $InterfaceName)
                if ($inTarget) { $foundAny = $true }
            } else {
                if ($foundAny) { break }
                $foundAny = $true
            }
            continue
        }
        if (-not $inTarget) { continue }
        if ($ln -match '^\s*State\s*:\s*(.+)$') {
            if ($matches[1].Trim() -ieq 'connected') { $connected = $true }
        } elseif ($ln -match '^\s*Signal\s*:\s*(\d+)\s*%') {
            $signalPct = [int]$matches[1]
        } elseif ($ln -match '^\s*Channel\s*:\s*(\d+)') {
            $channel = [int]$matches[1]
        } elseif ($ln -match '^\s*Band\s*:\s*(.+)$') {
            $band = $matches[1].Trim()
        }
    }

    if (-not $band -and $null -ne $channel) {
        $band = if ($channel -ge 36) { '5 GHz' } else { '2.4 GHz' }
    }
    $isHighBand = ($band -match '5\s*GHz|6\s*GHz') -or ($null -ne $channel -and $channel -ge 36)

    return [ordered]@{
        connected    = $connected
        signal_pct   = $signalPct
        channel      = $channel
        band         = $band
        is_high_band = [bool]$isHighBand
    }
}

function Format-AgingDriverTrap {
    <#
    .SYNOPSIS
        Formats an aging Wi-Fi / Bluetooth / Chipset driver trap without duplicating driver-backup guidance.
    #>
    param(
        [Parameter(Mandatory = $true)]
        $DriverRecord
    )
    $rawGuidance = $null
    if ($DriverRecord -is [System.Collections.IDictionary]) {
        if ($DriverRecord.Contains('guidance')) { $rawGuidance = $DriverRecord['guidance'] }
    } elseif ($null -ne $DriverRecord.PSObject.Properties['guidance']) {
        $rawGuidance = $DriverRecord.guidance
    }
    $guidance = if ($null -ne $rawGuidance) { "$rawGuidance".Trim() } else { '' }
    if ($guidance -match 'driver-backup\.ps1') {
        $tail = $guidance
    } elseif ($guidance) {
        $tail = "Back up drivers first via tools\driver-backup.ps1 before updating. $guidance"
    } else {
        $tail = 'Back up drivers first via tools\driver-backup.ps1 before updating.'
    }
    return ("{0} driver '{1}' (v{2}) is from {3} (>2 years old). {4}" -f $DriverRecord.role, $DriverRecord.device, $DriverRecord.driver_version, $DriverRecord.driver_date, $tail)
}

function Get-WifiLinkQuality {
    param([string]$InterfaceName = '')
    try {
        $raw = @(netsh wlan show interfaces 2>$null)
        if ($LASTEXITCODE -eq 0 -and $raw.Count -gt 0) {
            return (ConvertFrom-NetshWlanInterfaces -Lines $raw -InterfaceName $InterfaceName)
        }
    } catch {}
    return [ordered]@{
        connected    = $false
        signal_pct   = $null
        channel      = $null
        band         = $null
        is_high_band = $false
    }
}
