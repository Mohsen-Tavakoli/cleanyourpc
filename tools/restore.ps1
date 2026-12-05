<#
.SYNOPSIS
    CleanYourPC — 1-Command Full Rollback & Multi-Session Backup Inspector.
.DESCRIPTION
    Lists available timestamped backups (`-ListBackups`), restores the latest or a specific
    backup (`-BackupDir`), or reverts ALL sessions newest-to-oldest (`-RestoreAll`), while
    writing a full line-by-line sanitized restore log.
#>
param(
    [string]$BackupDir,
    [switch]$ListBackups,
    [switch]$RestoreAll,
    [string]$LogFile
)

$ErrorActionPreference = 'Continue'
. (Join-Path $PSScriptRoot 'lib\common.ps1')

$RepoRoot           = Get-CleanYourPCRepoRoot
$CleanYourPCVersion = Get-CleanYourPCVersion
$BackupsDirs = @(
    (Join-Path $RepoRoot 'backups'),
    (Join-Path (Join-Path $env:LOCALAPPDATA 'CleanYourPC') 'backups')
)

function Get-AllBackupFolders {
    $found = @()
    foreach ($root in $BackupsDirs) {
        if ($root -and (Test-Path $root)) {
            $found += @(Get-ChildItem -Path $root -Directory -Filter 'backup-*' -ErrorAction SilentlyContinue)
        }
    }
    return @($found | Sort-Object Name -Descending)
}

if ($ListBackups) {
    Write-Host "========================================================================" -ForegroundColor Cyan
    Write-Host ("  CleanYourPC v{0} — Available Backups (Newest First)" -f $CleanYourPCVersion) -ForegroundColor Cyan
    Write-Host "========================================================================" -ForegroundColor Cyan
    $dirs = Get-AllBackupFolders
    if ($dirs.Count -eq 0) {
        Write-Host "  No backups found yet." -ForegroundColor DarkGray
        exit 0
    }
    $idx = 1
    foreach ($d in $dirs) {
        $mf = Join-Path $d.FullName 'manifest.json'
        if (Test-Path $mf) {
            $m = Get-Content $mf -Raw -Encoding UTF8 | ConvertFrom-Json
            Write-Host ("  [{0}] {1}  |  Created: {2}  |  Items: {3}  |  Admin: {4}" -f $idx, $d.Name, $m.created_at, $m.count, $m.is_admin) -ForegroundColor White
            foreach ($it in @($m.items)) {
                Write-Host ("        * {0}" -f $it) -ForegroundColor DarkGray
            }
        } else {
            Write-Host ("  [{0}] {1}  (no manifest.json)" -f $idx, $d.Name) -ForegroundColor Yellow
        }
        $idx++
    }
    Write-Host ""
    Write-Host "  Tip: Run .\tools\restore.ps1 (latest), -BackupDir <path>, or -RestoreAll (all sessions)." -ForegroundColor DarkGray
    exit 0
}

$targetDirs = @()
if ($RestoreAll) {
    $all = Get-AllBackupFolders
    if ($all.Count -eq 0) {
        Write-Host "No CleanYourPC backups found to restore." -ForegroundColor Yellow
        exit 0
    }
    $targetDirs = @($all | ForEach-Object { $_.FullName })
} elseif ($BackupDir) {
    if (-not (Test-Path -Path $BackupDir -PathType Container)) {
        Write-Error "Backup directory not found: $BackupDir"
        exit 1
    }
    $targetDirs = @($BackupDir)
} else {
    $all = Get-AllBackupFolders
    if ($all.Count -eq 0) {
        Write-Host "No CleanYourPC backups found." -ForegroundColor Yellow
        exit 1
    }
    $targetDirs = @($all[0].FullName)
}

$isAdmin = Test-IsAdministrator

if (-not $LogFile) {
    $logsDir = Resolve-WritableDir -PreferredPath (Join-Path $RepoRoot 'logs') -FallbackLeaf 'logs' -Quiet
    $LogFile = Get-UniquePath -BasePath (Join-Path $logsDir ("restore-{0}" -f (Get-Date -Format 'yyyyMMdd-HHmmss'))) -Extension '.log'
} else {
    $lp = Split-Path -Parent $LogFile
    if ($lp) { New-Item -ItemType Directory -Path $lp -Force | Out-Null }
}

