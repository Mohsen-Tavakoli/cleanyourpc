<#
.SYNOPSIS
    CleanYourPC — Safe Opt-In Windows System Integrity Check & Repair Helper (DISM + SFC).
.DESCRIPTION
    Uses only built-in Windows servicing tools (DISM.exe and sfc.exe) with zero third-party
    downloads or registry hacks:
      - Check  (default, read-only): Runs `DISM /Online /Cleanup-Image /CheckHealth` and reports
        component store health plus pending-reboot state.
      - Scan   (read-only, deeper):  Runs `DISM /Online /Cleanup-Image /ScanHealth`.
      - Repair (requires Admin):     Runs `DISM /Online /Cleanup-Image /RestoreHealth` followed by
        `sfc /scannow`, writing a sanitized session log to `logs\system-repair-*.log`.
.PARAMETER Mode
    Check (default), Scan, or Repair.
.PARAMETER DryRun
    Preview the exact commands that would run without invoking DISM/SFC modifications.
.PARAMETER Apply
    Skip interactive confirmation when -Mode Repair is invoked by an AI agent after user approval.
.PARAMETER LogFile
    Optional path for a sanitized session log.
#>
param(
    [ValidateSet('Check', 'Scan', 'Repair')]
    [string]$Mode = 'Check',
    [switch]$DryRun,
    [switch]$Apply,
    [string]$LogFile
)

$ErrorActionPreference = 'Continue'
. (Join-Path $PSScriptRoot 'lib\common.ps1')

$RepoRoot           = Get-CleanYourPCRepoRoot
$CleanYourPCVersion = Get-CleanYourPCVersion
$isAdmin            = Test-IsAdministrator

function Test-PendingReboot {
    $reasons = @()
    if (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') {
        $reasons += 'Component Based Servicing'
    }
    if (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') {
        $reasons += 'Windows Update'
    }
    $pfro = Get-RegValueState -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager' -Name 'PendingFileRenameOperations'
    if ($pfro.HasValue -and $pfro.Value) {
        $reasons += 'PendingFileRenameOperations'
    }
    return @($reasons)
}

Write-Host "========================================================================" -ForegroundColor Cyan
Write-Host ("  CleanYourPC v{0} — Safe Windows System Integrity Helper (DISM / SFC)" -f $CleanYourPCVersion) -ForegroundColor Cyan
Write-Host "========================================================================" -ForegroundColor Cyan
Write-Host ("  Mode: {0} | DryRun: {1} | Admin: {2}" -f $Mode, $DryRun, $isAdmin) -ForegroundColor DarkGray
Write-Host ""

$pendingReasons = Test-PendingReboot
if ($pendingReasons.Count -gt 0) {
    Write-Host ("  [INFO] Windows reports a pending reboot ({0})." -f ($pendingReasons -join ', ')) -ForegroundColor Yellow
} else {
    Write-Host "  [OK]   No pending Windows servicing reboot detected." -ForegroundColor Green
}

if ($DryRun) {
    Write-Host ""
    Write-Host "--- Planned Integrity Commands (Dry-Run) ---" -ForegroundColor Yellow
    switch ($Mode) {
        'Check'  { Write-Host "  1. DISM.exe /Online /Cleanup-Image /CheckHealth   (read-only, fast)" }
        'Scan'   { Write-Host "  1. DISM.exe /Online /Cleanup-Image /ScanHealth    (read-only, deep scan)" }
        'Repair' {
            Write-Host "  1. DISM.exe /Online /Cleanup-Image /RestoreHealth (repairs Windows component store; requires Admin)"
            Write-Host "  2. sfc.exe /scannow                               (verifies & repairs protected system files; requires Admin)"
        }
    }
    Write-Host ""
    Write-Host "[DRY-RUN] Preview complete. Zero system commands were executed." -ForegroundColor Green
    exit 0
}

if (-not $isAdmin) {
    Write-Error "DISM / SFC servicing commands require Administrator privileges. Right-click CleanYourPC.bat (or PowerShell) and choose 'Run as administrator'."
    exit 1
}

