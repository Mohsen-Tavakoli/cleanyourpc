<#
.SYNOPSIS
    CleanYourPC — 100% Offline Pre-Update Driver Backup & Rollback Helper (pnputil).
.DESCRIPTION
    Exports currently installed OEM (.inf) driver packages for GPU, Wi-Fi, Bluetooth, Ethernet,
    Chipset, Storage/NVMe, and USB controllers before updating drivers so you can always roll back
    100% offline without needing internet access.
.PARAMETER Action
    List (default, read-only), Backup (export OEM .inf packages + manifest), or Restore (re-install backed-up .inf files).
.PARAMETER Scope
    Core (default: Display, Net, Bluetooth, Chipset/System, Storage, USB OEM packages) or All (every third-party oem*.inf driver).
.PARAMETER BackupDir
    Target folder for Backup or source folder for Restore (defaults to backups\drivers-YYYYMMDD-HHmmss or latest).
.PARAMETER CreateRestorePoint
    Also create a Windows System Restore Point (bypassing the 24-hour throttle) before exporting drivers.
.PARAMETER OpenSystemRestore
    When using -Action Restore, optionally launch Windows System Restore (rstrui.exe) after reinstalling .inf packages.
.PARAMETER DryRun
    Preview which OEM driver packages would be exported or restored without making any changes.
#>
param(
    [ValidateSet('List', 'Backup', 'Restore')]
    [string]$Action = 'List',
    [ValidateSet('Core', 'All')]
    [string]$Scope = 'Core',
    [string]$BackupDir,
    [switch]$CreateRestorePoint,
    [switch]$OpenSystemRestore,
    [switch]$Apply,
    [switch]$DryRun
)

$ErrorActionPreference = 'Continue'
. (Join-Path $PSScriptRoot 'lib\common.ps1')

$RepoRoot           = Get-CleanYourPCRepoRoot
$CleanYourPCVersion = Get-CleanYourPCVersion
$isAdmin            = Test-IsAdministrator

$BackupsRoots = @(
    (Join-Path $RepoRoot 'backups'),
    (Join-Path (Join-Path $env:LOCALAPPDATA 'CleanYourPC') 'backups')
)

function Get-DriverBackupFolders {
    $found = @()
    foreach ($root in $BackupsRoots) {
        if ($root -and (Test-Path $root)) {
            $found += @(Get-ChildItem -Path $root -Directory -Filter 'drivers-*' -ErrorAction SilentlyContinue)
        }
    }
    return @($found | Sort-Object Name -Descending)
}

function Get-OemDriverPackages {
    param([string]$FilterScope = 'Core')
    $coreClasses = @('Display', 'Net', 'Bluetooth', 'System', 'HDC', 'SCSIAdapter', 'USB')
    $allDrivers = @()
    try {
        $allDrivers = @(Get-CimInstance Win32_PnPSignedDriver -ErrorAction Stop | Where-Object {
            $_.InfName -match '^oem\d+\.inf$'
        })
    } catch {
        throw ("Cannot query installed OEM drivers via CIM/WMI ({0}). Run this script in an elevated Administrator PowerShell (outside restricted sandboxes)." -f $_.Exception.Message)
    }
    $selected = @()
    foreach ($d in $allDrivers) {
        if ($FilterScope -eq 'Core') {
            $cls = if ($d.DeviceClass) { $d.DeviceClass } else { '' }
            $name = if ($d.DeviceName) { $d.DeviceName } else { '' }
            $isCoreClass = ($coreClasses -contains $cls)
            if (-not $isCoreClass) { continue }
            if ($cls -eq 'System' -and $name -notmatch 'AMD|Intel|Chipset|GPIO|SMBus|I2C|PSP|PCI|Management Engine|Serial IO|Thermal|HID Event') {
                continue
            }
        }
        $dateStr = if ($d.DriverDate) {
            try { ([datetime]$d.DriverDate).ToString('yyyy-MM-dd') } catch { "$($d.DriverDate)" }
        } else { 'unknown' }
        $selected += [PSCustomObject]@{
            DeviceName    = if ($d.DeviceName) { $d.DeviceName.Trim() } else { 'Unknown Device' }
            DeviceClass   = if ($d.DeviceClass) { $d.DeviceClass } else { 'Other' }
            Manufacturer  = if ($d.Manufacturer) { $d.Manufacturer.Trim() } else { 'Unknown' }
            DriverVersion = if ($d.DriverVersion) { $d.DriverVersion } else { 'unknown' }
            DriverDate    = $dateStr
            InfName       = $d.InfName.ToLowerInvariant()
        }
    }
    return @($selected | Sort-Object DeviceClass, DeviceName, InfName -Unique)
}

