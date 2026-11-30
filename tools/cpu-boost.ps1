<#
.SYNOPSIS
    CleanYourPC v0.5.0 — Universal Windows 10 & 11 CPU Boost Mode Switcher (AMD Ryzen & Intel).
.DESCRIPTION
    100% offline, zero external dependencies, works on any active Windows power plan.
    Uses Windows' native Processor Performance Boost Mode (PERFBOOSTMODE) — no third-party
    kernel drivers required, instant effect (no reboot), and 1-command reversible.
.PARAMETER Mode
    Status (default, read-only), EfficientAggressive (4 - balanced/cooler), Disabled (0 - coolest/quietest),
    Aggressive (2 - stock Windows max turbo), or Enabled (1).
.PARAMETER Scope
    AC (plugged-in only, default), DC (battery only), or Both.
.PARAMETER DryRun
    Show what would change without modifying the power plan.
#>
param(
    [ValidateSet('Status', 'EfficientAggressive', 'Disabled', 'Aggressive', 'Enabled')]
    [string]$Mode = 'Status',
    [ValidateSet('AC', 'DC', 'Both')]
    [string]$Scope = 'AC',
    [switch]$DryRun
)

$ErrorActionPreference = 'Continue'
$VersionFile        = Join-Path (Split-Path -Parent $PSScriptRoot) 'VERSION'
$CleanYourPCVersion = if (Test-Path $VersionFile) { (Get-Content $VersionFile -Raw).Trim() } else { '0.5.1' }
$SubProcessor       = '54533251-82be-4824-96c1-47b60b740d00'
$BoostGuid    = 'be337238-0d82-4146-a960-4f3749d470c7'

$modeMap = @{
    'Disabled'            = 0
    'Enabled'             = 1
    'Aggressive'          = 2
    'EfficientAggressive' = 4
}
$indexToName = @{
    0 = 'Disabled (0 - Coolest & Quietest, Base Clock)'
    1 = 'Enabled (1)'
    2 = 'Aggressive (2 - Stock Windows Default, Max Turbo)'
    3 = 'Efficient Enabled (3)'
    4 = 'Efficient Aggressive (4 - Recommended Balance: High FPS, Lower Heat)'
    5 = 'Aggressive At Guaranteed (5)'
    6 = 'Efficient Aggressive At Guaranteed (6)'
}

$activeLine = powercfg /getactivescheme 2>$null
if (-not ($activeLine -match '([0-9a-fA-F-]{36})')) {
    Write-Error "Could not determine active Windows power scheme."
    exit 1
}
$activeGuid = $matches[1]
$planName   = ($activeLine -replace '.*\((.+)\).*', '$1').Trim()

function Get-BoostIndices {
    param([string]$PlanGuid)
    $out = (powercfg /query $PlanGuid $SubProcessor $BoostGuid 2>$null) -join "`n"
    $ac = $null; $dc = $null
    if ($out -match 'Current AC Power Setting Index:\s*0x([0-9a-fA-F]+)') { $ac = [Convert]::ToInt32($matches[1], 16) }
    if ($out -match 'Current DC Power Setting Index:\s*0x([0-9a-fA-F]+)') { $dc = [Convert]::ToInt32($matches[1], 16) }
    return [PSCustomObject]@{ AC = $ac; DC = $dc }
}

function Format-ModeLabel {
    param($Idx)
    if ($null -eq $Idx) { return 'Unknown' }
    if ($indexToName.ContainsKey([int]$Idx)) { return $indexToName[[int]$Idx] }
    return "Custom ($Idx)"
}

$current = Get-BoostIndices -PlanGuid $activeGuid

Write-Host "========================================================================" -ForegroundColor Cyan
Write-Host ("  CleanYourPC v{0} — Universal CPU Boost Mode (PERFBOOSTMODE)" -f $CleanYourPCVersion) -ForegroundColor Cyan
Write-Host "========================================================================" -ForegroundColor Cyan
Write-Host ("  Active Plan : {0} ({1})" -f $planName, $activeGuid) -ForegroundColor DarkGray
Write-Host ("  Current AC  : {0}" -f (Format-ModeLabel $current.AC)) -ForegroundColor White
Write-Host ("  Current DC  : {0}" -f (Format-ModeLabel $current.DC)) -ForegroundColor White

if ($Mode -eq 'Status') {
    Write-Host ""
    Write-Host "Available modes (instant, no reboot needed):" -ForegroundColor Yellow
    Write-Host "  .\tools\cpu-boost.ps1 -Mode EfficientAggressive   # Best balance (cooler fans, strong boost)"
    Write-Host "  .\tools\cpu-boost.ps1 -Mode Disabled              # Coolest & quietest (great for older laptops)"
    Write-Host "  .\tools\cpu-boost.ps1 -Mode Aggressive            # Stock Windows default (maximum boost)"
    exit 0
}

$targetIdx = $modeMap[$Mode]
Write-Host ""
Write-Host ("  Target Mode : {0} (index={1}, Scope={2})" -f $Mode, $targetIdx, $Scope) -ForegroundColor Cyan

if ($DryRun) {
    Write-Host "[DRY-RUN] Preview complete. No power plan settings were changed." -ForegroundColor Green
    exit 0
}

if ($Scope -in @('AC', 'Both')) {
    powercfg /setacvalueindex $activeGuid $SubProcessor $BoostGuid $targetIdx | Out-Null
}
if ($Scope -in @('DC', 'Both')) {
    powercfg /setdcvalueindex $activeGuid $SubProcessor $BoostGuid $targetIdx | Out-Null
}
powercfg /setactive $activeGuid | Out-Null

$after = Get-BoostIndices -PlanGuid $activeGuid
Write-Host ("  [OK] Updated! New AC: {0} | New DC: {1}" -f (Format-ModeLabel $after.AC), (Format-ModeLabel $after.DC)) -ForegroundColor Green
Write-Host "  To revert anytime, run: .\tools\cpu-boost.ps1 -Mode Aggressive" -ForegroundColor DarkGray
