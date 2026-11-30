<#
.SYNOPSIS
    CleanYourPC — 1-Command Full Rollback & Backup Inspector.
.DESCRIPTION
    Lists available timestamped backups (`-ListBackups`) or restores Windows Services,
    Scheduled Tasks, Startup Run entries, Registry tweaks, AC Power Plan settings, and
    Store Appx packages from a CleanYourPC backup folder, writing a sanitized restore log.
#>
param(
    [string]$BackupDir,
    [switch]$ListBackups,
    [string]$LogFile
)

$ErrorActionPreference = 'Continue'
$RepoRoot    = Split-Path -Parent $PSScriptRoot
$BackupsRoot = Join-Path $RepoRoot 'backups'

if ($ListBackups) {
    Write-Host "========================================================================" -ForegroundColor Cyan
    Write-Host "  CleanYourPC — Available Backups (Newest First)" -ForegroundColor Cyan
    Write-Host "========================================================================" -ForegroundColor Cyan
    $dirs = @(Get-ChildItem -Path $BackupsRoot -Directory -Filter 'backup-*' -ErrorAction SilentlyContinue | Sort-Object Name -Descending)
    if ($dirs.Count -eq 0) {
        Write-Host "  No backups found under $BackupsRoot yet." -ForegroundColor DarkGray
        exit 0
    }
    foreach ($d in $dirs) {
        $mf = Join-Path $d.FullName 'manifest.json'
        if (Test-Path $mf) {
            $m = Get-Content $mf -Raw -Encoding UTF8 | ConvertFrom-Json
            Write-Host ("  - {0}  |  Created: {1}  |  Items: {2}  |  Admin: {3}" -f $d.Name, $m.created_at, $m.count, $m.is_admin) -ForegroundColor White
            foreach ($it in @($m.items)) {
                Write-Host ("      * {0}" -f $it) -ForegroundColor DarkGray
            }
        } else {
            Write-Host ("  - {0}  (no manifest.json)" -f $d.Name) -ForegroundColor Yellow
        }
    }
    exit 0
}

if (-not $BackupDir) {
    $latest = Get-ChildItem -Path $BackupsRoot -Directory -Filter 'backup-*' -ErrorAction SilentlyContinue |
        Sort-Object Name -Descending | Select-Object -First 1
    if (-not $latest) {
        Write-Host "No CleanYourPC backups found under $BackupsRoot." -ForegroundColor Yellow
        exit 1
    }
    $BackupDir = $latest.FullName
}

if (-not (Test-Path $BackupDir)) {
    Write-Error "Backup directory not found: $BackupDir"
    exit 1
}

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator
)

if (-not $LogFile) {
    $logsDir = Join-Path $RepoRoot 'logs'
    New-Item -ItemType Directory -Path $logsDir -Force | Out-Null
    $LogFile = Join-Path $logsDir ("restore-{0}.log" -f (Get-Date -Format 'yyyyMMdd-HHmmss'))
} else {
    $lp = Split-Path -Parent $LogFile
    if ($lp) { New-Item -ItemType Directory -Path $lp -Force | Out-Null }
}

function Write-RestoreLog {
    param([string]$Message)
    $safe = $Message
    if ($env:USERPROFILE) { $safe = $safe.Replace($env:USERPROFILE, '<USERPROFILE>') }
    if ($env:USERNAME)    { $safe = $safe -ireplace [regex]::Escape($env:USERNAME), '<USER>' }
    Add-Content -Path $LogFile -Value ("[{0}] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $safe) -Encoding utf8 -ErrorAction SilentlyContinue
}

Write-Host "========================================================================" -ForegroundColor Cyan
Write-Host "  CleanYourPC — Full Restore From Backup" -ForegroundColor Cyan
Write-Host "========================================================================" -ForegroundColor Cyan
Write-Host ("  Backup: {0} (Admin={1})" -f $BackupDir, $isAdmin) -ForegroundColor DarkGray
Write-RestoreLog ("=== CleanYourPC Restore | Backup={0} | Admin={1} ===" -f (Split-Path -Leaf $BackupDir), $isAdmin)

function Read-JsonArray {
    param([string]$FilePath)
    if (-not (Test-Path $FilePath)) { return @() }
    $raw = Get-Content $FilePath -Raw -Encoding UTF8
    if (-not $raw -or $raw.Trim() -in @('[]', 'null', '')) { return @() }
    return @($raw | ConvertFrom-Json)
}

# 1. Restore Services
$svcs = Read-JsonArray (Join-Path $BackupDir 'services.json')
if ($svcs.Count -gt 0) {
    if (-not $isAdmin) {
        Write-Host "  [SKIP] Restoring services requires Administrator privileges." -ForegroundColor Yellow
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
                Write-Host ("  [SVC] Restored {0} -> {1}" -f $s.Name, $startType) -ForegroundColor Green
            } catch {
                $regVal = switch ($startType) { 'Automatic' { 2 } 'Manual' { 3 } default { 3 } }
                Set-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Services\$($s.Name)" -Name Start -Value $regVal -ErrorAction SilentlyContinue
                Write-Host ("  [SVC] Restored {0} Start={1} in registry (reboot to apply)" -f $s.Name, $regVal) -ForegroundColor Green
            }
        }
    }
}

