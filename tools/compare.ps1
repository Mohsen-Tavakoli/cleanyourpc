<#
.SYNOPSIS
    CleanYourPC — 100% Offline Before-vs-After Snapshot Comparator (Zero Python Required).
.DESCRIPTION
    Compares two sanitized `tools\audit.ps1` JSON snapshots using stock Windows PowerShell 5.1.
    Normalizes per-user Windows service session suffixes (e.g., `AarSvc_41c40` -> `AarSvc_<session>`),
    tracks `start_mode` changes (Disabled / Manual) rather than transient Running/Stopped churn,
    and supports human-readable text, Markdown (`-Markdown`), and structured JSON (`-Json`).
.PARAMETER Before
    Path to the baseline ("before") audit snapshot JSON. If omitted along with -After, automatically
    compares the oldest and newest snapshots found in `snapshots\`.
.PARAMETER After
    Path to the post-cleanup ("after") audit snapshot JSON.
.PARAMETER Markdown
    Emit a GitHub-Flavored Markdown comparison table.
.PARAMETER Json
    Emit machine-readable comparison JSON to stdout.
#>
param(
    [string]$Before,
    [string]$After,
    [switch]$Markdown,
    [switch]$Json
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'lib\common.ps1')

$RepoRoot           = Get-CleanYourPCRepoRoot
$CleanYourPCVersion = Get-CleanYourPCVersion

function Normalize-PerUserServiceName {
    param([string]$Name)
    if (-not $Name) { return '' }
    return ($Name -replace '_[0-9a-fA-F]{4,}$', '_<session>')
}

$script:InvCulture = [System.Globalization.CultureInfo]::InvariantCulture

function Format-InvariantNum {
    param($Value)
    if ($null -eq $Value) { return 'n/a' }
    if ($Value -is [IFormattable]) {
        return $Value.ToString($null, $script:InvCulture)
    }
    return "$Value"
}

function Format-SignedDelta {
    param($Value, [string]$Unit = '')
    if ($null -eq $Value) { return 'n/a' }
    $num = [double]$Value
    $sign = if ($num -gt 0) { '+' } else { '' }
    return ("{0}{1}{2}" -f $sign, (Format-InvariantNum $Value), $Unit)
}

function Get-SnapshotMetrics {
    param($Snap)
    $m = if ($Snap.PSObject.Properties['metrics'] -and $Snap.metrics) { $Snap.metrics } else { $null }

    $ramFree = if ($m -and $m.PSObject.Properties['ram_free_gb']) { $m.ram_free_gb } else { $null }
    $cFree   = if ($m -and $m.PSObject.Properties['c_free_gb']) { $m.c_free_gb } else { $null }

    $runSvcs = $null
    if ($m -and $m.PSObject.Properties['running_services'] -and $null -ne $m.running_services) {
        $runSvcs = [int]$m.running_services
    } else {
        $runSvcs = @($Snap.services | Where-Object { $_ -and "$($_.state)".ToLowerInvariant() -eq 'running' }).Count
    }

    $appxCnt = $null
    if ($m -and $m.PSObject.Properties['appx_count'] -and $null -ne $m.appx_count) {
        $appxCnt = [int]$m.appx_count
    } else {
        $appxCnt = @($Snap.appx | Where-Object { $_ }).Count
    }

    $startupCnt = $null
    if ($m -and $m.PSObject.Properties['startup_count'] -and $null -ne $m.startup_count) {
        $startupCnt = [int]$m.startup_count
    } else {
        $startupCnt = @($Snap.startup | Where-Object { $_ -and (-not $_.PSObject.Properties['enabled'] -or $_.enabled -ne $false) }).Count
    }

    $startupDis = if ($m -and $m.PSObject.Properties['startup_disabled'] -and $null -ne $m.startup_disabled) {
        [int]$m.startup_disabled
    } else {
        @($Snap.startup | Where-Object { $_ -and $_.PSObject.Properties['enabled'] -and $_.enabled -eq $false }).Count
    }

    return [ordered]@{
        ram_free_gb      = $ramFree
        c_free_gb        = $cFree
        running_services = $runSvcs
        appx_count       = $appxCnt
        startup_count    = $startupCnt
        startup_disabled = $startupDis
    }
}

function Get-NumericDelta {
    param($BeforeVal, $AfterVal, [bool]$IsFloat = $false)
    if ($null -eq $BeforeVal -or $null -eq $AfterVal) { return $null }
    if ($IsFloat) {
        return [math]::Round(([double]$AfterVal - [double]$BeforeVal), 2)
    }
    return ([int]$AfterVal - [int]$BeforeVal)
}

# Auto-discover snapshots if -Before / -After omitted
if (-not $Before -and -not $After) {
    $snapDir = Join-Path $RepoRoot 'snapshots'
    $allSnaps = @()
    if (Test-Path $snapDir) {
        $allSnaps = @(Get-ChildItem -Path $snapDir -Filter '*.json' -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime, Name)
    }
    if ($allSnaps.Count -lt 2) {
        Write-Error "Need at least 2 audit snapshots in '$snapDir' (or pass -Before <file1.json> -After <file2.json>)."
        exit 1
    }
    $Before = $allSnaps[0].FullName
    $After  = $allSnaps[$allSnaps.Count - 1].FullName
} elseif (-not $Before -or -not $After) {
    Write-Error "Please supply both -Before <before.json> and -After <after.json> (or omit both to auto-select from snapshots\)."
    exit 2
}

if (-not (Test-Path -LiteralPath $Before)) { Write-Error "Before snapshot not found: $Before"; exit 1 }
if (-not (Test-Path -LiteralPath $After))  { Write-Error "After snapshot not found: $After";  exit 1 }

$bSnap = Get-Content -LiteralPath $Before -Raw -Encoding UTF8 | ConvertFrom-Json
$aSnap = Get-Content -LiteralPath $After  -Raw -Encoding UTF8 | ConvertFrom-Json

$bm = Get-SnapshotMetrics -Snap $bSnap
$am = Get-SnapshotMetrics -Snap $aSnap

$bAppx = @{}
foreach ($a in @($bSnap.appx)) { if ($a) { $bAppx["$a"] = $true } }
$aAppx = @{}
foreach ($a in @($aSnap.appx)) { if ($a) { $aAppx["$a"] = $true } }
$removedAppx = @($bAppx.Keys | Where-Object { -not $aAppx.ContainsKey($_) } | Sort-Object)

$bSvcs = @{}
foreach ($s in @($bSnap.services)) {
    if ($s -and $s.name) {
        $norm = Normalize-PerUserServiceName -Name "$($s.name)"
        $bSvcs[$norm] = "$($s.start_mode)".ToLowerInvariant()
    }
}
$aSvcs = @{}
foreach ($s in @($aSnap.services)) {
    if ($s -and $s.name) {
        $norm = Normalize-PerUserServiceName -Name "$($s.name)"
        $aSvcs[$norm] = "$($s.start_mode)".ToLowerInvariant()
    }
}

$disabledServices = @($bSvcs.Keys | Where-Object { $bSvcs[$_] -ne 'disabled' -and $aSvcs.ContainsKey($_) -and $aSvcs[$_] -eq 'disabled' } | Sort-Object)
$manualServices   = @($bSvcs.Keys | Where-Object { $bSvcs[$_] -in @('auto', 'automatic') -and $aSvcs.ContainsKey($_) -and $aSvcs[$_] -eq 'manual' } | Sort-Object)

$bTasks = @{}
foreach ($t in @($bSnap.tasks)) { if ($t -and $t.name) { $bTasks["$($t.name)"] = "$($t.state)".ToLowerInvariant() } }
$aTasks = @{}
foreach ($t in @($aSnap.tasks)) { if ($t -and $t.name) { $aTasks["$($t.name)"] = "$($t.state)".ToLowerInvariant() } }
$disabledTasks = @($bTasks.Keys | Where-Object { $bTasks[$_] -ne 'disabled' -and $aTasks.ContainsKey($_) -and $aTasks[$_] -eq 'disabled' } | Sort-Object)

$bStart = @{}
foreach ($st in @($bSnap.startup)) {
    if ($st -and $st.name -and (-not $st.PSObject.Properties['enabled'] -or $st.enabled -ne $false)) { $bStart["$($st.name)"] = $true }
}
$aStart = @{}
foreach ($st in @($aSnap.startup)) {
    if ($st -and $st.name -and (-not $st.PSObject.Properties['enabled'] -or $st.enabled -ne $false)) { $aStart["$($st.name)"] = $true }
}
$removedStartup = @($bStart.Keys | Where-Object { -not $aStart.ContainsKey($_) } | Sort-Object)

$bTraps = @{}
foreach ($tr in @($bSnap.traps)) { if ($tr) { $bTraps["$tr"] = $true } }
$aTraps = @{}
foreach ($tr in @($aSnap.traps)) { if ($tr) { $aTraps["$tr"] = $true } }
$resolvedTraps  = @($bTraps.Keys | Where-Object { -not $aTraps.ContainsKey($_) } | Sort-Object)
$remainingTraps = @($aTraps.Keys | Sort-Object)

$degradedWarn = (($bSnap.PSObject.Properties['degraded'] -and $bSnap.degraded) -or ($aSnap.PSObject.Properties['degraded'] -and $aSnap.degraded))

$diff = [ordered]@{
    before_file       = (Split-Path -Leaf $Before)
    after_file        = (Split-Path -Leaf $After)
    degraded_warning  = [bool]$degradedWarn
    before_metrics    = $bm
    after_metrics     = $am
    deltas            = [ordered]@{
        ram_free_gb      = (Get-NumericDelta -BeforeVal $bm.ram_free_gb      -AfterVal $am.ram_free_gb      -IsFloat $true)
        c_free_gb        = (Get-NumericDelta -BeforeVal $bm.c_free_gb        -AfterVal $am.c_free_gb        -IsFloat $true)
        running_services = (Get-NumericDelta -BeforeVal $bm.running_services -AfterVal $am.running_services -IsFloat $false)
        appx_count       = (Get-NumericDelta -BeforeVal $bm.appx_count       -AfterVal $am.appx_count       -IsFloat $false)
        startup_count    = (Get-NumericDelta -BeforeVal $bm.startup_count    -AfterVal $am.startup_count    -IsFloat $false)
    }
    removed_appx      = @($removedAppx)
    disabled_services = @($disabledServices)
    manual_services   = @($manualServices)
    disabled_tasks    = @($disabledTasks)
    removed_startup   = @($removedStartup)
    resolved_traps    = @($resolvedTraps)
    remaining_traps   = @($remainingTraps)
}

if ($Json) {
    Write-Output ($diff | ConvertTo-Json -Depth 6)
    exit 0
}

if ($Markdown) {
    $lines = @(
        '## Measured Before vs. After',
        ''
    )
    if ($degradedWarn) {
        $lines += '> **Warning:** One or both snapshots were marked `degraded` (CIM/WMI unavailable). Re-capture in an Administrator PowerShell for reliable deltas.'
        $lines += ''
    }
    $lines += @(
        '| Metric | Before | After | Delta |',
        '|---|---:|---:|---|'
    )
    if ($null -ne $bm.ram_free_gb -and $null -ne $am.ram_free_gb) {
        $lines += ("| **Idle Free RAM** | ``{0} GB`` | ``{1} GB`` | **{2}** |" -f (Format-InvariantNum $bm.ram_free_gb), (Format-InvariantNum $am.ram_free_gb), (Format-SignedDelta $diff.deltas.ram_free_gb ' GB'))
    }
    $lines += ("| **Running Services** | ``{0}`` | ``{1}`` | **{2}** |" -f $bm.running_services, $am.running_services, (Format-SignedDelta $diff.deltas.running_services))
    $lines += ("| **Non-Framework Appx** | ``{0}`` | ``{1}`` | **{2}** |" -f $bm.appx_count, $am.appx_count, (Format-SignedDelta $diff.deltas.appx_count))
    $lines += ("| **Startup Entries** | ``{0}`` | ``{1}`` | **{2}** |" -f $bm.startup_count, $am.startup_count, (Format-SignedDelta $diff.deltas.startup_count))
    if ($null -ne $bm.c_free_gb -and $null -ne $am.c_free_gb) {
        $lines += ("| **C: Drive Free Space** | ``{0} GB`` | ``{1} GB`` | **{2}** |" -f (Format-InvariantNum $bm.c_free_gb), (Format-InvariantNum $am.c_free_gb), (Format-SignedDelta $diff.deltas.c_free_gb ' GB'))
    }
    Write-Output ($lines -join "`n")
    exit 0
}

