<#
.SYNOPSIS
    CleanYourPC — Opt-In, Fully Backed-Up & Reversible USB Dropout & Wi-Fi Low-Jitter Tuner.
.DESCRIPTION
    100% offline, brand-agnostic, and 1-click reversible via `tools\restore.ps1`.
    Inspects the local PC before touching anything and dynamically validates every Wi-Fi
    driver property against the adapter's `ValidRegistryValues` and `ValidDisplayValues`:
      1. Disables "Allow the computer to turn off this device to save power" (MSPower_DeviceEnable)
         on USB Root Hubs, USB Host Controllers, USB HID peripherals, and the active Wi-Fi adapter.
      2. Unbinds orphaned OEM NDIS packet-shaping filters (e.g., nt_rtf64, Killer/cFos/SmartByte)
         from the active Wi-Fi adapter (or mismatched non-Realtek adapters).
      3. Applies low-jitter Wi-Fi advanced properties when supported by the adapter driver:
         MIMO Power Save Mode -> No SMPS, Packet Coalescing -> Disabled, Prefer 5GHz (preserving 6GHz), Lowest Roaming.
      4. Optional DNS switcher (-DnsMode AutoBest | CloudflareGoogle | GoogleCloudflare | Quad9 | DHCP),
         off by default (-DnsMode Keep) so your current DNS is untouched unless explicitly requested.
         Supports -BenchmarkDns (optional live IPv4/IPv6 latency probe; gracefully skipped offline)
         and -EnableDoH (native Windows 11 Build >= 22000 DNS-over-HTTPS AutoUpgrade, backed up & reversible).
         Records exact DHCP vs. Static mode separately for IPv4 and IPv6 so restore never hardcodes DHCP IPs.
.PARAMETER DryRun
    Preview every detected USB/Wi-Fi change without writing backups or modifying the system.
.PARAMETER Apply
    Non-interactively back up and apply detected changes (for AI agents after explicit user confirmation).
.PARAMETER AdapterName
    Optional Wi-Fi adapter name (auto-detects active wireless adapter if omitted).
.PARAMETER SkipUsbPower
    Skip MSPower_DeviceEnable changes on USB hubs/controllers/HID/Wi-Fi.
.PARAMETER SkipNdisFilters
    Skip unbinding orphaned OEM NDIS filters.
.PARAMETER SkipWifiProps
    Skip Wi-Fi advanced property tuning.
.PARAMETER DnsMode
    Keep (default, leaves DNS untouched), AutoBest (benchmarks & picks fastest, Cloudflare fallback offline),
    CloudflareGoogle, GoogleCloudflare, Quad9, or DHCP.
.PARAMETER BenchmarkDns
    Run an optional live IPv4/IPv6 latency benchmark across Cloudflare, Google, and Quad9 (gracefully skipped offline).
.PARAMETER EnableDoH
    Enable native Windows 11 DNS-over-HTTPS (AutoUpgrade) for the selected DNS servers (backed up & reversible).
.PARAMETER IncludeUsbOnModernStandby
    Opt-in override to include USB Root Hub / Host Controller power-off tweaks on Modern Standby (S0ix) laptops.
.PARAMETER ForceWifiBandTuning
    Opt-in override to apply Preferred Band and Roaming Aggressiveness tweaks even on a strong, drop-free 5/6 GHz Wi-Fi link.
#>
param(
    [switch]$DryRun,
    [switch]$Apply,
    [string]$AdapterName,
    [switch]$SkipUsbPower,
    [switch]$SkipNdisFilters,
    [switch]$SkipWifiProps,
    [ValidateSet('Keep', 'AutoBest', 'CloudflareGoogle', 'GoogleCloudflare', 'Quad9', 'DHCP')]
    [string]$DnsMode = 'Keep',
    [switch]$BenchmarkDns,
    [switch]$EnableDoH,
    [switch]$IncludeUsbOnModernStandby,
    [switch]$ForceWifiBandTuning
)

$ErrorActionPreference = 'Continue'
. (Join-Path $PSScriptRoot 'lib\common.ps1')
. (Join-Path $PSScriptRoot 'lib\audit-checks.ps1')

$RepoRoot           = Get-CleanYourPCRepoRoot
$CleanYourPCVersion = Get-CleanYourPCVersion
$isAdmin            = Test-IsAdministrator
$osObj              = $null
try {
    $osObj = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
} catch {
    Write-Host ("  [ERROR] Core Windows CIM/WMI access unavailable ({0})." -f $_.Exception.Message) -ForegroundColor Red
    Write-Host "          Run tools\usb-wifi-tune.ps1 in a normal or Administrator PowerShell (outside restricted sandboxes)." -ForegroundColor Yellow
    exit 1
}
$osBuild       = if ($osObj) { [int]$osObj.BuildNumber } else { 0 }
$powerPlatform = Get-ModernStandbyInfo
$isModernStdby = [bool]$powerPlatform.modern_standby