function Write-RestoreLog {
    param([string]$Message, [string]$Color = '')
    if ($Color) { Write-Host $Message -ForegroundColor $Color }
    Write-CleanYourPCLog -Path $LogFile -Message $Message
}

Write-Host "========================================================================" -ForegroundColor Cyan
Write-Host ("  CleanYourPC v{0} — Full Restore ({1} backup(s), Admin={2})" -f $CleanYourPCVersion, $targetDirs.Count, $isAdmin) -ForegroundColor Cyan
Write-Host "========================================================================" -ForegroundColor Cyan
Write-RestoreLog ("=== CleanYourPC Restore v{0} | Count={1} | Admin={2} ===" -f $CleanYourPCVersion, $targetDirs.Count, $isAdmin)

foreach ($dir in $targetDirs) {
    $leaf = Split-Path -Leaf $dir
    Write-Host ""
    Write-RestoreLog ("--- Restoring backup: {0} ---" -f $leaf) 'Cyan'

    # 1. Restore Services
    $svcs = Read-JsonArray (Join-Path $dir 'services.json')
    if ($svcs.Count -gt 0) {
        if (-not $isAdmin) {
            Write-RestoreLog "  [SKIP] Restoring services requires Administrator privileges." 'Yellow'
        } else {
            foreach ($s in $svcs) {
                $startType = switch ($s.StartMode) {
                    'Auto'      { 'Automatic' }
                    'Automatic' { 'Automatic' }
                    'Manual'    { 'Manual' }
                    'Disabled'  { 'Disabled' }
                    default     { 'Manual' }
                }
                try {
                    Set-Service -Name $s.Name -StartupType $startType -ErrorAction Stop
                    if ($s.State -eq 'Running') { Start-Service -Name $s.Name -ErrorAction SilentlyContinue }
                    Write-RestoreLog ("  [SVC] Restored {0} -> {1}" -f $s.Name, $startType) 'Green'
                } catch {
                    $regVal = switch ($startType) { 'Automatic' { 2 } 'Manual' { 3 } default { 3 } }
                    Set-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Services\$($s.Name)" -Name Start -Value $regVal -ErrorAction SilentlyContinue
                    Write-RestoreLog ("  [SVC] Restored {0} Start={1} in registry (reboot to apply)" -f $s.Name, $regVal) 'Green'
                }
            }
        }
    }

    # 2. Restore Scheduled Tasks
    foreach ($t in (Read-JsonArray (Join-Path $dir 'tasks.json'))) {
        if ($t.State -ne 'Disabled') {
            try {
                Enable-ScheduledTask -TaskName $t.TaskName -TaskPath $t.TaskPath -ErrorAction Stop | Out-Null
                Write-RestoreLog ("  [TASK] Re-enabled {0}{1}" -f $t.TaskPath, $t.TaskName) 'Green'
            } catch {
                Write-RestoreLog ("  [WARN] Could not re-enable {0}{1} (try Admin): {2}" -f $t.TaskPath, $t.TaskName, $_.Exception.Message) 'Yellow'
            }
        }
    }

    # 3. Restore Startup Entries
    foreach ($e in (Read-JsonArray (Join-Path $dir 'startup.json'))) {
        if ($e.Path -like 'HKLM:*' -and -not $isAdmin) {
            Write-RestoreLog ("  [SKIP] Startup entry {0}\{1} requires Admin." -f $e.Path, $e.Name) 'Yellow'
            continue
        }
        try {
            if (-not (Test-Path $e.Path)) { New-Item -Path $e.Path -Force | Out-Null }
            New-ItemProperty -Path $e.Path -Name $e.Name -Value $e.Value -PropertyType $e.ValueKind -Force -ErrorAction Stop | Out-Null
            Write-RestoreLog ("  [RUN] Restored {0}\{1}" -f $e.Path, $e.Name) 'Green'
        } catch {
            Write-RestoreLog ("  [WARN] Could not restore {0}\{1}: {2}" -f $e.Path, $e.Name, $_.Exception.Message) 'Yellow'
        }
    }

    # 4. Restore Registry Tweaks
    foreach ($r in (Read-JsonArray (Join-Path $dir 'registry.json'))) {
        if ($r.Path -like 'HKLM:*' -and -not $isAdmin) {
            Write-RestoreLog ("  [SKIP] Registry tweak {0}\{1} requires Admin." -f $r.Path, $r.Name) 'Yellow'
            continue
        }
        try {
            if (-not $r.HasValue) {
                if (Test-Path $r.Path) {
                    if ($r.Name -eq '(Default)') {
                        $keyExistedBefore = ($r.PSObject.Properties['KeyExisted'] -and [bool]$r.KeyExisted)
                        $kObj = Get-Item -Path $r.Path -ErrorAction Stop
                        if (-not $keyExistedBefore -and $kObj.SubKeyCount -eq 0 -and $kObj.ValueCount -le 1) {
                            Remove-Item -Path $r.Path -Force -ErrorAction Stop
                            $parentKey = Split-Path -Parent $r.Path
                            if ($parentKey -and (Test-Path $parentKey)) {
                                $pObj = Get-Item -Path $parentKey -ErrorAction SilentlyContinue
                                if ($pObj -and $pObj.SubKeyCount -eq 0 -and $pObj.ValueCount -eq 0) {
                                    Remove-Item -Path $parentKey -Force -ErrorAction SilentlyContinue
                                }
                            }
                            Write-RestoreLog ("  [REG] Removed added key {0}" -f $r.Path) 'Green'
                        } else {
                            # Key pre-existed or has sibling values/subkeys: clear only the (Default) value
                            Remove-ItemProperty -Path $r.Path -Name '(Default)' -ErrorAction Stop
                            Write-RestoreLog ("  [REG] Cleared added (Default) value on {0}" -f $r.Path) 'Green'
                        }
                    } else {
                        $keyExistedBefore = if ($r.PSObject.Properties['KeyExisted']) { [bool]$r.KeyExisted } else { $true }
                        Remove-ItemProperty -Path $r.Path -Name $r.Name -ErrorAction Stop
                        if (-not $keyExistedBefore) {
                            $kObj = Get-Item -Path $r.Path -ErrorAction SilentlyContinue
                            if ($kObj -and $kObj.SubKeyCount -eq 0 -and $kObj.ValueCount -eq 0) {
                                Remove-Item -Path $r.Path -Force -ErrorAction SilentlyContinue
                                Write-RestoreLog ("  [REG] Removed added value and empty key {0}\{1}" -f $r.Path, $r.Name) 'Green'
                                continue
                            }
                        }
                        Write-RestoreLog ("  [REG] Removed added value {0}\{1}" -f $r.Path, $r.Name) 'Green'
                    }
                }
            } else {
                if (-not (Test-Path $r.Path)) { New-Item -Path $r.Path -Force | Out-Null }
                if ($r.Name -eq '(Default)') {
                    Set-ItemProperty -Path $r.Path -Name '(Default)' -Value $r.Value -ErrorAction Stop
                } else {
                    New-ItemProperty -Path $r.Path -Name $r.Name -Value $r.Value -PropertyType $r.Type -Force -ErrorAction Stop | Out-Null
                }
                Write-RestoreLog ("  [REG] Restored {0}\{1} = {2}" -f $r.Path, $r.Name, $r.Value) 'Green'
            }
        } catch {
            Write-RestoreLog ("  [WARN] Could not restore {0}\{1}: {2}" -f $r.Path, $r.Name, $_.Exception.Message) 'Yellow'
        }
    }

    # 5. Restore AC Power Settings
    $powerEntries = Read-JsonArray (Join-Path $dir 'power.json')
    if ($powerEntries.Count -gt 0) {
        if (-not $isAdmin) {
            Write-RestoreLog "  [SKIP] Restoring power plan settings requires Administrator privileges." 'Yellow'
        } else {
            $touchedGuids = @{}
            foreach ($p in $powerEntries) {
                $pcOut = powercfg /setacvalueindex $p.SchemeGuid $p.Subgroup $p.Setting $p.PreviousACValue 2>&1
                if ($LASTEXITCODE -ne 0) {
                    Write-RestoreLog ("  [WARN] Could not restore {0}/{1}: {2}" -f $p.Subgroup, $p.Setting, $pcOut) 'Yellow'
                } else {
                    $touchedGuids[$p.SchemeGuid] = $true
                    Write-RestoreLog ("  [POWER] Restored {0}/{1} AC={2}" -f $p.Subgroup, $p.Setting, $p.PreviousACValue) 'Green'
                }
            }
            foreach ($g in $touchedGuids.Keys) { powercfg /setactive $g | Out-Null }
        }
    }

    # 6. Re-register Appx Packages (offline if still present in WindowsApps)
    foreach ($a in (Read-JsonArray (Join-Path $dir 'appx.json'))) {
        $manifestXml = if ($a.InstallLocation) { Join-Path $a.InstallLocation 'AppxManifest.xml' } else { $null }
        if ($manifestXml -and (Test-Path $manifestXml)) {
            try {
                Add-AppxPackage -DisableDevelopmentMode -Register $manifestXml -ErrorAction Stop
                Write-RestoreLog ("  [APPX] Re-registered offline: {0}" -f $a.Name) 'Green'
            } catch {
                Write-RestoreLog ("  [APPX] Reinstall {0} from Microsoft Store when online." -f $a.Name) 'Cyan'
            }
        } else {
            Write-RestoreLog ("  [APPX] Reinstall {0} from Microsoft Store when online." -f $a.Name) 'Cyan'
        }
    }

    # 7. Restore USB & Wi-Fi Tuner Settings (usb-wifi.json)
    $uwPath = Join-Path $dir 'usb-wifi.json'
    if (Test-Path $uwPath) {
        if (-not $isAdmin) {
            Write-RestoreLog "  [SKIP] Restoring USB/Wi-Fi settings requires Administrator privileges." 'Yellow'
        } else {
            try {
                $uw = Get-Content $uwPath -Raw -Encoding UTF8 | ConvertFrom-Json

                $pwrMap = @{}
                foreach ($pd in @($uw.power_devs)) {
                    if ($pd.InstanceName) { $pwrMap[$pd.InstanceName.ToUpperInvariant()] = [bool]$pd.Enable }
                }
                if ($pwrMap.Count -gt 0) {
                    $restoredPwr = 0
                    Get-CimInstance -Namespace root\wmi -ClassName MSPower_DeviceEnable -ErrorAction SilentlyContinue | ForEach-Object {
                        if (-not $_.InstanceName) { return }
                        $key = $_.InstanceName.ToUpperInvariant()
                        if ($pwrMap.ContainsKey($key) -and $_.Enable -ne $pwrMap[$key]) {
                            try {
                                $_.Enable = $pwrMap[$key]
                                Set-CimInstance -InputObject $_ -ErrorAction Stop
                                $restoredPwr++
                            } catch {}
                        }
                    }
                    Write-RestoreLog ("  [USB-PWR] Restored {0} device power-management flag(s)." -f $restoredPwr) 'Green'
                }

                foreach ($nb in @($uw.ndis_bindings)) {
                    if ($nb.AdapterName -and $nb.ComponentID -and $nb.Enabled) {
                        try {
                            Enable-NetAdapterBinding -Name $nb.AdapterName -ComponentID $nb.ComponentID -ErrorAction Stop
                            Write-RestoreLog ("  [NDIS] Re-enabled {0} on '{1}'" -f $nb.ComponentID, $nb.AdapterName) 'Green'
                        } catch {
                            Write-RestoreLog ("  [WARN] Could not re-enable {0}: {1}" -f $nb.ComponentID, $_.Exception.Message) 'Yellow'
                        }
                    }
                }

                # Restore DNS before adapter restart (reset both to DHCP first, then re-apply any Static family independently)
                if ($uw.dns -and $uw.dns.AdapterName) {
                    try {
                        Set-DnsClientServerAddress -InterfaceAlias $uw.dns.AdapterName -ResetServerAddresses -ErrorAction Stop
                        if ($uw.dns.IPv4Mode -eq 'Static') {
                            $v4List = @($uw.dns.IPv4Servers | Where-Object { -not [string]::IsNullOrWhiteSpace("$_") })
                            if ($v4List.Count -gt 0) {
                                Set-DnsClientServerAddress -InterfaceAlias $uw.dns.AdapterName -ServerAddresses $v4List -ErrorAction Stop
                            }
                        }
                        if ($uw.dns.IPv6Mode -eq 'Static') {
                            $v6List = @($uw.dns.IPv6Servers | Where-Object { -not [string]::IsNullOrWhiteSpace("$_") })
                            if ($v6List.Count -gt 0) {
                                try {
                                    Set-DnsClientServerAddress -InterfaceAlias $uw.dns.AdapterName -ServerAddresses $v6List -ErrorAction Stop
                                } catch {}
                            }
                        }
                        Clear-DnsClientCache -ErrorAction SilentlyContinue
                        Write-RestoreLog ("  [DNS] Restored DNS on '{0}' (IPv4={1}, IPv6={2})." -f $uw.dns.AdapterName, $uw.dns.IPv4Mode, $uw.dns.IPv6Mode) 'Green'
                    } catch {
                        Write-RestoreLog ("  [WARN] Could not restore DNS: {0}" -f $_.Exception.Message) 'Yellow'
                    }
                }

                # Restore native Windows 11 DoH AutoUpgrade settings if backed up
                if ($uw.PSObject.Properties['doh_before'] -and @($uw.doh_before).Count -gt 0) {
                    if (Get-Command Set-DnsClientDohServerAddress -ErrorAction SilentlyContinue) {
                        foreach ($dh in @($uw.doh_before)) {
                            if (-not $dh.ServerAddress) { continue }
                            try {
                                if ($dh.Existed) {
                                    Set-DnsClientDohServerAddress -ServerAddress $dh.ServerAddress -DohTemplate $dh.DohTemplate -AutoUpgrade ([bool]$dh.AutoUpgrade) -AllowFallbackToUdp ([bool]$dh.AllowFallbackToUdp) -ErrorAction Stop
                                    Write-RestoreLog ("  [DOH] Restored DoH {0} (AutoUpgrade={1})" -f $dh.ServerAddress, $dh.AutoUpgrade) 'Green'
                                } else {
                                    Remove-DnsClientDohServerAddress -ServerAddress $dh.ServerAddress -ErrorAction Stop
                                    Write-RestoreLog ("  [DOH] Removed added DoH entry {0}" -f $dh.ServerAddress) 'Green'
                                }
                            } catch {
                                Write-RestoreLog ("  [WARN] Could not restore DoH {0}: {1}" -f $dh.ServerAddress, $_.Exception.Message) 'Yellow'
                            }
                        }
                        Clear-DnsClientCache -ErrorAction SilentlyContinue
                    }
                }

                $restartedAdapters = @{}
                foreach ($wp in @($uw.wifi_props)) {
                    if ($wp.AdapterName -and $wp.RegistryKeyword) {
                        try {
                            Set-NetAdapterAdvancedProperty -Name $wp.AdapterName -RegistryKeyword $wp.RegistryKeyword -RegistryValue "$($wp.PreviousValue)" -NoRestart -ErrorAction Stop
                            $restartedAdapters[$wp.AdapterName] = $true
                            Write-RestoreLog ("  [WIFI] Restored {0}={1} on '{2}'" -f $wp.RegistryKeyword, $wp.PreviousValue, $wp.AdapterName) 'Green'
                        } catch {
                            Write-RestoreLog ("  [WARN] Could not restore Wi-Fi prop {0}: {1}" -f $wp.RegistryKeyword, $_.Exception.Message) 'Yellow'
                        }
                    }
                }
                foreach ($adName in $restartedAdapters.Keys) {
                    Restart-NetAdapter -Name $adName -ErrorAction SilentlyContinue
                }
            } catch {
                Write-RestoreLog ("  [WARN] Failed reading usb-wifi.json: {0}" -f $_.Exception.Message) 'Yellow'
            }
        }
    }
}

Write-RestoreLog "=== Restore complete ==="
Write-Host ""
Write-Host "Restore complete! Reboot if any Windows Services or Explorer tweaks were restored." -ForegroundColor Green
Write-Host ("Restore log (sanitized): {0}" -f $LogFile) -ForegroundColor DarkGray