# 2. Restore Scheduled Tasks
foreach ($t in (Read-JsonArray (Join-Path $BackupDir 'tasks.json'))) {
    if ($t.State -ne 'Disabled') {
        try {
            Enable-ScheduledTask -TaskName $t.TaskName -TaskPath $t.TaskPath -ErrorAction Stop | Out-Null
            Write-Host ("  [TASK] Re-enabled {0}{1}" -f $t.TaskPath, $t.TaskName) -ForegroundColor Green
        } catch {
            Write-Host ("  [WARN] Could not re-enable {0}{1} (try Admin): {2}" -f $t.TaskPath, $t.TaskName, $_.Exception.Message) -ForegroundColor Yellow
        }
    }
}

# 3. Restore Startup Entries
foreach ($e in (Read-JsonArray (Join-Path $BackupDir 'startup.json'))) {
    if ($e.Path -like 'HKLM:*' -and -not $isAdmin) {
        Write-Host ("  [SKIP] Startup entry {0}\{1} requires Admin." -f $e.Path, $e.Name) -ForegroundColor Yellow
        continue
    }
    try {
        if (-not (Test-Path $e.Path)) { New-Item -Path $e.Path -Force | Out-Null }
        New-ItemProperty -Path $e.Path -Name $e.Name -Value $e.Value -PropertyType $e.ValueKind -Force -ErrorAction Stop | Out-Null
        Write-Host ("  [RUN] Restored {0}\{1}" -f $e.Path, $e.Name) -ForegroundColor Green
    } catch {
        Write-Host ("  [WARN] Could not restore {0}\{1}: {2}" -f $e.Path, $e.Name, $_.Exception.Message) -ForegroundColor Yellow
    }
}

# 4. Restore Registry Tweaks
foreach ($r in (Read-JsonArray (Join-Path $BackupDir 'registry.json'))) {
    if ($r.Path -like 'HKLM:*' -and -not $isAdmin) {
        Write-Host ("  [SKIP] Registry tweak {0}\{1} requires Admin." -f $r.Path, $r.Name) -ForegroundColor Yellow
        continue
    }
    try {
        if (-not $r.HasValue) {
            if (Test-Path $r.Path) {
                Remove-ItemProperty -Path $r.Path -Name $r.Name -ErrorAction SilentlyContinue
                Write-Host ("  [REG] Removed added value {0}\{1}" -f $r.Path, $r.Name) -ForegroundColor Green
            }
        } else {
            if (-not (Test-Path $r.Path)) { New-Item -Path $r.Path -Force | Out-Null }
            New-ItemProperty -Path $r.Path -Name $r.Name -Value $r.Value -PropertyType $r.Type -Force -ErrorAction Stop | Out-Null
            Write-Host ("  [REG] Restored {0}\{1} = {2}" -f $r.Path, $r.Name, $r.Value) -ForegroundColor Green
        }
    } catch {
        Write-Host ("  [WARN] Could not restore {0}\{1}: {2}" -f $r.Path, $r.Name, $_.Exception.Message) -ForegroundColor Yellow
    }
}

# 5. Restore AC Power Settings
$powerEntries = Read-JsonArray (Join-Path $BackupDir 'power.json')
if ($powerEntries.Count -gt 0) {
    if (-not $isAdmin) {
        Write-Host "  [SKIP] Restoring power plan settings requires Administrator privileges." -ForegroundColor Yellow
    } else {
        $touchedGuids = @{}
        foreach ($p in $powerEntries) {
            powercfg /setacvalueindex $p.SchemeGuid $p.Subgroup $p.Setting $p.PreviousACValue | Out-Null
            $touchedGuids[$p.SchemeGuid] = $true
            Write-Host ("  [POWER] Restored {0}/{1} AC={2}" -f $p.Subgroup, $p.Setting, $p.PreviousACValue) -ForegroundColor Green
        }
        foreach ($g in $touchedGuids.Keys) {
            powercfg /setactive $g | Out-Null
        }
    }
}

# 6. Re-register Appx Packages (offline if still present in WindowsApps)
foreach ($a in (Read-JsonArray (Join-Path $BackupDir 'appx.json'))) {
    $manifestXml = if ($a.InstallLocation) { Join-Path $a.InstallLocation 'AppxManifest.xml' } else { $null }
    if ($manifestXml -and (Test-Path $manifestXml)) {
        try {
            Add-AppxPackage -DisableDevelopmentMode -Register $manifestXml -ErrorAction Stop
            Write-Host ("  [APPX] Re-registered offline: {0}" -f $a.Name) -ForegroundColor Green
        } catch {
            Write-Host ("  [APPX] Reinstall {0} from Microsoft Store when online." -f $a.Name) -ForegroundColor Cyan
        }
    } else {
        Write-Host ("  [APPX] Reinstall {0} from Microsoft Store when online." -f $a.Name) -ForegroundColor Cyan
    }
}

Write-RestoreLog "=== Restore complete ==="
Write-Host ""
Write-Host "Restore complete! Reboot if any Windows Services or Explorer tweaks were restored." -ForegroundColor Green
Write-Host ("Restore log (sanitized): {0}" -f $LogFile) -ForegroundColor DarkGray