$script:DohTemplateMap = @{
    '1.1.1.1'              = 'https://cloudflare-dns.com/dns-query'
    '1.0.0.1'              = 'https://cloudflare-dns.com/dns-query'
    '2606:4700:4700::1111' = 'https://cloudflare-dns.com/dns-query'
    '2606:4700:4700::1001' = 'https://cloudflare-dns.com/dns-query'
    '8.8.8.8'              = 'https://dns.google/dns-query'
    '8.8.4.4'              = 'https://dns.google/dns-query'
    '2001:4860:4860::8888' = 'https://dns.google/dns-query'
    '2001:4860:4860::8844' = 'https://dns.google/dns-query'
    '9.9.9.9'              = 'https://dns.quad9.net/dns-query'
    '149.112.112.112'      = 'https://dns.quad9.net/dns-query'
    '2620:fe::fe'          = 'https://dns.quad9.net/dns-query'
    '2620:fe::9'           = 'https://dns.quad9.net/dns-query'
}

function Invoke-DnsLatencyBenchmark {
    Write-Host "  [DNS Benchmark] Testing IPv4 & IPv6 resolver latency (Cloudflare / Google / Quad9)..." -ForegroundColor Cyan
    # Pre-load DnsClient module before timing so the first provider does not pay cold-load latency (~400ms)
    Import-Module DnsClient -ErrorAction SilentlyContinue | Out-Null
    try { $null = Resolve-DnsName -Name 'example.com' -Server '1.1.1.1' -DnsOnly -NoHostsFile -QuickTimeout -ErrorAction SilentlyContinue } catch {}

    $providers = @(
        @{ Name = 'CloudflareGoogle'; Provider = 'Cloudflare'; PairDesc = '1.1.1.1 + 8.8.8.8'; Label = 'Cloudflare (1.1.1.1)'; V4 = '1.1.1.1'; V6 = '2606:4700:4700::1111' },
        @{ Name = 'GoogleCloudflare'; Provider = 'Google';     PairDesc = '8.8.8.8 + 1.1.1.1'; Label = 'Google     (8.8.8.8)'; V4 = '8.8.8.8'; V6 = '2001:4860:4860::8888' },
        @{ Name = 'Quad9';            Provider = 'Quad9';      PairDesc = '9.9.9.9 + 149.112.112.112'; Label = 'Quad9      (9.9.9.9)'; V4 = '9.9.9.9'; V6 = '2620:fe::fe' }
    )
    $results = @()
    foreach ($p in $providers) {
        $v4Times = @()
        foreach ($dom in @('cloudflare.com', 'microsoft.com', 'github.com')) {
            $sw = [System.Diagnostics.Stopwatch]::StartNew()
            try {
                $null = Resolve-DnsName -Name $dom -Server $p.V4 -DnsOnly -NoHostsFile -QuickTimeout -ErrorAction Stop
                $sw.Stop()
                $v4Times += [int]$sw.ElapsedMilliseconds
            } catch {
                $sw.Stop()
            }
        }
        $v6Ms = $null
        $sw6 = [System.Diagnostics.Stopwatch]::StartNew()
        try {
            $null = Resolve-DnsName -Name 'cloudflare.com' -Server $p.V6 -DnsOnly -NoHostsFile -QuickTimeout -ErrorAction Stop
            $sw6.Stop()
            $v6Ms = [int]$sw6.ElapsedMilliseconds
        } catch {
            $sw6.Stop()
        }
        $medV4 = $null
        if ($v4Times.Count -gt 0) {
            $sorted = @($v4Times | Sort-Object)
            $medV4 = $sorted[[math]::Floor($sorted.Count / 2)]
        }
        $v4Txt = if ($null -ne $medV4) { "${medV4} ms" } else { 'offline/timeout' }
        $v6Txt = if ($null -ne $v6Ms) { "${v6Ms} ms" } else { 'n/a' }
        Write-Host ("    {0}  |  IPv4 median: {1,-15}  |  IPv6: {2}" -f $p.Label, $v4Txt, $v6Txt) -ForegroundColor Gray
        $results += [PSCustomObject]@{ Name = $p.Name; Provider = $p.Provider; PairDesc = $p.PairDesc; AvgV4 = $medV4; V6Ms = $v6Ms }
    }
    $valid = @($results | Where-Object { $null -ne $_.AvgV4 } | Sort-Object AvgV4)
    if ($valid.Count -gt 0) {
        Write-Host ("    Fastest detected: {0} ({1} ms) -> preset '{2}' ({3})" -f $valid[0].Provider, $valid[0].AvgV4, $valid[0].Name, $valid[0].PairDesc) -ForegroundColor Green
        return $valid[0].Name
    }
    Write-Host "    [INFO] No live DNS responses (PC appears offline). Defaulting to CloudflareGoogle." -ForegroundColor DarkGray
    return 'CloudflareGoogle'
}