if ($Mode -eq 'Repair' -and -not $Apply) {
    Write-Host ""
    Write-Host "This will run official Windows repair tools:" -ForegroundColor White
    Write-Host "  1) DISM /Online /Cleanup-Image /RestoreHealth" -ForegroundColor DarkGray
    Write-Host "  2) sfc /scannow" -ForegroundColor DarkGray
    Write-Host "Note: This can take 5-15 minutes and does NOT touch personal files or installed apps." -ForegroundColor DarkGray
    $confirm = Read-HostTrimmed -Prompt "Type YES to start Windows integrity repair (anything else cancels)"
    if ($confirm -ne 'YES') {
        Write-Host "Cancelled. Nothing was modified." -ForegroundColor Yellow
        exit 0
    }
}

if (-not $LogFile) {
    $logsDir = Resolve-WritableDir -PreferredPath (Join-Path $RepoRoot 'logs') -FallbackLeaf 'logs' -Quiet
    $LogFile = Get-UniquePath -BasePath (Join-Path $logsDir ("system-repair-{0}" -f (Get-Date -Format 'yyyyMMdd-HHmmss'))) -Extension '.log'
} else {
    $lp = Split-Path -Parent $LogFile
    if ($lp) { New-Item -ItemType Directory -Path $lp -Force | Out-Null }
}

Write-CleanYourPCLog -Path $LogFile -Message ("=== CleanYourPC System Integrity Helper v{0} | Mode={1} ===" -f $CleanYourPCVersion, $Mode)

$exitCode = 0
switch ($Mode) {
    'Check' {
        Write-Host "`nRunning read-only component store health check (DISM /CheckHealth)..." -ForegroundColor Cyan
        & DISM.exe /Online /Cleanup-Image /CheckHealth 2>&1 | ForEach-Object {
            $line = "$_"
            Write-Host "  $line"
            Write-CleanYourPCLog -Path $LogFile -Message "[DISM-CHECK] $line"
        }
        $exitCode = $LASTEXITCODE
    }
    'Scan' {
        Write-Host "`nRunning read-only deep component store scan (DISM /ScanHealth)..." -ForegroundColor Cyan
        & DISM.exe /Online /Cleanup-Image /ScanHealth 2>&1 | ForEach-Object {
            $line = "$_"
            Write-Host "  $line"
            Write-CleanYourPCLog -Path $LogFile -Message "[DISM-SCAN] $line"
        }
        $exitCode = $LASTEXITCODE
    }
    'Repair' {
        Write-Host "`n[1/2] Running DISM /Online /Cleanup-Image /RestoreHealth (streaming progress live)..." -ForegroundColor Cyan
        & DISM.exe /Online /Cleanup-Image /RestoreHealth 2>&1 | ForEach-Object {
            $line = "$_"
            Write-Host "  $line"
            Write-CleanYourPCLog -Path $LogFile -Message "[DISM-REPAIR] $line"
        }
        $dismCode = $LASTEXITCODE

        Write-Host "`n[2/2] Running sfc /scannow (streaming progress live)..." -ForegroundColor Cyan
        & sfc.exe /scannow 2>&1 | ForEach-Object {
            $cleanLine = ("$_" -replace "`0", '').Trim()
            if ($cleanLine) {
                Write-Host "  $cleanLine"
                Write-CleanYourPCLog -Path $LogFile -Message "[SFC] $cleanLine"
            }
        }
        $sfcCode = $LASTEXITCODE
        $exitCode = if ($dismCode -ne 0) { $dismCode } else { $sfcCode }
    }
}

Write-Host ""
if ($exitCode -eq 0) {
    Write-Host ("Integrity {0} finished cleanly (exit code 0)." -f $Mode) -ForegroundColor Green
} else {
    Write-Host ("Integrity {0} finished with exit code {1}. Review the log for details." -f $Mode, $exitCode) -ForegroundColor Yellow
}
Write-Host ("Sanitized log: {0}" -f $LogFile) -ForegroundColor DarkGray
exit $exitCode