Write-Host "========================================================================" -ForegroundColor Cyan
Write-Host ("  CleanYourPC v{0} — Offline Pre-Update Driver Backup & Rollback" -f $CleanYourPCVersion) -ForegroundColor Cyan
Write-Host "========================================================================" -ForegroundColor Cyan
Write-Host ("  Action: {0} | Scope: {1} | Admin: {2} | DryRun: {3}" -f $Action, $Scope, $isAdmin, $DryRun) -ForegroundColor DarkGray
Write-Host ""

if ($Action -eq 'List') {
    try {
        $pkgs = Get-OemDriverPackages -FilterScope $Scope
    } catch {
        Write-Host ("  [ERROR] {0}" -f $_.Exception.Message) -ForegroundColor Red
        exit 1
    }
    $uniqueInfs = @($pkgs | Select-Object -ExpandProperty InfName -Unique)
    Write-Host ("--- Exportable OEM Driver Packages ({0} devices / {1} unique .inf packages) ---" -f $pkgs.Count, $uniqueInfs.Count) -ForegroundColor Yellow
    foreach ($p in $pkgs) {
        Write-Host ("  [{0,-11}] {1} | v{2} ({3}) | {4}" -f $p.DeviceClass, $p.DeviceName, $p.DriverVersion, $p.DriverDate, $p.InfName)
    }

    Write-Host ""
    Write-Host "--- Existing Offline Driver Backups ---" -ForegroundColor Yellow
    $existing = Get-DriverBackupFolders
    if ($existing.Count -eq 0) {
        Write-Host "  No offline driver backups saved yet." -ForegroundColor DarkGray
    } else {
        $i = 1
        foreach ($dir in $existing) {
            $mf = Join-Path $dir.FullName 'drivers-manifest.json'
            if (Test-Path $mf) {
                $m = Get-Content $mf -Raw -Encoding UTF8 | ConvertFrom-Json
                Write-Host ("  [{0}] {1} | Created: {2} | Packages: {3}" -f $i, $dir.Name, $m.created_at, $m.exported_count) -ForegroundColor White
            } else {
                Write-Host ("  [{0}] {1}" -f $i, $dir.Name) -ForegroundColor White
            }
            $i++
        }
    }
    Write-Host ""
    Write-Host "  Tip: Run .\tools\driver-backup.ps1 -Action Backup -CreateRestorePoint (as Admin) before updating drivers." -ForegroundColor DarkGray
    exit 0
}