function Get-DohBackupEntries {
    param([string[]]$Servers)
    $entries = @()
    if (-not (Get-Command Get-DnsClientDohServerAddress -ErrorAction SilentlyContinue)) {
        return [PSCustomObject]@{ Ok = $false; Entries = @(); Error = 'Get-DnsClientDohServerAddress cmdlet unavailable' }
    }
    $existingMap = @{}
    try {
        foreach ($row in @(Get-DnsClientDohServerAddress -ErrorAction Stop)) {
            if ($row.ServerAddress) { $existingMap[$row.ServerAddress.ToLowerInvariant()] = $row }
        }
    } catch {
        # Never fabricate Existed=$false on read error (would delete built-in Win11 DoH templates on rollback)
        return [PSCustomObject]@{ Ok = $false; Entries = @(); Error = $_.Exception.Message }
    }
    foreach ($srv in $Servers) {
        if (-not $srv) { continue }
        $k = $srv.ToLowerInvariant()
        if ($existingMap.ContainsKey($k)) {
            $e = $existingMap[$k]
            $entries += [ordered]@{
                ServerAddress      = $srv
                Existed            = $true
                DohTemplate        = "$($e.DohTemplate)"
                AutoUpgrade        = [bool]$e.AutoUpgrade
                AllowFallbackToUdp = [bool]$e.AllowFallbackToUdp
            }
        } else {
            $entries += [ordered]@{
                ServerAddress      = $srv
                Existed            = $false
                DohTemplate        = if ($script:DohTemplateMap.ContainsKey($k)) { $script:DohTemplateMap[$k] } else { '' }
                AutoUpgrade        = $false
                AllowFallbackToUdp = $true
            }
        }
    }
    return [PSCustomObject]@{ Ok = $true; Entries = @($entries); Error = $null }
}

