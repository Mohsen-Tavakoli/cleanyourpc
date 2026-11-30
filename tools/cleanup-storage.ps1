<#
.SYNOPSIS
    CleanYourPC v0.5.0 — Safe, Opt-In Storage Cleanup (%TEMP% & Optional Official DISM).
.DESCRIPTION
    100% offline, zero external dependencies. Scans recoverable temp space first and NEVER
    touches Documents, Desktop, Pictures, Downloads, OneDrive, or personal files.
.PARAMETER DryRun
    Scan and report recoverable space without deleting anything.
.PARAMETER IncludeDism
    Also run official Windows Component Store cleanup (`DISM /StartComponentCleanup`, requires Admin).
.PARAMETER Apply
    Non-interactively apply cleanup (for AI agents after explicit user confirmation).
#>
param(
    [switch]$DryRun,
    [switch]$IncludeDism,
    [switch]$Apply
)

$ErrorActionPreference = 'Continue'
$VersionFile        = Join-Path (Split-Path -Parent $PSScriptRoot) 'VERSION'
$CleanYourPCVersion = if (Test-Path $VersionFile) { (Get-Content $VersionFile -Raw).Trim() } else { '0.5.1' }
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator
)

function Get-FolderSizeMB {
    param([string]$FolderPath)
    if (-not (Test-Path $FolderPath)) { return 0.0 }
    $sum = (Get-ChildItem -Path $FolderPath -Recurse -Force -ErrorAction SilentlyContinue | Measure-Object -Property Length -Sum).Sum
    if (-not $sum) { return 0.0 }
    return [math]::Round($sum / 1MB, 1)
}

Write-Host "========================================================================" -ForegroundColor Cyan
Write-Host ("  CleanYourPC v{0} — Safe Opt-In Storage Cleanup" -f $CleanYourPCVersion) -ForegroundColor Cyan
Write-Host "========================================================================" -ForegroundColor Cyan
Write-Host ("  Mode: {0} | Admin: {1} | IncludeDism: {2}" -f ($(if ($DryRun) { 'DRY-RUN (Preview Only)' } else { 'CLEANUP' }), $isAdmin, $IncludeDism)) -ForegroundColor DarkGray
Write-Host "  Safety: NEVER touches Documents, Desktop, Downloads, Pictures, or OneDrive." -ForegroundColor DarkGray
Write-Host ""

$userTemp = $env:TEMP
$winTemp  = Join-Path $env:SystemRoot 'Temp'
$userMB   = Get-FolderSizeMB $userTemp
$winMB    = if ($isAdmin) { Get-FolderSizeMB $winTemp } else { 0.0 }

Write-Host ("  Scan: User %TEMP%       : ~{0} MB" -f $userMB) -ForegroundColor White
if ($isAdmin) {
    Write-Host ("  Scan: Windows\Temp      : ~{0} MB" -f $winMB) -ForegroundColor White
} else {
    Write-Host "  Scan: Windows\Temp      : (requires Admin)" -ForegroundColor DarkGray
}
if ($IncludeDism) {
    if ($isAdmin) {
        Write-Host "  Plan: Official DISM /StartComponentCleanup (cleans superseded Windows Update files)" -ForegroundColor Yellow
    } else {
        Write-Host "  Note: -IncludeDism requires Administrator privileges (will be skipped)." -ForegroundColor Yellow
    }
}

if ($DryRun) {
    Write-Host ""
    Write-Host "[DRY-RUN] Scan complete. Zero files were deleted." -ForegroundColor Green
    exit 0
}

if (-not $Apply) {
    Write-Host ""
    $confirm = (Read-Host "Type YES to safely clear temp files (anything else cancels)").Trim()
    if ($confirm -ne 'YES') {
        Write-Host "Cancelled. Nothing was deleted." -ForegroundColor Yellow
        exit 0
    }
}

$beforeUser = $userMB
Get-ChildItem -Path $userTemp -Force -ErrorAction SilentlyContinue | ForEach-Object {
    Remove-Item -LiteralPath $_.FullName -Recurse -Force -ErrorAction SilentlyContinue
}
$afterUser = Get-FolderSizeMB $userTemp
$freedUser = [math]::Round([math]::Max(0, $beforeUser - $afterUser), 1)
Write-Host ("  [OK] Freed ~{0} MB from User %TEMP% (in-use files skipped safely)." -f $freedUser) -ForegroundColor Green

if ($isAdmin -and (Test-Path $winTemp)) {
    $beforeWin = $winMB
    Get-ChildItem -Path $winTemp -Force -ErrorAction SilentlyContinue | ForEach-Object {
        Remove-Item -LiteralPath $_.FullName -Recurse -Force -ErrorAction SilentlyContinue
    }
    $afterWin = Get-FolderSizeMB $winTemp
    $freedWin = [math]::Round([math]::Max(0, $beforeWin - $afterWin), 1)
    Write-Host ("  [OK] Freed ~{0} MB from Windows\Temp." -f $freedWin) -ForegroundColor Green
}

if ($IncludeDism -and $isAdmin) {
    Write-Host "  Running official Windows Component Store Cleanup (DISM) — this may take 1-3 minutes..." -ForegroundColor Cyan
    dism.exe /Online /Cleanup-Image /StartComponentCleanup | Out-Null
    Write-Host ("  [OK] DISM Component Cleanup finished (ExitCode={0})." -f $LASTEXITCODE) -ForegroundColor Green
}

Write-Host ""
Write-Host "Storage cleanup complete!" -ForegroundColor Green