Write-Host "========================================================================" -ForegroundColor Cyan
Write-Host ("  CleanYourPC v{0} — Before vs. After Snapshot Comparison (Offline)" -f $CleanYourPCVersion) -ForegroundColor Cyan
Write-Host "========================================================================" -ForegroundColor Cyan
Write-Host ("  Before : {0}" -f $Before) -ForegroundColor DarkGray
Write-Host ("  After  : {0}" -f $After) -ForegroundColor DarkGray
if ($degradedWarn) {
    Write-Host "  [WARN] One or both snapshots were marked degraded (CIM/WMI blocked). Re-capture in Admin PowerShell." -ForegroundColor Yellow
}
Write-Host ""
if ($null -ne $bm.ram_free_gb -and $null -ne $am.ram_free_gb) {
    Write-Host ("  Idle Free RAM     : {0} GB -> {1} GB ({2})" -f (Format-InvariantNum $bm.ram_free_gb), (Format-InvariantNum $am.ram_free_gb), (Format-SignedDelta $diff.deltas.ram_free_gb ' GB'))
}
Write-Host ("  Running Services  : {0} -> {1} ({2})" -f $bm.running_services, $am.running_services, (Format-SignedDelta $diff.deltas.running_services))
Write-Host ("  Store Apps (Appx) : {0} -> {1} ({2})" -f $bm.appx_count, $am.appx_count, (Format-SignedDelta $diff.deltas.appx_count))
$disNote = if ($am.startup_disabled -gt 0) { " (+$($am.startup_disabled) disabled in Task Manager)" } else { '' }
Write-Host ("  Active Startups   : {0} -> {1} ({2}){3}" -f $bm.startup_count, $am.startup_count, (Format-SignedDelta $diff.deltas.startup_count), $disNote)
if ($null -ne $bm.c_free_gb -and $null -ne $am.c_free_gb) {
    Write-Host ("  C: Free Space     : {0} GB -> {1} GB ({2})" -f (Format-InvariantNum $bm.c_free_gb), (Format-InvariantNum $am.c_free_gb), (Format-SignedDelta $diff.deltas.c_free_gb ' GB'))
}
Write-Host "------------------------------------------------------------------------" -ForegroundColor DarkGray
Write-Host ("  Removed Appx      : {0}" -f $removedAppx.Count) -ForegroundColor Green
if ($removedAppx.Count -gt 0) { Write-Host ("                      {0}" -f ($removedAppx -join ', ')) -ForegroundColor DarkGray }
Write-Host ("  Disabled Services : {0}  |  Set to Manual: {1}  (start_mode changes; per-user suffixes normalized)" -f $disabledServices.Count, $manualServices.Count) -ForegroundColor Green
if ($disabledServices.Count -gt 0) { Write-Host ("                      Disabled: {0}" -f ($disabledServices -join ', ')) -ForegroundColor DarkGray }
if ($manualServices.Count -gt 0)   { Write-Host ("                      Manual  : {0}" -f ($manualServices -join ', ')) -ForegroundColor DarkGray }
Write-Host ("  Disabled Tasks    : {0}" -f $disabledTasks.Count) -ForegroundColor Green
Write-Host ("  Removed Startup   : {0}" -f $removedStartup.Count) -ForegroundColor Green
Write-Host ("  Resolved Traps    : {0}  |  Remaining: {1}" -f $resolvedTraps.Count, $remainingTraps.Count) -ForegroundColor Cyan