function Get-AdapterDnsState {
    param($Adapter)
    $guid = if ($Adapter.InterfaceGuid) { $Adapter.InterfaceGuid } else { '' }
    $v4Mode = 'DHCP'; $v4Servers = @()
    $v6Mode = 'DHCP'; $v6Servers = @()
    if ($guid) {
        $v4Key = "HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces\$guid"
        $v4State = Get-RegValueState -Path $v4Key -Name 'NameServer'
        if ($v4State.HasValue -and -not [string]::IsNullOrWhiteSpace("$($v4State.Value)")) {
            $v4Mode = 'Static'
            $v4Servers = @("$($v4State.Value)" -split '[,\s]+' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
        }
        $v6Key = "HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters\Interfaces\$guid"
        $v6State = Get-RegValueState -Path $v6Key -Name 'NameServer'
        if ($v6State.HasValue -and -not [string]::IsNullOrWhiteSpace("$($v6State.Value)")) {
            $v6Mode = 'Static'
            $v6Servers = @("$($v6State.Value)" -split '[,\s]+' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
        }
    }
    return [ordered]@{
        AdapterName   = $Adapter.Name
        InterfaceGuid = $guid
        IPv4Mode      = $v4Mode
        IPv4Servers   = @($v4Servers)
        IPv6Mode      = $v6Mode
        IPv6Servers   = @($v6Servers)
    }
}

Write-Host "========================================================================" -ForegroundColor Cyan
Write-Host ("  CleanYourPC v{0} — USB Dropout & Wi-Fi Low-Jitter Tuner (Reversible)" -f $CleanYourPCVersion) -ForegroundColor Cyan
Write-Host "========================================================================" -ForegroundColor Cyan
Write-Host ("  Mode: {0} | Admin: {1} | DNS: {2} | DoH: {3}" -f ($(if ($DryRun) { 'DRY-RUN (Preview Only)' } else { 'APPLY (With Auto-Backup)' }), $isAdmin, $DnsMode, $EnableDoH)) -ForegroundColor DarkGray
Write-Host ""

# --- 1. Detect active Wi-Fi adapter ---
$wifi = $null
try {
    if ($AdapterName) {
        $wifi = Get-NetAdapter -Name $AdapterName -ErrorAction SilentlyContinue | Select-Object -First 1
    } else {
        $wifi = Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object {
            $_.PhysicalMediaType -match '802\.11|Wireless' -or $_.Name -like '*Wi-Fi*' -or $_.InterfaceDescription -match 'Wi-Fi|Wireless|AX\d{3}|BE\d{3}|802\.11'
        } | Sort-Object @{ Expression = { if ($_.Status -eq 'Up') { 0 } else { 1 } } } | Select-Object -First 1
    }
} catch {}

if ($wifi) {
    Write-Host ("  Wi-Fi Adapter : {0} ({1}) | Status={2}" -f $wifi.Name, $wifi.InterfaceDescription, $wifi.Status) -ForegroundColor White
} else {
    Write-Host "  Wi-Fi Adapter : None detected (Wi-Fi & DNS steps will be skipped)." -ForegroundColor DarkGray
}

# --- 2. Plan MSPower_DeviceEnable changes (Modern Standby S0ix aware) ---
$plannedPowerDevs = @()
if (-not $SkipUsbPower -and $isModernStdby -and -not $IncludeUsbOnModernStandby) {
    Write-Host "  [INFO] Modern Standby (S0ix) detected: skipping USB hub power-off tweaks to protect sleep battery life." -ForegroundColor DarkGray
    Write-Host "         (Pass -IncludeUsbOnModernStandby only if you experience active USB dock/peripheral dropouts.)" -ForegroundColor DarkGray
} elseif (-not $SkipUsbPower) {
    try {
        $targetSet = @{}
        $usbDevs = @(Get-PnpDevice -Class USB -PresentOnly -ErrorAction SilentlyContinue)
        foreach ($ud in $usbDevs) {
            if ($ud.InstanceId) { $targetSet[$ud.InstanceId.ToUpperInvariant()] = $ud.FriendlyName }
        }
        $hidDevs = @(Get-PnpDevice -Class HIDClass -PresentOnly -ErrorAction SilentlyContinue | Where-Object {
            $_.InstanceId -match '^USB\\|^HID\\VID_'
        })
        foreach ($hd in $hidDevs) {
            if ($hd.InstanceId) { $targetSet[$hd.InstanceId.ToUpperInvariant()] = $hd.FriendlyName }
        }
        if ($wifi -and $wifi.PnPDeviceID) {
            $targetSet[$wifi.PnPDeviceID.ToUpperInvariant()] = $wifi.InterfaceDescription
        }

        $allPwr = @(Get-CimInstance -Namespace root\wmi -ClassName MSPower_DeviceEnable -ErrorAction SilentlyContinue)
        foreach ($pi in $allPwr) {
            if (-not $pi.InstanceName) { continue }
            $cleanId = ($pi.InstanceName -replace '_\d+$', '').ToUpperInvariant()
            if ($targetSet.ContainsKey($cleanId) -and $pi.Enable -eq $true) {
                $plannedPowerDevs += [PSCustomObject]@{
                    InstanceName  = $pi.InstanceName
                    FriendlyName  = $targetSet[$cleanId]
                    PreviousValue = $true
                    NewValue      = $false
                }
            }
        }
    } catch {}
}

# --- 3. Plan Orphaned OEM NDIS Filter unbindings (tightened regex, always excludes ms_*) ---
$oemNdisRegex = '^(nt_rtf64|cfos.*|bwcw.*|bwcfilter.*|killer.*filter.*|smartbyte.*)$'
$plannedNdis = @()
if (-not $SkipNdisFilters) {
    try {
        $adaptersToCheck = @(Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { $_.Status -in @('Up', 'Disconnected') })
        foreach ($ad in $adaptersToCheck) {
            $isWifiAdapter = ($wifi -and $ad.Name -eq $wifi.Name)
            $bindings = @(Get-NetAdapterBinding -Name $ad.Name -ErrorAction SilentlyContinue | Where-Object {
                $_.Enabled -and $_.ComponentID -notmatch '^ms_' -and $_.ComponentID -match $oemNdisRegex
            })
            foreach ($b in $bindings) {
                $isMismatchedRealtek = ($b.ComponentID -eq 'nt_rtf64' -and $ad.InterfaceDescription -notmatch 'Realtek')
                if ($isWifiAdapter -or $isMismatchedRealtek) {
                    $plannedNdis += [PSCustomObject]@{
                        AdapterName     = $ad.Name
                        ComponentID     = $b.ComponentID
                        DisplayName     = $b.DisplayName
                        PreviousEnabled = $true
                    }
                }
            }
        }
    } catch {}
}

# --- 4. Plan Dynamic Wi-Fi Advanced Properties (validating ValidRegistryValues & ValidDisplayValues) ---
$plannedWifiProps = @()
if (-not $SkipWifiProps -and $wifi) {
    $linkQual = Get-WifiLinkQuality -InterfaceName $wifi.Name
    $wifi72h  = Get-WifiEventHealth72h
    $strongCleanLink = (
        $linkQual.connected -and
        $linkQual.is_high_band -and
        $null -ne $linkQual.signal_pct -and $linkQual.signal_pct -ge 80 -and
        $wifi72h.firmware_crash_count -eq 0 -and
        $wifi72h.wlan_4003_count -eq 0
    )
    $skipBandAndRoam = ($strongCleanLink -and -not $ForceWifiBandTuning)
    if ($skipBandAndRoam) {
        Write-Host ("  [INFO] Healthy {0} Wi-Fi link (Signal={1}%, 0 drops in 72h): skipping Preferred Band / Roaming overrides." -f $linkQual.band, $linkQual.signal_pct) -ForegroundColor DarkGray
        Write-Host "         (Pass -ForceWifiBandTuning to override band preference and roaming aggressiveness.)" -ForegroundColor DarkGray
    }

    $desiredMap = @(
        @{ Keyword = 'MIMOPowerSaveMode';        Target = '3'; DisplayLike = '*No SMPS*'; Label = 'MIMO Power Save Mode -> No SMPS' },
        @{ Keyword = '*PacketCoalescing';        Target = '0'; DisplayLike = '*Disabled*'; Label = 'Packet Coalescing -> Disabled' }
    )
    if (-not $skipBandAndRoam) {
        $desiredMap += @(
            @{ Keyword = 'RoamingPreferredBandType'; Target = '2'; DisplayLike = '*5GHz*';   Label = 'Preferred Band -> Prefer 5GHz' },
            @{ Keyword = 'RoamAggressiveness';       Target = '0'; DisplayLike = '*Lowest*'; Label = 'Roaming Aggressiveness -> Lowest' }
        )
    }
    try {
        $advProps = @(Get-NetAdapterAdvancedProperty -Name $wifi.Name -ErrorAction SilentlyContinue)
        foreach ($want in $desiredMap) {
            $match = $advProps | Where-Object { $_.RegistryKeyword -eq $want.Keyword } | Select-Object -First 1
            if (-not $match) { continue }
            $curVal = "$($match.RegistryValue)"
            $curDisp = "$($match.DisplayValue)"
            if ($curVal -eq $want.Target) { continue }
            # Never downgrade Wi-Fi 6E/7 adapters already preferring 6 GHz
            if ($want.Keyword -eq 'RoamingPreferredBandType' -and ($curVal -eq '3' -or $curDisp -like '*6GHz*')) { continue }

            $validVals = @($match.ValidRegistryValues | Where-Object { $null -ne $_ -and "$_" -ne '' } | ForEach-Object { "$_" })
            $validDisp = @($match.ValidDisplayValues  | Where-Object { $null -ne $_ -and "$_" -ne '' } | ForEach-Object { "$_" })
            if ($validVals.Count -gt 0) {
                $targetIdx = [Array]::IndexOf($validVals, $want.Target)
                if ($targetIdx -lt 0) { continue }
                if ($validDisp.Count -eq $validVals.Count -and ($validDisp[$targetIdx] -notlike $want.DisplayLike)) {
                    continue
                }
            }
            $plannedWifiProps += [PSCustomObject]@{
                AdapterName     = $wifi.Name
                RegistryKeyword = $want.Keyword
                DisplayName     = $match.DisplayName
                PreviousValue   = $curVal
                NewValue        = $want.Target
                Label           = $want.Label
            }
        }
    } catch {}
}

# --- 5. Plan Optional DNS Switch & Native Win11 DoH (independent IPv4/IPv6 + DHCP vs Static) ---
$resolvedDnsMode = $DnsMode
if ($BenchmarkDns -or $DnsMode -eq 'AutoBest') {
    $bestMode = Invoke-DnsLatencyBenchmark
    if ($DnsMode -eq 'AutoBest') {
        $resolvedDnsMode = $bestMode
    }
}

$plannedDns = $null
$plannedDohServers = @()
if ($resolvedDnsMode -ne 'Keep' -and $wifi) {
    $v4New = @()
    $v6New = @()
    switch ($resolvedDnsMode) {
        'CloudflareGoogle' {
            $v4New = @('1.1.1.1', '8.8.8.8')
            $v6New = @('2606:4700:4700::1111', '2001:4860:4860::8888')
        }
        'GoogleCloudflare' {
            $v4New = @('8.8.8.8', '1.1.1.1')
            $v6New = @('2001:4860:4860::8888', '2606:4700:4700::1111')
        }
        'Quad9' {
            $v4New = @('9.9.9.9', '149.112.112.112')
            $v6New = @('2620:fe::fe', '2620:fe::9')
        }
        'DHCP' {
            $v4New = @()
            $v6New = @()
        }
    }
    $prevDnsState = Get-AdapterDnsState -Adapter $wifi
    $plannedDns = [PSCustomObject]@{
        AdapterName   = $wifi.Name
        Mode          = $resolvedDnsMode
        NewIPv4       = $v4New
        NewIPv6       = $v6New
        PreviousState = $prevDnsState
    }
    if ($EnableDoH -and $resolvedDnsMode -ne 'DHCP') {
        if ($osBuild -ge 22000 -and (Get-Command Set-DnsClientDohServerAddress -ErrorAction SilentlyContinue)) {
            $plannedDohServers = @($v4New + $v6New)
        } else {
            Write-Host "  [INFO] Native DNS-over-HTTPS (-EnableDoH) requires Windows 11 (Build >= 22000); skipping DoH." -ForegroundColor DarkGray
        }
    }
} elseif ($EnableDoH -and $wifi) {
    # Allow -EnableDoH against already-configured Cloudflare/Google/Quad9 static DNS
    if ($osBuild -ge 22000 -and (Get-Command Set-DnsClientDohServerAddress -ErrorAction SilentlyContinue)) {
        $curState = Get-AdapterDnsState -Adapter $wifi
        foreach ($srv in @($curState.IPv4Servers + $curState.IPv6Servers)) {
            if ($srv -and $script:DohTemplateMap.ContainsKey($srv.ToLowerInvariant())) {
                $plannedDohServers += $srv
            }
        }
        if ($plannedDohServers.Count -eq 0) {
            Write-Host "  [INFO] -EnableDoH requires Cloudflare/Google/Quad9 DNS (pass -DnsMode AutoBest or CloudflareGoogle)." -ForegroundColor DarkGray
        }
    } else {
        Write-Host "  [INFO] Native DNS-over-HTTPS (-EnableDoH) requires Windows 11 (Build >= 22000); skipping DoH." -ForegroundColor DarkGray
    }
}

# --- Summary of Planned Changes ---
$totalChanges = $plannedPowerDevs.Count + $plannedNdis.Count + $plannedWifiProps.Count + $(if ($plannedDns) { 1 } else { 0 }) + $(if ($plannedDohServers.Count -gt 0) { 1 } else { 0 })
Write-Host ""
Write-Host ("--- Planned USB & Wi-Fi Changes ({0} item(s)) ---" -f $totalChanges) -ForegroundColor Yellow

if ($plannedPowerDevs.Count -gt 0) {
    Write-Host ("  [USB/Wi-Fi Power] Disable Windows power-off on {0} device(s):" -f $plannedPowerDevs.Count) -ForegroundColor White
    foreach ($pd in $plannedPowerDevs) {
        Write-Host ("    - {0}" -f $pd.FriendlyName) -ForegroundColor DarkGray
    }
}
if ($plannedNdis.Count -gt 0) {
    Write-Host ("  [NDIS Filters] Unbind {0} OEM packet-shaping filter(s):" -f $plannedNdis.Count) -ForegroundColor White
    foreach ($nf in $plannedNdis) {
        Write-Host ("    - {0} ({1}) on '{2}'" -f $nf.ComponentID, $nf.DisplayName, $nf.AdapterName) -ForegroundColor DarkGray
    }
}
if ($plannedWifiProps.Count -gt 0) {
    Write-Host ("  [Wi-Fi Properties] Tune {0} low-jitter setting(s) on '{1}':" -f $plannedWifiProps.Count, $wifi.Name) -ForegroundColor White
    foreach ($wp in $plannedWifiProps) {
        Write-Host ("    - {0} ({1} -> {2})" -f $wp.Label, $wp.PreviousValue, $wp.NewValue) -ForegroundColor DarkGray
    }
}
if ($plannedDns) {
    $dnsDesc = if ($plannedDns.Mode -eq 'DHCP') {
        'Reset to automatic (DHCP)'
    } else {
        "IPv4: $($plannedDns.NewIPv4 -join ', ') | IPv6: $($plannedDns.NewIPv6 -join ', ')"
    }
    Write-Host ("  [DNS] Set '{0}' DNS -> {1} (Current: IPv4={2}, IPv6={3})" -f $plannedDns.AdapterName, $dnsDesc, $plannedDns.PreviousState.IPv4Mode, $plannedDns.PreviousState.IPv6Mode) -ForegroundColor White
}
if ($plannedDohServers.Count -gt 0) {
    Write-Host ("  [DoH] Enable native Win11 DNS-over-HTTPS (AutoUpgrade) for: {0}" -f ($plannedDohServers -join ', ')) -ForegroundColor White
}

if ($totalChanges -eq 0) {
    Write-Host "  [OK] Your USB power, NDIS bindings, and Wi-Fi properties already look tuned!" -ForegroundColor Green
    if ($DryRun) {
        Write-Host ""
        Write-Host "[DRY-RUN] Preview complete. Zero changes were made." -ForegroundColor Green
    }
    exit 0
}

if ($DryRun) {
    Write-Host ""
    Write-Host "[DRY-RUN] Preview complete. Zero changes were made." -ForegroundColor Green
    exit 0
}

if (-not $isAdmin) {
    Write-Error "Applying USB power, NDIS filter, or Wi-Fi adapter changes requires Administrator privileges. Re-run as Administrator."
    exit 1
}

if (-not $Apply) {
    Write-Host ""
    $confirm = Read-HostTrimmed -Prompt "Type YES to save an automatic backup and apply these USB/Wi-Fi changes (anything else cancels)"
    if ($confirm -ne 'YES') {
        Write-Host "Cancelled. Nothing was modified." -ForegroundColor Yellow
        exit 0
    }
}

# --- Step 1: Automatic Backup (100% compatible with tools\restore.ps1) ---
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$backupsRoot = Resolve-WritableDir -PreferredPath (Join-Path $RepoRoot 'backups') -FallbackLeaf 'backups'
$backupDir   = Get-UniquePath -BasePath (Join-Path $backupsRoot "backup-$stamp")
New-Item -ItemType Directory -Path $backupDir -Force | Out-Null

$logsDir = Resolve-WritableDir -PreferredPath (Join-Path $RepoRoot 'logs') -FallbackLeaf 'logs' -Quiet
$logFile = Get-UniquePath -BasePath (Join-Path $logsDir "usb-wifi-tune-$stamp") -Extension '.log'
Write-CleanYourPCLog -Path $logFile -Message ("=== CleanYourPC USB/Wi-Fi Tuner v{0} | Changes={1} ===" -f $CleanYourPCVersion, $totalChanges)

$dohBackupResult = if ($plannedDohServers.Count -gt 0) { Get-DohBackupEntries -Servers $plannedDohServers } else { [PSCustomObject]@{ Ok = $true; Entries = @(); Error = $null } }
if ($plannedDohServers.Count -gt 0 -and -not $dohBackupResult.Ok) {
    Write-Host ("  [WARN] Could not back up existing DoH state ({0}); skipping DoH changes to preserve safe rollback." -f $dohBackupResult.Error) -ForegroundColor Yellow
    $plannedDohServers = @()
}

$usbWifiBackup = [ordered]@{
    version       = $CleanYourPCVersion
    created_at    = (Get-Date -Format 'o')
    power_devs    = @($plannedPowerDevs | ForEach-Object {
        [ordered]@{ InstanceName = $_.InstanceName; FriendlyName = $_.FriendlyName; Enable = $_.PreviousValue }
    })
    ndis_bindings = @($plannedNdis | ForEach-Object {
        [ordered]@{ AdapterName = $_.AdapterName; ComponentID = $_.ComponentID; DisplayName = $_.DisplayName; Enabled = $_.PreviousEnabled }
    })
    wifi_props    = @($plannedWifiProps | ForEach-Object {
        [ordered]@{ AdapterName = $_.AdapterName; RegistryKeyword = $_.RegistryKeyword; DisplayName = $_.DisplayName; PreviousValue = $_.PreviousValue }
    })
    dns           = if ($plannedDns) { $plannedDns.PreviousState } else { $null }
    doh_before    = @($dohBackupResult.Entries)
}

$manifestItems = @()
foreach ($pd in $plannedPowerDevs) { $manifestItems += "usb-power:$($pd.FriendlyName)" }
foreach ($nf in $plannedNdis)      { $manifestItems += "ndis-unbind:$($nf.ComponentID)@$($nf.AdapterName)" }
foreach ($wp in $plannedWifiProps) { $manifestItems += "wifi-prop:$($wp.RegistryKeyword)@$($wp.AdapterName)" }
if ($plannedDns)                   { $manifestItems += "dns:$($plannedDns.Mode)@$($plannedDns.AdapterName)" }
if ($plannedDohServers.Count -gt 0){ $manifestItems += "doh:AutoUpgrade($($plannedDohServers.Count) servers)" }

$manifest = [ordered]@{
    version    = $CleanYourPCVersion
    created_at = (Get-Date -Format 'o')
    is_admin   = $isAdmin
    count      = $manifestItems.Count
    items      = @($manifestItems)
}

Write-Utf8NoBomFile -Path (Join-Path $backupDir 'usb-wifi.json') -Content ($usbWifiBackup | ConvertTo-Json -Depth 6)
Write-Utf8NoBomFile -Path (Join-Path $backupDir 'manifest.json') -Content ($manifest | ConvertTo-Json -Depth 4)
Write-Host ("[BACKUP] Snapshot saved to: {0}" -f $backupDir) -ForegroundColor Green
Write-CleanYourPCLog -Path $logFile -Message ("[BACKUP] Saved usb-wifi.json ({0} items) to backups\backup-{1}" -f $manifestItems.Count, $stamp)

# --- Step 2: Apply Changes (DNS before Restart-NetAdapter to avoid adapter restart races) ---
$applied = 0
$failed  = 0

if ($plannedPowerDevs.Count -gt 0) {
    $wantInst = @{}
    foreach ($pd in $plannedPowerDevs) { $wantInst[$pd.InstanceName.ToUpperInvariant()] = $pd.FriendlyName }
    $livePwr = @(Get-CimInstance -Namespace root\wmi -ClassName MSPower_DeviceEnable -ErrorAction SilentlyContinue)
    foreach ($item in $livePwr) {
        if (-not $item.InstanceName) { continue }
        $k = $item.InstanceName.ToUpperInvariant()
        if ($wantInst.ContainsKey($k) -and $item.Enable -eq $true) {
            try {
                $item.Enable = $false
                Set-CimInstance -InputObject $item -ErrorAction Stop
                $applied++
                Write-Host ("  [OK] Disabled power-off: {0}" -f $wantInst[$k]) -ForegroundColor Green
                Write-CleanYourPCLog -Path $logFile -Message ("[OK] Disabled MSPower_DeviceEnable: {0}" -f $wantInst[$k])
            } catch {
                $failed++
                Write-Host ("  [WARN] Skipped {0}: {1}" -f $wantInst[$k], $_.Exception.Message) -ForegroundColor Yellow
                Write-CleanYourPCLog -Path $logFile -Message ("[WARN] Failed MSPower_DeviceEnable {0}: {1}" -f $wantInst[$k], $_.Exception.Message)
            }
        }
    }
}

foreach ($nf in $plannedNdis) {
    try {
        Disable-NetAdapterBinding -Name $nf.AdapterName -ComponentID $nf.ComponentID -ErrorAction Stop
        $applied++
        Write-Host ("  [OK] Unbound OEM NDIS filter {0} from '{1}'" -f $nf.ComponentID, $nf.AdapterName) -ForegroundColor Green
        Write-CleanYourPCLog -Path $logFile -Message ("[OK] Unbound {0} from {1}" -f $nf.ComponentID, $nf.AdapterName)
    } catch {
        $failed++
        Write-Host ("  [WARN] Could not unbind {0}: {1}" -f $nf.ComponentID, $_.Exception.Message) -ForegroundColor Yellow
        Write-CleanYourPCLog -Path $logFile -Message ("[WARN] Failed unbind {0}: {1}" -f $nf.ComponentID, $_.Exception.Message)
    }
}

if ($plannedDns) {
    try {
        if ($plannedDns.Mode -eq 'DHCP') {
            Set-DnsClientServerAddress -InterfaceAlias $plannedDns.AdapterName -ResetServerAddresses -ErrorAction Stop
        } else {
            Set-DnsClientServerAddress -InterfaceAlias $plannedDns.AdapterName -ServerAddresses $plannedDns.NewIPv4 -ErrorAction Stop
            if ($plannedDns.NewIPv6.Count -gt 0) {
                try {
                    Set-DnsClientServerAddress -InterfaceAlias $plannedDns.AdapterName -ServerAddresses $plannedDns.NewIPv6 -ErrorAction Stop
                } catch {
                    Write-Host ("  [INFO] IPv6 DNS skipped on '{0}' (IPv6 may be disabled)." -f $plannedDns.AdapterName) -ForegroundColor DarkGray
                }
            }
        }
        Clear-DnsClientCache -ErrorAction SilentlyContinue
        $applied++
        Write-Host ("  [OK] Updated DNS on '{0}' ({1})" -f $plannedDns.AdapterName, $plannedDns.Mode) -ForegroundColor Green
        Write-CleanYourPCLog -Path $logFile -Message ("[OK] Updated DNS on {0} -> {1}" -f $plannedDns.AdapterName, $plannedDns.Mode)
    } catch {
        $failed++
        Write-Host ("  [WARN] Could not update DNS: {0}" -f $_.Exception.Message) -ForegroundColor Yellow
        Write-CleanYourPCLog -Path $logFile -Message ("[WARN] Failed DNS update: {0}" -f $_.Exception.Message)
    }
}

if ($plannedDohServers.Count -gt 0) {
    $dohOkCount = 0
    $dohErrCount = 0
    foreach ($srv in $plannedDohServers) {
        $tmpl = $script:DohTemplateMap[$srv.ToLowerInvariant()]
        if (-not $tmpl) { continue }
        try {
            $existingDoh = Get-DnsClientDohServerAddress -ServerAddress $srv -ErrorAction SilentlyContinue
            if ($existingDoh) {
                Set-DnsClientDohServerAddress -ServerAddress $srv -DohTemplate $tmpl -AutoUpgrade $true -AllowFallbackToUdp $true -ErrorAction Stop
            } else {
                Add-DnsClientDohServerAddress -ServerAddress $srv -DohTemplate $tmpl -AutoUpgrade $true -AllowFallbackToUdp $true -ErrorAction Stop
            }
            $dohOkCount++
            Write-Host ("  [OK] Enabled native Win11 DoH AutoUpgrade for {0}" -f $srv) -ForegroundColor Green
            Write-CleanYourPCLog -Path $logFile -Message ("[OK] Enabled DoH AutoUpgrade: {0}" -f $srv)
        } catch {
            $dohErrCount++
            Write-Host ("  [WARN] Could not enable DoH for {0}: {1}" -f $srv, $_.Exception.Message) -ForegroundColor Yellow
            Write-CleanYourPCLog -Path $logFile -Message ("[WARN] Failed DoH {0}: {1}" -f $srv, $_.Exception.Message)
        }
    }
    if ($dohOkCount -gt 0) { $applied++ }
    if ($dohErrCount -gt 0) { $failed++ }
    Clear-DnsClientCache -ErrorAction SilentlyContinue
}

if ($plannedWifiProps.Count -gt 0 -and $wifi) {
    $propsChanged = 0
    foreach ($wp in $plannedWifiProps) {
        try {
            Set-NetAdapterAdvancedProperty -Name $wp.AdapterName -RegistryKeyword $wp.RegistryKeyword -RegistryValue $wp.NewValue -NoRestart -ErrorAction Stop
            $applied++
            $propsChanged++
            Write-Host ("  [OK] {0}" -f $wp.Label) -ForegroundColor Green
            Write-CleanYourPCLog -Path $logFile -Message ("[OK] Set {0}={1} on {2}" -f $wp.RegistryKeyword, $wp.NewValue, $wp.AdapterName)
        } catch {
            $failed++
            Write-Host ("  [WARN] Could not set {0}: {1}" -f $wp.RegistryKeyword, $_.Exception.Message) -ForegroundColor Yellow
            Write-CleanYourPCLog -Path $logFile -Message ("[WARN] Failed {0}: {1}" -f $wp.RegistryKeyword, $_.Exception.Message)
        }
    }
    if ($propsChanged -gt 0) {
        Write-Host ("  Restarting '{0}' adapter to apply Wi-Fi tuning..." -f $wifi.Name) -ForegroundColor Cyan
        Restart-NetAdapter -Name $wifi.Name -ErrorAction SilentlyContinue
    }
}

Write-Host ""
Write-Host ("Done! Applied: {0} | Failed: {1}" -f $applied, $failed) -ForegroundColor Cyan
Write-Host ("To undo everything anytime, run: .\tools\restore.ps1 -BackupDir `"{0}`"" -f $backupDir) -ForegroundColor DarkGray