if ($Action -eq 'Backup') {
    try {
        $pkgs = Get-OemDriverPackages -FilterScope $Scope
    } catch {
        Write-Host ("  [ERROR] {0}" -f $_.Exception.Message) -ForegroundColor Red
        exit 1
    }
    $uniqueInfs = @($pkgs | Select-Object -ExpandProperty InfName -Unique)
    Write-Host ("Found {0} OEM driver package(s) across {1} device(s) for offline backup." -f $uniqueInfs.Count, $pkgs.Count) -ForegroundColor Cyan

    if ($DryRun) {
        foreach ($inf in $uniqueInfs) {
            $names = ($pkgs | Where-Object { $_.InfName -eq $inf } | Select-Object -ExpandProperty DeviceName -Unique) -join ', '
            Write-Host ("  [DRY-RUN] Would export {0} ({1})" -f $inf, $names) -ForegroundColor DarkGray
        }
        Write-Host ""
        Write-Host "[DRY-RUN] Preview complete. Zero files were written and no system changes were made." -ForegroundColor Green
        exit 0
    }

    if ($uniqueInfs.Count -eq 0) {
        Write-Host "No third-party OEM (.inf) driver packages matched scope '$Scope'. Nothing to export." -ForegroundColor Yellow
        exit 0
    }

    if (-not $isAdmin) {
        Write-Error "Exporting driver packages via pnputil requires Administrator privileges. Re-run as Administrator."
        exit 1
    }

    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $logsDir = Resolve-WritableDir -PreferredPath (Join-Path $RepoRoot 'logs') -FallbackLeaf 'logs' -Quiet
    $logFile = Get-UniquePath -BasePath (Join-Path $logsDir "driver-backup-$stamp") -Extension '.log'
    Write-CleanYourPCLog -Path $logFile -Message ("=== CleanYourPC Driver Backup v{0} | Scope={1} ===" -f $CleanYourPCVersion, $Scope)

    if (-not $BackupDir) {
        $backupsRoot = Resolve-WritableDir -PreferredPath (Join-Path $RepoRoot 'backups') -FallbackLeaf 'backups'
        $BackupDir = Get-UniquePath -BasePath (Join-Path $backupsRoot "drivers-$stamp")
    }
    New-Item -ItemType Directory -Path $BackupDir -Force | Out-Null

    if ($CreateRestorePoint) {
        Write-Host "[1/2] Creating Windows System Restore Point..." -ForegroundColor Cyan
        $rpRes = New-CleanYourPCRestorePoint -Description "CleanYourPC v$CleanYourPCVersion pre-driver-update backup" -LogPath $logFile
        if ($rpRes.Status -eq 'Created') {
            Write-Host "  [RESTORE-POINT] Windows System Restore Point created." -ForegroundColor Green
        } else {
            Write-Host ("  [RESTORE-POINT] Failed ({0}). Continuing with offline driver export." -f $rpRes.Message) -ForegroundColor Yellow
        }
    } else {
        Write-CleanYourPCLog -Path $logFile -Message "[RESTORE-POINT] Skipped (not requested)."
    }

    Write-Host ("[2/2] Exporting {0} OEM driver package(s) offline via pnputil..." -f $uniqueInfs.Count) -ForegroundColor Cyan
    $exported = 0
    $failed = 0
    foreach ($inf in $uniqueInfs) {
        $sub = Join-Path $BackupDir ($inf -replace '\.inf$', '')
        New-Item -ItemType Directory -Path $sub -Force | Out-Null
        $out = & pnputil.exe /export-driver $inf $sub 2>&1
        if ($LASTEXITCODE -eq 0) {
            $exported++
            Write-Host ("  [OK] Exported {0}" -f $inf) -ForegroundColor Green
            Write-CleanYourPCLog -Path $logFile -Message ("[OK] Exported {0}" -f $inf)
        } else {
            $failed++
            Remove-Item -LiteralPath $sub -Recurse -Force -ErrorAction SilentlyContinue
            Write-Host ("  [WARN] Could not export {0}: {1}" -f $inf, (($out | Out-String).Trim())) -ForegroundColor Yellow
            Write-CleanYourPCLog -Path $logFile -Message ("[WARN] Failed to export {0}" -f $inf)
        }
    }

    $manifest = [ordered]@{
        version        = $CleanYourPCVersion
        created_at     = (Get-Date -Format 'o')
        scope          = $Scope
        exported_count = $exported
        failed_count   = $failed
        drivers        = @($pkgs)
    }
    Write-Utf8NoBomFile -Path (Join-Path $BackupDir 'drivers-manifest.json') -Content ($manifest | ConvertTo-Json -Depth 5)
    Write-Host ""
    Write-Host ("Driver backup complete! Exported: {0} | Failed: {1}" -f $exported, $failed) -ForegroundColor Green
    Write-Host ("Saved to: {0}" -f $BackupDir) -ForegroundColor DarkGray
    Write-Host ("To roll back 100% offline anytime: .\tools\driver-backup.ps1 -Action Restore -BackupDir `"{0}`"" -f $BackupDir) -ForegroundColor DarkGray
    exit 0
}

if ($Action -eq 'Restore') {
    $targetDir = $BackupDir
    if (-not $targetDir) {
        $allBackups = Get-DriverBackupFolders
        if ($allBackups.Count -eq 0) {
            Write-Error "No CleanYourPC driver backups found under backups\drivers-*."
            exit 1
        }
        $targetDir = $allBackups[0].FullName
    }
    if (-not (Test-Path -Path $targetDir -PathType Container)) {
        Write-Error "Driver backup directory not found: $targetDir"
        exit 1
    }

    $infFiles = @(Get-ChildItem -Path $targetDir -Recurse -Filter '*.inf' -ErrorAction SilentlyContinue)
    if ($infFiles.Count -eq 0) {
        Write-Error "No exported .inf driver files found under: $targetDir"
        exit 1
    }

    Write-Host ("Found {0} backed-up .inf file(s) in {1}." -f $infFiles.Count, $targetDir) -ForegroundColor Cyan
    if ($DryRun) {
        foreach ($inf in $infFiles) {
            Write-Host ("  [DRY-RUN] Would reinstall {0}" -f $inf.Name) -ForegroundColor DarkGray
        }
        Write-Host ""
        Write-Host "[DRY-RUN] Preview complete. Zero drivers were modified." -ForegroundColor Green
        exit 0
    }

    if (-not $isAdmin) {
        Write-Error "Restoring driver packages via pnputil requires Administrator privileges. Re-run as Administrator."
        exit 1
    }

    if (-not $Apply) {
        Write-Host ""
        $confirm = (Read-Host ("Type YES to stage/install {0} backed-up driver .inf package(s) from '{1}' (anything else cancels)" -f $infFiles.Count, (Split-Path -Leaf $targetDir))).Trim()
        if ($confirm -ne 'YES') {
            Write-Host "Cancelled. No drivers were modified." -ForegroundColor Yellow
            exit 0
        }
    }

    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $logsDir = Resolve-WritableDir -PreferredPath (Join-Path $RepoRoot 'logs') -FallbackLeaf 'logs' -Quiet
    $logFile = Get-UniquePath -BasePath (Join-Path $logsDir "driver-restore-$stamp") -Extension '.log'
    Write-CleanYourPCLog -Path $logFile -Message ("=== CleanYourPC Driver Restore v{0} | Count={1} ===" -f $CleanYourPCVersion, $infFiles.Count)

    $restored = 0
    $stagedOnly = 0
    $failed = 0
    foreach ($inf in $infFiles) {
        $out = & pnputil.exe /add-driver $inf.FullName /install 2>&1
        if ($LASTEXITCODE -eq 0 -or $LASTEXITCODE -eq 3010) {
            $restored++
            Write-Host ("  [OK] Installed {0}" -f $inf.Name) -ForegroundColor Green
            Write-CleanYourPCLog -Path $logFile -Message ("[OK] Installed {0}" -f $inf.Name)
        } elseif ($LASTEXITCODE -eq 259) {
            $stagedOnly++
            Write-Host ("  [STAGED] Added {0} to driver store (a newer version is currently active; pick the older version in Device Manager or use System Restore to downgrade)." -f $inf.Name) -ForegroundColor Cyan
            Write-CleanYourPCLog -Path $logFile -Message ("[STAGED] {0} (ExitCode=259: newer driver active)" -f $inf.Name)
        } else {
            $failed++
            Write-Host ("  [WARN] pnputil returned {0} for {1}" -f $LASTEXITCODE, $inf.Name) -ForegroundColor Yellow
            Write-CleanYourPCLog -Path $logFile -Message ("[WARN] Failed {0} (ExitCode={1})" -f $inf.Name, $LASTEXITCODE)
        }
    }

    Write-Host ""
    Write-Host ("Driver restore finished! Installed: {0} | Staged in store: {1} | Failed: {2}." -f $restored, $stagedOnly, $failed) -ForegroundColor Green
    if ($stagedOnly -gt 0) {
        Write-Host "Tip: To force-downgrade an active newer driver, open Device Manager -> Device -> Properties -> Driver -> Roll Back Driver (or run System Restore via rstrui.exe)." -ForegroundColor Yellow
    }
    if ($OpenSystemRestore) {
        Start-Process 'rstrui.exe'
    }
    exit 0
}
