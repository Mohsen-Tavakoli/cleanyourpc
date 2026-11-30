<#
.SYNOPSIS
    CleanYourPC — 100% Offline, Interactive 1-by-1 Windows 10 & 11 Cleaner & Tuner.
.DESCRIPTION
    Works on any Windows 10 or Windows 11 PC (any brand or custom desktop) completely offline.
    Scans THIS PC first, matches installed Appx packages, Windows Services, Scheduled Tasks,
    Startup entries, and universal Windows tweaks against `catalog/` and `examples/`,
    hard-blocks protected OS/hardware/antivirus/controller entries, walks the user 1-by-1
    with plain-English impact notes, creates an automatic timestamped backup, and applies
    only what the user explicitly confirmed.
.PARAMETER DryRun
    Preview everything and walk through selections without modifying the PC.
.PARAMETER Tier
    Filter items shown: 'All' (Safe + Optional), 'Safe', or 'Optional'.
.PARAMETER SkipTweaks
    Skip universal Windows privacy/gaming/power tweaks from `catalog/tweaks.json`.
.PARAMETER IncludeUnknown
    Also surface uncataloged non-system Store apps and Startup entries so any OEM/PC brand
    can be cleaned organically even before it has a dedicated catalog file.
.PARAMETER NonInteractive
    Print the detected items table and exit (read-only).
.PARAMETER ProfilePath
    Optional path to a plain-text `debloat.txt` profile to pre-filter items.
.PARAMETER ApplyProfile
    Non-interactively back up and apply all items listed in -ProfilePath (ideal for AI agents
    applying a user-approved plan or re-running a saved profile). Still enforces protected.json
    guardrails and creates a full backup; combine with -DryRun to preview without changes.
.PARAMETER CreateRestorePoint
    Attempt to create a native Windows System Restore Point (when running as Admin) in addition
    to CleanYourPC's JSON backup snapshot before applying changes.
.PARAMETER HelpGuide
    Display the offline Beginner's Guide & Plain-English Glossary and exit (changes nothing).
.PARAMETER ExportProfile
    Optional output path to save selected items as a clean, sanitized `debloat.txt`.
.PARAMETER LogFile
    Optional path to write a sanitized session log (default: `logs\cleanyourpc-YYYYMMDD-HHmmss.log`
    on apply runs; pass explicitly to also capture a log during `-DryRun` or `-NonInteractive`).
#>
param(
    [switch]$DryRun,
    [ValidateSet('All', 'Safe', 'Optional')]
    [string]$Tier = 'All',
    [switch]$SkipTweaks,
    [switch]$IncludeUnknown,
    [switch]$NonInteractive,
    [string]$ProfilePath,
    [switch]$ApplyProfile,
    [switch]$CreateRestorePoint,
    [switch]$HelpGuide,
    [string]$ExportProfile,
    [string]$LogFile
)

$VersionFile        = Join-Path (Split-Path -Parent $PSScriptRoot) 'VERSION'
$CleanYourPCVersion = if (Test-Path $VersionFile) { (Get-Content $VersionFile -Raw).Trim() } else { '0.5.1' }

function Resolve-WritableDir {
    param([string]$PreferredPath, [string]$FallbackLeaf)
    try {
        New-Item -ItemType Directory -Path $PreferredPath -Force -ErrorAction Stop | Out-Null
        $probe = Join-Path $PreferredPath (".write-test-{0}" -f $PID)
        [System.IO.File]::WriteAllText($probe, '')
        Remove-Item -LiteralPath $probe -Force -ErrorAction SilentlyContinue
        return $PreferredPath
    } catch {
        $fallback = Join-Path (Join-Path $env:LOCALAPPDATA 'CleanYourPC') $FallbackLeaf
        New-Item -ItemType Directory -Path $fallback -Force -ErrorAction SilentlyContinue | Out-Null
        Write-Host ("  [INFO] Folder '{0}' is read-only; using '{1}' instead." -f $PreferredPath, $fallback) -ForegroundColor DarkGray
        return $fallback
    }
}

function Get-UniquePath {
    param([string]$BasePath, [string]$Extension = '')
    $candidate = "$BasePath$Extension"
    $n = 2
    while (Test-Path $candidate) {
        $candidate = "${BasePath}-${n}${Extension}"
        $n++
    }
    return $candidate
}

function Write-SessionLog {
    param([string]$Message)
    if (-not $script:ActiveLogFile) { return }
    $safe = $Message
    if ($env:USERPROFILE)  { $safe = $safe.Replace($env:USERPROFILE, '<USERPROFILE>') }
    if ($env:USERNAME)     { $safe = $safe -ireplace [regex]::Escape($env:USERNAME), '<USER>' }
    if ($env:COMPUTERNAME) { $safe = $safe -ireplace [regex]::Escape($env:COMPUTERNAME), '<PC>' }
    $line = "[{0}] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $safe
    Add-Content -Path $script:ActiveLogFile -Value $line -Encoding utf8 -ErrorAction SilentlyContinue
}

$script:ActiveLogFile = $null
if ($LogFile) {
    $logParent = Split-Path -Parent $LogFile
    if ($logParent) { New-Item -ItemType Directory -Path $logParent -Force | Out-Null }
    $script:ActiveLogFile = $LogFile
}

if ($ApplyProfile -and -not $ProfilePath) {
    Write-Error "-ApplyProfile requires -ProfilePath <path/to/plan.txt>. CleanYourPC refuses blind non-interactive runs."
    exit 2
}

$ErrorActionPreference = 'Continue'
$RepoRoot    = Split-Path -Parent $PSScriptRoot
$CatalogDir  = Join-Path $RepoRoot 'catalog'
$ExamplesDir = Join-Path $RepoRoot 'examples'

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator
)

# ------------------------------------------------------------------------------
# Helpers: Load protected guardrails, catalog, tweaks, and examples consensus
# ------------------------------------------------------------------------------
function Load-ProtectedRules {
    $path = Join-Path $CatalogDir 'protected.json'
    if (-not (Test-Path $path)) {
        throw "Missing safety guardrail file: $path. Refusing to continue."
    }
    $data = Get-Content $path -Raw -Encoding UTF8 | ConvertFrom-Json
    return @($data.rules)
}

function Test-IsProtected {
    param([string]$Type, [string]$TargetName, [array]$ProtectedRules)
    foreach ($r in $ProtectedRules) {
        if ($r.type -eq $Type -and ($TargetName -like $r.pattern)) {
            return $r.reason
        }
    }
    return $null
}

function Load-CatalogItems {
    $items = @()
    $files = Get-ChildItem -Path $CatalogDir -Filter '*.json' -Recurse |
        Where-Object { $_.Name -notin @('protected.json', 'tweaks.json') }
    foreach ($f in $files) {
        $doc = Get-Content $f.FullName -Raw -Encoding UTF8 | ConvertFrom-Json
        foreach ($it in $doc.items) { $items += $it }
    }
    return $items
}

function Load-TweaksCatalog {
    $path = Join-Path $CatalogDir 'tweaks.json'
    if (-not (Test-Path $path)) { return @() }
    $doc = Get-Content $path -Raw -Encoding UTF8 | ConvertFrom-Json
    return @($doc.tweaks)
}

function Load-ExamplesConsensus {
    $stats = @{}
    $totalProfiles = 0
    if (-not (Test-Path $ExamplesDir)) {
        return @{ Stats = $stats; Total = 0 }
    }
    $listFiles = Get-ChildItem -Path $ExamplesDir -Filter 'debloat*.txt' -Recurse -ErrorAction SilentlyContinue |
        Where-Object { $_.Directory.Name -ne '_template' }
    foreach ($lf in $listFiles) {
        $totalProfiles++
        $seenInFile = @{}
        foreach ($rawLine in (Get-Content $lf.FullName -Encoding UTF8)) {
            $line = $rawLine.Trim()
            if ([string]::IsNullOrWhiteSpace($line)) { continue }

            $isCommented = $false
            if ($line.StartsWith('#')) {
                $isCommented = $true
                $line = $line.Substring(1).Trim()
            }

            if ($line -match '^(appx|service|task|startup|tweak):([^\s#]+)(?:\s*#\s*(.*))?$') {
                $key = ($matches[1].ToLower() + ':' + $matches[2].ToLower())
                $note = if ($matches[3]) { $matches[3].Trim() } else { '' }
                if ($seenInFile.ContainsKey($key)) { continue }
                $seenInFile[$key] = $true

                if (-not $stats.ContainsKey($key)) {
                    $stats[$key] = @{ Disabled = 0; Kept = 0; Note = $note }
                }
                if ($isCommented) { $stats[$key].Kept++ } else { $stats[$key].Disabled++ }
                if (-not $stats[$key].Note -and $note) { $stats[$key].Note = $note }
            }
        }
    }
    return @{ Stats = $stats; Total = $totalProfiles }
}

function Get-ConsensusSummary {
    param([string]$Type, [string]$TargetName, [hashtable]$Consensus)
    if ($Consensus.Total -eq 0) { return "Offline catalog rule" }
    $exactKey = ($Type.ToLower() + ':' + $TargetName.ToLower())
    if ($Consensus.Stats.ContainsKey($exactKey)) {
        $e = $Consensus.Stats[$exactKey]
        return ("Disabled on {0}, Kept on {1} (of {2} tested PCs)" -f $e.Disabled, $e.Kept, $Consensus.Total)
    }
    foreach ($k in $Consensus.Stats.Keys) {
        if ($k.StartsWith($Type.ToLower() + ':')) {
            $pat = $k.Substring($Type.Length + 1)
            if ($TargetName.ToLower() -like $pat) {
                $e = $Consensus.Stats[$k]
                return ("Disabled on {0}, Kept on {1} (of {2} tested PCs)" -f $e.Disabled, $e.Kept, $Consensus.Total)
            }
        }
    }
    return "Catalog rule (no tested profile match yet)"
}

function Get-RegValueState {
    param([string]$Path, [string]$Name)
    if (Test-Path $Path) {
        try {
            $item = Get-Item -Path $Path -ErrorAction Stop
            if ($item.GetValueNames() -contains $Name) {
                return [PSCustomObject]@{
                    HasValue = $true
                    Value    = $item.GetValue($Name)
                    Type     = $item.GetValueKind($Name).ToString()
                }
            }
        } catch {}
    }
    return [PSCustomObject]@{ HasValue = $false; Value = $null; Type = $null }
}

function Get-PowerAcIndex {
    param([string]$SchemeGuid, [string]$Subgroup, [string]$Setting)
    $out = (powercfg /query $SchemeGuid $Subgroup $Setting 2>$null) -join "`n"
    if ($out -match 'Current AC Power Setting Index:\s*0x([0-9a-fA-F]+)') {
        return [Convert]::ToInt32($matches[1], 16)
    }
    return $null
}

function Show-BeginnersGuide {
    Write-Host ""
    Write-Host "========================================================================" -ForegroundColor Cyan
    Write-Host ("  CleanYourPC v{0} — Offline Beginner's Guide & Plain-English Glossary" -f $CleanYourPCVersion) -ForegroundColor Cyan
    Write-Host "========================================================================" -ForegroundColor Cyan
    Write-Host ""
    Write-Host "WHAT ARE THESE ITEM TYPES?" -ForegroundColor Yellow
    Write-Host "  APPX (Store App)  : Preinstalled Windows Store apps (like Bing News or Solitaire)."
    Write-Host "                      Removing one frees clutter; you can reinstall from Microsoft Store."
    Write-Host "  SERVICE           : A background program that runs silently with Windows."
    Write-Host "                      - 'Disable' turns it off completely (fully reversible)."
    Write-Host "                      - 'Set to Manual' stops it wasting RAM at startup, while still"
    Write-Host "                        allowing Windows to start it on demand if an app ever needs it."
    Write-Host "  TASK              : A scheduled timer job (like background telemetry scans)."
    Write-Host "                      Disabling stops it running automatically; never deletes files."
    Write-Host "  STARTUP           : An entry that auto-launches a program when you sign in."
    Write-Host "                      Removing it only stops auto-start; the program stays installed."
    Write-Host "  TWEAK             : An official Windows setting (like turning off Start Menu Bing ads"
    Write-Host "                      or fixing an OEM power plan). Exact previous values are saved."
    Write-Host ""
    Write-Host "WHAT DO THE SAFETY TIERS MEAN?" -ForegroundColor Yellow
    Write-Host "  [SAFE]            : Recommended for almost everyone (telemetry, ads, promo clutter)."
    Write-Host "  [OPTIONAL]        : Personal preference — keep it if you use that feature."
    Write-Host "                      Tip: Pressing Enter ALWAYS chooses [K]eep (the safest default)."
    Write-Host "  [PROTECTED]       : Hidden & hard-blocked automatically (Windows core, Store, codecs,"
    Write-Host "                      antivirus, game controllers, laptop fan/Fn/audio drivers)."
    Write-Host ""
    Write-Host "HOW DO BACKUPS & UNDO WORK?" -ForegroundColor Yellow
    Write-Host "  - Nothing changes until you finish reviewing and type YES."
    Write-Host "  - Before changing anything, CleanYourPC saves a timestamped backup under backups\."
    Write-Host "  - To undo everything anytime: run CleanYourPC.bat -> [5] Restore From Backup"
    Write-Host "    (or run .\tools\restore.ps1 in PowerShell)."
    Write-Host "  - Tip: Press [I] (or ?) on ANY item during review for an offline Info Card!"
    Write-Host "========================================================================" -ForegroundColor Cyan
}

function Show-ItemInfoCard {
    param([PSCustomObject]$Item)

    $svcAct = if ($Item.PSObject.Properties['ServiceAction'] -and $Item.ServiceAction) { $Item.ServiceAction } else { 'disable' }
    $typeExplain = switch ($Item.Type) {
        'appx'    { "Store App (Appx): An installed Windows Store app. Removing it frees Start Menu clutter and background refresh overhead without touching your personal files." }
        'service' {
            if ($svcAct -eq 'manual') {
                "Windows Service (Set to Manual): A background Windows component. Switching it from Automatic to Manual stops it wasting RAM at boot, while still letting Windows start it on demand if an app ever asks for it."
            } else {
                "Windows Service (Disable): A background Windows component. Disabling stops it from running; the service stays installed and can be re-enabled in 1 click via Restore."
            }
        }
        'task'    { "Scheduled Task: A background timer job in Windows Task Scheduler. Disabling stops it from waking up on its own; nothing is deleted." }
        'startup' { "Startup Entry: Automatically launches a program at Windows sign-in. Removing it ONLY stops auto-start — the program itself stays installed." }
        'tweak'   {
            if ($Item.Detail -eq 'power_ac') {
                "AC Power Plan Setting: Adjusts plugged-in wall-power behavior only (battery/DC settings are left untouched)."
            } else {
                "Windows Registry Setting: Changes an official Windows setting or policy. CleanYourPC saves your exact previous value so Restore can revert it cleanly."
            }
        }
        default   { "Windows configuration item." }
    }

    $recommendation = if ($Item.Category -like 'Uncataloged*') {
        "Uncataloged item — ONLY disable if you recognize this program and know you do not use it. When unsure, press Enter to Keep."
    } elseif ($Item.Tier -eq 'safe') {
        "SAFE (Recommended for most PCs) — low risk, no impact on core Windows, Wi-Fi, antivirus, or hardware."
    } else {
        "OPTIONAL (Personal preference) — keep if you use this app or feature; press Enter to safely Keep."
    }

    $undoInfo = switch ($Item.Type) {
        'appx'    { "Run Restore From Backup (attempts offline re-register), or reinstall anytime from Microsoft Store when online." }
        'service' { "Run Restore From Backup (as Admin) — automatically restores exact original startup mode ($($Item.Extra.StartMode))." }
        'task'    { "Run Restore From Backup — automatically re-enables the scheduled task." }
        'startup' { "Run Restore From Backup — restores the exact Registry Run entry." }
        'tweak'   { "Run Restore From Backup — restores your exact previous registry/power values automatically." }
        default   { "Run Restore From Backup." }
    }

    Write-Host ""
    Write-Host "  +--- OFFLINE INFO CARD ----------------------------------------------+" -ForegroundColor Magenta
    Write-Host ("  | Item        : {0}" -f $Item.Name) -ForegroundColor White
    Write-Host ("  | What type?  : {0}" -f $typeExplain) -ForegroundColor Gray
    Write-Host ("  | Guidance    : {0}" -f $recommendation) -ForegroundColor Cyan
    if ($Item.PSObject.Properties['LearnMore'] -and $Item.LearnMore) {
        Write-Host ("  | Good to know: {0}" -f $Item.LearnMore) -ForegroundColor Green
    }
    Write-Host ("  | How to undo : {0}" -f $undoInfo) -ForegroundColor Yellow

    # Exact technical detail line (helpful for power users & transparency)
    if ($Item.Type -eq 'tweak' -and $Item.Extra.Kind -eq 'registry') {
        Write-Host "  | Technical   : Registry changes:" -ForegroundColor DarkGray
        foreach ($act in $Item.Extra.Actions) {
            $prevText = if ($act.Previous.HasValue) { "$($act.Previous.Value)" } else { "<not set>" }
            Write-Host ("  |   {0}\{1} : {2} -> {3}" -f $act.Path, $act.Name, $prevText, $act.NewValue) -ForegroundColor DarkGray
        }
    } elseif ($Item.Type -eq 'tweak' -and $Item.Extra.Kind -eq 'power_ac') {
        Write-Host ("  | Technical   : powercfg AC {0}/{1} : {2} -> {3}" -f $Item.Extra.Subgroup, $Item.Extra.Setting, $Item.Extra.PreviousACValue, $Item.Extra.NewACValue) -ForegroundColor DarkGray
    } elseif ($Item.Detail) {
        Write-Host ("  | Technical   : {0}" -f $Item.Detail) -ForegroundColor DarkGray
    }
    Write-Host "  +--------------------------------------------------------------------+" -ForegroundColor Magenta
    Write-Host ""
}

if ($HelpGuide) {
    Show-BeginnersGuide
    exit 0
}

# ------------------------------------------------------------------------------
# Banner & Live Offline Scan
# ------------------------------------------------------------------------------
$modeLabel = if ($NonInteractive) { 'PREVIEW (Non-Interactive Read-Only)' } elseif ($ApplyProfile -and $DryRun) { 'PROFILE DRY-RUN (Preview Only)' } elseif ($ApplyProfile) { 'PROFILE APPLY (Auto-Backup)' } elseif ($DryRun) { 'DRY-RUN (Preview Only)' } else { 'APPLY (With Auto-Backup)' }
Write-Host "========================================================================" -ForegroundColor Cyan
Write-Host ("  CleanYourPC v{0}  |  100% Offline  |  Win 10 & 11  |  Any PC Brand" -f $CleanYourPCVersion) -ForegroundColor Cyan
Write-Host "========================================================================" -ForegroundColor Cyan
Write-Host ("  Mode  : {0} | Admin: {1} | Tier: {2}" -f $modeLabel, $isAdmin, $Tier) -ForegroundColor DarkGray
Write-SessionLog ("=== CleanYourPC v{0} | Mode={1} | Admin={2} | Tier={3} ===" -f $CleanYourPCVersion, $modeLabel, $isAdmin, $Tier)
Write-Host ""
Write-Host "Scanning this PC offline..." -ForegroundColor Yellow

$protectedRules = Load-ProtectedRules
$catalogItems   = Load-CatalogItems
$tweaksCatalog  = Load-TweaksCatalog
$consensus      = Load-ExamplesConsensus

$osObj   = Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue
$osBuild = if ($osObj) { [int]$osObj.BuildNumber } else { 22000 }
$osTag   = if ($osBuild -ge 22000) { 'win11' } else { 'win10' }

$activeLine = powercfg /getactivescheme 2>$null
$activeGuid = if ($activeLine -match '([0-9a-fA-F-]{36})') { $matches[1] } else { $null }

# Collect live machine inventory
$installedAppx = @(Get-AppxPackage -ErrorAction SilentlyContinue | Where-Object { -not $_.IsFramework })
$installedSvcs = @(Get-CimInstance Win32_Service -ErrorAction SilentlyContinue | Where-Object { $_.StartMode -ne 'Disabled' })
if ($installedSvcs.Count -eq 0) {
    $installedSvcs = @(Get-Service -ErrorAction SilentlyContinue | Where-Object { $_.StartType -ne 'Disabled' } | ForEach-Object {
        [PSCustomObject]@{
            Name        = $_.Name
            DisplayName = $_.DisplayName
            StartMode   = $_.StartType.ToString()
            State       = $_.Status.ToString()
        }
    })
}
$installedTasks = @(Get-ScheduledTask -ErrorAction SilentlyContinue | Where-Object { $_.State -ne 'Disabled' })

$installedStartup = @()
$runPaths = @(
    @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'; NeedsAdmin = $false },
    @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run'; NeedsAdmin = $true },
    @{ Path = 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'; NeedsAdmin = $true }
)
foreach ($rp in $runPaths) {
    if (Test-Path $rp.Path) {
        $regItem = Get-Item $rp.Path -ErrorAction SilentlyContinue
        if ($regItem) {
            foreach ($vn in $regItem.GetValueNames()) {
                if ([string]::IsNullOrWhiteSpace($vn)) { continue }
                $installedStartup += [PSCustomObject]@{
                    Name       = $vn
                    Path       = $rp.Path
                    Value      = $regItem.GetValue($vn)
                    ValueKind  = $regItem.GetValueKind($vn).ToString()
                    NeedsAdmin = $rp.NeedsAdmin
                }
            }
        }
    }
}

# Optional profile filter (with up-front protected.json safety screening)
$profileTargets = $null
$profileBlockedCount = 0
if ($ProfilePath) {
    if (-not (Test-Path $ProfilePath)) {
        Write-Error "Profile file not found: $ProfilePath"
        exit 1
    }
    $profileTargets = @()
    foreach ($rawLine in (Get-Content $ProfilePath -Encoding UTF8)) {
        $l = $rawLine.Trim()
        if ($l -and -not $l.StartsWith('#') -and $l -match '^(appx|service|task|startup|tweak):([^\s#]+)') {
            $pType = $matches[1].ToLower()
            $pTarget = $matches[2]
            if ($pType -ne 'tweak') {
                $protReason = Test-IsProtected -Type $pType -TargetName $pTarget -ProtectedRules $protectedRules
                if ($protReason) {
                    Write-Host ("  [BLOCKED] Profile requested protected target {0}:{1} ({2})" -f $pType, $pTarget, $protReason) -ForegroundColor Red
                    $profileBlockedCount++
                    continue
                }
            }
            $profileTargets += ($pType + ':' + $pTarget.ToLower())
        }
    }
}

$detected = @()
$seenTargetKeys = @{}
$catalogMatchedAppx = @{}
$catalogMatchedStartup = @{}

# --- 1. Match Catalog Bloat Items (Appx, Services, Tasks, Startup) ---
foreach ($cat in $catalogItems) {
    if ($Tier -eq 'Safe' -and $cat.tier -ne 'safe') { continue }
    if ($Tier -eq 'Optional' -and $cat.tier -ne 'optional') { continue }
    if ($cat.os -and ($cat.os -notcontains $osTag)) { continue }

    $matchesFound = @()
    switch ($cat.type) {
        'appx' {
            $matchesFound = @($installedAppx | Where-Object { $_.Name -like $cat.pattern } | ForEach-Object {
                [PSCustomObject]@{ Target = $_.Name; Detail = $_.PackageFullName; Extra = $_ }
            })
        }
        'service' {
            $svcAction = if ($cat.PSObject.Properties['service_action'] -and $cat.service_action) { $cat.service_action.ToLower() } else { 'disable' }
            $matchesFound = @($installedSvcs | Where-Object {
                ($_.Name -like $cat.pattern) -and
                ($svcAction -ne 'manual' -or $_.StartMode -in @('Auto', 'Automatic'))
            } | ForEach-Object {
                [PSCustomObject]@{ Target = $_.Name; Detail = ("{0} [{1}/{2}]" -f $_.DisplayName, $_.StartMode, $_.State); Extra = $_; ServiceAction = $svcAction }
            })
        }
        'task' {
            $matchesFound = @($installedTasks | Where-Object { $_.TaskName -like $cat.pattern } | ForEach-Object {
                [PSCustomObject]@{ Target = $_.TaskName; Detail = ("{0}{1} [{2}]" -f $_.TaskPath, $_.TaskName, $_.State); Extra = $_ }
            })
        }
        'startup' {
            $matchesFound = @($installedStartup | Where-Object { $_.Name -like $cat.pattern } | ForEach-Object {
                [PSCustomObject]@{ Target = $_.Name; Detail = ("{0}\{1}" -f $_.Path, $_.Name); Extra = $_ }
            })
        }
    }

    foreach ($m in $matchesFound) {
        $dedupKey = ($cat.type + ':' + $m.Target + ':' + $m.Detail).ToLower()
        if ($seenTargetKeys.ContainsKey($dedupKey)) { continue }
        $seenTargetKeys[$dedupKey] = $true

        if ($cat.type -eq 'appx') { $catalogMatchedAppx[$m.Target.ToLower()] = $true }
        if ($cat.type -eq 'startup') { $catalogMatchedStartup[$m.Target.ToLower()] = $true }

        $protReason = Test-IsProtected -Type $cat.type -TargetName $m.Target -ProtectedRules $protectedRules
        if ($protReason) { continue }

        if ($null -ne $profileTargets) {
            $inProfile = $false
            foreach ($pt in $profileTargets) {
                $parts = $pt.Split(':', 2)
                if ($parts[0] -eq $cat.type -and ($m.Target.ToLower() -like $parts[1])) {
                    $inProfile = $true; break
                }
            }
            if (-not $inProfile) { continue }
        }

        $needsAdminItem = [bool]$cat.needs_admin
        if ($cat.type -eq 'startup' -and $m.Extra.NeedsAdmin) { $needsAdminItem = $true }

        $svcActVal = if ($m.PSObject.Properties['ServiceAction'] -and $m.ServiceAction) { $m.ServiceAction } else { 'disable' }
        $learnMoreVal = if ($cat.PSObject.Properties['learn_more']) { $cat.learn_more } else { $null }

        $detected += [PSCustomObject]@{
            Type          = $cat.type
            Target        = $m.Target
            Detail        = $m.Detail
            Extra         = $m.Extra
            ServiceAction = $svcActVal
            Name          = $cat.name
            Category      = $cat.category
            Tier          = $cat.tier
            Description   = $cat.description
            Impact        = $cat.impact
            LearnMore     = $learnMoreVal
            NeedsAdmin    = $needsAdminItem
            Consensus     = (Get-ConsensusSummary -Type $cat.type -TargetName $m.Target -Consensus $consensus)
        }
    }
}

# --- 2. Match Universal Windows Tweaks (only if NOT already applied!) ---
if (-not $SkipTweaks) {
    foreach ($tw in $tweaksCatalog) {
        if ($Tier -eq 'Safe' -and $tw.tier -ne 'safe') { continue }
        if ($Tier -eq 'Optional' -and $tw.tier -ne 'optional') { continue }
        if ($tw.os -and ($tw.os -notcontains $osTag)) { continue }
        if ($tw.PSObject.Properties['min_build'] -and $osBuild -gt 0 -and $osBuild -lt [int]$tw.min_build) { continue }
        if ($tw.PSObject.Properties['max_build'] -and $osBuild -gt 0 -and $osBuild -gt [int]$tw.max_build) { continue }

        $twTarget = $tw.id -replace '^tweak:', ''
        if ($null -ne $profileTargets) {
            if ($profileTargets -notcontains ("tweak:" + $twTarget.ToLower())) { continue }
        }

        $needsChange = $false
        $tweakExtra = $null

        if ($tw.kind -eq 'registry') {
            $pendingActions = @()
            foreach ($act in $tw.actions) {
                $cur = Get-RegValueState -Path $act.path -Name $act.name
                $alreadyMatches = ($cur.HasValue -and ("$($cur.Value)" -eq "$($act.value)"))
                if (-not $alreadyMatches) {
                    $needsChange = $true
                }
                $pendingActions += [PSCustomObject]@{
                    Path     = $act.path
                    Name     = $act.name
                    Type     = $act.type
                    NewValue = $act.value
                    Previous = $cur
                }
            }
            $tweakExtra = [PSCustomObject]@{ Kind = 'registry'; Actions = $pendingActions }
        } elseif ($tw.kind -eq 'power_ac' -and $activeGuid) {
            $curVal = Get-PowerAcIndex -SchemeGuid $activeGuid -Subgroup $tw.subgroup -Setting $tw.setting
            if ($null -ne $curVal -and $curVal -gt [int]$tw.trigger_gt) {
                $needsChange = $true
                $tweakExtra = [PSCustomObject]@{
                    Kind            = 'power_ac'
                    SchemeGuid      = $activeGuid
                    Subgroup        = $tw.subgroup
                    Setting         = $tw.setting
                    PreviousACValue = $curVal
                    NewACValue      = [int]$tw.value
                }
            }
        }

        if ($needsChange) {
            $twLearnMore = if ($tw.PSObject.Properties['learn_more']) { $tw.learn_more } else { $null }
            $detected += [PSCustomObject]@{
                Type        = 'tweak'
                Target      = $twTarget
                Detail      = $tw.kind
                Extra       = $tweakExtra
                Name        = $tw.name
                Category    = $tw.category
                Tier        = $tw.tier
                Description = $tw.description
                Impact      = $tw.impact
                LearnMore   = $twLearnMore
                NeedsAdmin  = [bool]$tw.needs_admin
                Consensus   = "Universal Windows tweak (auto-detected as not yet applied)"
            }
        }
    }
}

# --- 3. Optional Deep Discovery: Uncataloged Store Apps & Startup Entries ---
if ($IncludeUnknown -and $Tier -ne 'Safe' -and $null -eq $profileTargets) {
    foreach ($pkg in $installedAppx) {
        if ($pkg.SignatureKind -eq 'System') { continue }
        if ($catalogMatchedAppx.ContainsKey($pkg.Name.ToLower())) { continue }
        if (Test-IsProtected -Type 'appx' -TargetName $pkg.Name -ProtectedRules $protectedRules) { continue }
        # Skip core MicrosoftWindows.* shell components during organic discovery
        if ($pkg.Name -like 'MicrosoftWindows.*' -or $pkg.Name -like 'Windows.*') { continue }

        $detected += [PSCustomObject]@{
            Type        = 'appx'
            Target      = $pkg.Name
            Detail      = $pkg.PackageFullName
            Extra       = $pkg
            Name        = ("Uncataloged App: {0}" -f $pkg.Name)
            Category    = 'Uncataloged Installed Apps (Review Carefully)'
            Tier        = 'optional'
            Description = ("Installed Store app (Publisher: {0}). Not yet in CleanYourPC catalog." -f $pkg.Publisher)
            Impact      = "Only remove if you recognize this app and do not use it."
            NeedsAdmin  = $false
            Consensus   = "Discovered locally (not yet in catalog)"
        }
    }

    foreach ($st in $installedStartup) {
        if ($catalogMatchedStartup.ContainsKey($st.Name.ToLower())) { continue }
        if (Test-IsProtected -Type 'startup' -TargetName $st.Name -ProtectedRules $protectedRules) { continue }
        # Never surface SecurityHealth / Realtek / Antivirus startup entries
        if ($st.Name -match 'SecurityHealth|RtkAud|Norton|Bitdefender|Kaspersky|Defender|ESET|Malwarebytes') { continue }

        $detected += [PSCustomObject]@{
            Type        = 'startup'
            Target      = $st.Name
            Detail      = ("{0}\{1}" -f $st.Path, $st.Name)
            Extra       = $st
            Name        = ("Uncataloged Startup: {0}" -f $st.Name)
            Category    = 'Uncataloged Startup Entries (Review Carefully)'
            Tier        = 'optional'
            Description = ("Auto-starts at sign-in from {0}." -f $st.Path)
            Impact      = "Disables auto-start only; does not uninstall the program."
            NeedsAdmin  = $st.NeedsAdmin
            Consensus   = "Discovered locally (not yet in catalog)"
        }
    }
}

# --- 3b. Uncataloged Targets Explicitly Named in -ProfilePath (still shielded by protected.json) ---
if ($null -ne $profileTargets) {
    foreach ($pt in $profileTargets) {
        $parts = $pt.Split(':', 2)
        $pType = $parts[0]
        $pPat  = $parts[1]
        if ($pType -eq 'tweak') { continue }

        $extraMatches = @()
        switch ($pType) {
            'appx' {
                $extraMatches = @($installedAppx | Where-Object { $_.Name.ToLower() -like $pPat } | ForEach-Object {
                    [PSCustomObject]@{ Target = $_.Name; Detail = $_.PackageFullName; Extra = $_; NeedsAdmin = $false }
                })
            }
            'service' {
                $extraMatches = @($installedSvcs | Where-Object { $_.Name.ToLower() -like $pPat } | ForEach-Object {
                    [PSCustomObject]@{ Target = $_.Name; Detail = ("{0} [{1}/{2}]" -f $_.DisplayName, $_.StartMode, $_.State); Extra = $_; NeedsAdmin = $true }
                })
            }
            'task' {
                $extraMatches = @($installedTasks | Where-Object { $_.TaskName.ToLower() -like $pPat } | ForEach-Object {
                    [PSCustomObject]@{ Target = $_.TaskName; Detail = ("{0}{1} [{2}]" -f $_.TaskPath, $_.TaskName, $_.State); Extra = $_; NeedsAdmin = $true }
                })
            }
            'startup' {
                $extraMatches = @($installedStartup | Where-Object { $_.Name.ToLower() -like $pPat } | ForEach-Object {
                    [PSCustomObject]@{ Target = $_.Name; Detail = ("{0}\{1}" -f $_.Path, $_.Name); Extra = $_; NeedsAdmin = $_.NeedsAdmin }
                })
            }
        }

        foreach ($em in $extraMatches) {
            $dedupKey = ($pType + ':' + $em.Target + ':' + $em.Detail).ToLower()
            if ($seenTargetKeys.ContainsKey($dedupKey)) { continue }
            $seenTargetKeys[$dedupKey] = $true

            $protReason = Test-IsProtected -Type $pType -TargetName $em.Target -ProtectedRules $protectedRules
            if ($protReason) {
                Write-Host ("  [BLOCKED] Refused protected target {0}:{1} ({2})" -f $pType, $em.Target, $protReason) -ForegroundColor Red
                continue
            }

            $detected += [PSCustomObject]@{
                Type        = $pType
                Target      = $em.Target
                Detail      = $em.Detail
                Extra       = $em.Extra
                Name        = ("Profile Target: {0}" -f $em.Target)
                Category    = 'Explicit Profile Targets'
                Tier        = 'optional'
                Description = "Explicitly listed in $ProfilePath (not in default catalog)."
                Impact      = "Specified by user-approved profile."
                NeedsAdmin  = [bool]$em.NeedsAdmin
                Consensus   = "Explicitly requested in profile"
            }
        }
    }
}

# Sort: Safe first, then Optional, with Uncataloged at the end
$detected = @($detected | Sort-Object `
    @{ Expression = { if ($_.Category -like 'Uncataloged*') { 2 } elseif ($_.Tier -eq 'safe') { 0 } else { 1 } } }, `
    Category, Name, Target)

$safeCount = @($detected | Where-Object { $_.Tier -eq 'safe' }).Count
$optCount  = @($detected | Where-Object { $_.Tier -eq 'optional' }).Count
Write-Host ("  Found {0} actionable item(s) on this PC ({1} Safe, {2} Optional)." -f $detected.Count, $safeCount, $optCount) -ForegroundColor Green
Write-Host ("  Safety guardrails active: {0} hard-protected OS/AV/hardware/controller rules loaded." -f $protectedRules.Count) -ForegroundColor DarkGray

if ($detected.Count -eq 0) {
    Write-Host ""
    Write-Host "Your PC looks clean and tuned! No pending items found for tier '$Tier'." -ForegroundColor Green
    exit 0
}

# Non-interactive preview mode
if ($NonInteractive) {
    Write-Host ""
    Write-Host "--- Detected Items (Non-Interactive Preview) ---" -ForegroundColor Cyan
    $idx = 1
    foreach ($item in $detected) {
        $badge = if ($item.Tier -eq 'safe') { '[SAFE]    ' } else { '[OPTIONAL]' }
        $adm   = if ($item.NeedsAdmin) { ' (Admin)' } else { '' }
        Write-Host ("  {0,2}. {1} [{2,-7}] {3} -> {4}{5}" -f $idx, $badge, $item.Type.ToUpper(), $item.Name, $item.Target, $adm)
        $idx++
    }
    exit 0
}

# ------------------------------------------------------------------------------
# Selection: Interactive 1-by-1 Review OR Non-Interactive -ApplyProfile
# ------------------------------------------------------------------------------
$selected = @()

if ($ApplyProfile) {
    foreach ($item in $detected) {
        if ($item.NeedsAdmin -and -not $isAdmin -and -not $DryRun) {
            Write-Host ("  [SKIP-ADMIN] {0}:{1} requires Administrator privileges." -f $item.Type, $item.Target) -ForegroundColor Yellow
            continue
        }
        $selected += $item
    }
} else {
    Write-Host ""
    Write-Host "Review each item 1-by-1. Nothing changes until final confirmation." -ForegroundColor Cyan
    Write-Host "Controls: [D]isable/Apply  [K]eep (Enter)  [I]nfo  [A]ll Safe  [S]kip cat  [H]elp  [Q]uit" -ForegroundColor DarkGray

    $autoSelectSafe = $false
    $skippedCategories = @{}

    for ($i = 0; $i -lt $detected.Count; $i++) {
        $item = $detected[$i]
        if ($skippedCategories.ContainsKey($item.Category)) { continue }

        if ($autoSelectSafe -and $item.Tier -eq 'safe') {
            if (-not $item.NeedsAdmin -or $isAdmin -or $DryRun) { $selected += $item }
            continue
        }

        Write-Host ""
        Write-Host "------------------------------------------------------------------------" -ForegroundColor DarkGray
        $tierColor = if ($item.Tier -eq 'safe') { 'Green' } else { 'Yellow' }
        Write-Host ("[{0}/{1}] {2}" -f ($i + 1), $detected.Count, $item.Name) -ForegroundColor White
        Write-Host ("  Type     : {0}  |  Target: {1}" -f $item.Type.ToUpper(), $item.Target) -ForegroundColor DarkGray
        Write-Host ("  Category : {0}  |  Tier: {1}" -f $item.Category, $item.Tier.ToUpper()) -ForegroundColor $tierColor
        Write-Host ("  Source   : {0}" -f $item.Consensus) -ForegroundColor Cyan
        Write-Host ("  What     : {0}" -f $item.Description)
        Write-Host ("  Impact   : {0}" -f $item.Impact)
        if ($item.NeedsAdmin -and -not $isAdmin) {
            Write-Host "  Note     : Requires Administrator privileges (re-run as Admin to apply)." -ForegroundColor Yellow
        }

        $verb = if ($item.Type -eq 'tweak') { '[D]o/Apply' } elseif ($item.PSObject.Properties['ServiceAction'] -and $item.ServiceAction -eq 'manual') { '[D]o (Set Manual)' } else { '[D]isable' }
        $decided = $false
        while (-not $decided) {
            $ans = (Read-Host "  Action? $verb / [K]eep (Enter) / [I]nfo / [A]ll Safe / [S]kip cat / [H]elp / [Q]uit").Trim().ToLower()
            switch ($ans) {
                ''  { $decided = $true }
                'k' { $decided = $true }
                'i' { Show-ItemInfoCard -Item $item }
                '?' { Show-ItemInfoCard -Item $item }
                'h' { Show-BeginnersGuide }
                'd' {
                    if ($item.NeedsAdmin -and -not $isAdmin -and -not $DryRun) {
                        Write-Host "  [WARN] Skipped: requires Administrator privileges." -ForegroundColor Yellow
                    } else {
                        $selected += $item
                        Write-Host "  -> Queued." -ForegroundColor Green
                    }
                    $decided = $true
                }
                'a' {
                    if ($item.Tier -eq 'safe') {
                        $autoSelectSafe = $true
                        if (-not $item.NeedsAdmin -or $isAdmin -or $DryRun) { $selected += $item }
                        Write-Host "  -> Queued all remaining SAFE items." -ForegroundColor Green
                        $decided = $true
                    } else {
                        Write-Host "  [INFO] [A]ll Safe only applies to SAFE items. Optional items always ask individually." -ForegroundColor Yellow
                    }
                }
                's' {
                    $skippedCategories[$item.Category] = $true
                    Write-Host ("  -> Skipping remaining items in '{0}'." -f $item.Category) -ForegroundColor DarkGray
                    $decided = $true
                }
                'q' {
                    Write-Host "  -> Stopping review early." -ForegroundColor Yellow
                    $i = $detected.Count
                    $decided = $true
                }
                default { Write-Host "  Please enter D, K, I (more info), A, S, H (glossary), or Q." -ForegroundColor Yellow }
            }
        }
    }
}

# ------------------------------------------------------------------------------
# Final Confirmation Summary & Optional Sanitized Profile Export
# ------------------------------------------------------------------------------
Write-Host ""
Write-Host "========================================================================" -ForegroundColor Cyan
Write-Host ("  Review Summary: {0} item(s) selected" -f $selected.Count) -ForegroundColor Cyan
Write-Host "========================================================================" -ForegroundColor Cyan

if ($selected.Count -eq 0) {
    Write-Host "No items selected. Nothing was modified." -ForegroundColor Green
    exit 0
}

foreach ($s in $selected) {
    Write-Host ("  - [{0,-7}] {1} ({2})" -f $s.Type.ToUpper(), $s.Name, $s.Target)
}

if ($ExportProfile) {
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    $lines = @(
        "# Generated offline by CleanYourPC",
        "# Apply on a matching PC via: .\tools\cleanyourpc.ps1 -ProfilePath <this-file>",
        ""
    )
    foreach ($s in $selected) { $lines += ("{0}:{1}  # {2}" -f $s.Type, $s.Target, $s.Name) }
    [System.IO.File]::WriteAllText($ExportProfile, ($lines -join "`n") + "`n", $utf8NoBom)
    Write-Host ("`n[EXPORT] Saved reusable profile to: {0}" -f $ExportProfile) -ForegroundColor Cyan
}

if ($DryRun) {
    Write-SessionLog ("DRY-RUN complete. Selected={0} item(s). Zero changes made." -f $selected.Count)
    Write-Host ""
    Write-Host "[DRY-RUN] Preview complete. Zero changes were made to your PC." -ForegroundColor Green
    if ($script:ActiveLogFile) {
        Write-Host ("[LOG] Sanitized session log saved to: {0}" -f $script:ActiveLogFile) -ForegroundColor DarkGray
    }
    exit 0
}

if (-not $ApplyProfile) {
    Write-Host ""
    $confirm = (Read-Host "Type YES to create an automatic backup first and apply these changes (anything else cancels)").Trim()
    if ($confirm -ne 'YES') {
        Write-SessionLog "User cancelled before backup/apply."
        Write-Host "Cancelled. Nothing was modified." -ForegroundColor Yellow
        exit 0
    }
}

# Initialize default sanitized session log for real apply runs (collision-safe + read-only USB fallback)
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
if (-not $script:ActiveLogFile) {
    $logsDir = Resolve-WritableDir -PreferredPath (Join-Path $RepoRoot 'logs') -FallbackLeaf 'logs'
    $script:ActiveLogFile = Get-UniquePath -BasePath (Join-Path $logsDir "cleanyourpc-$stamp") -Extension '.log'
    Write-SessionLog ("=== CleanYourPC v{0} | Mode={1} | OSBuild={2} | Admin={3} ===" -f $CleanYourPCVersion, $modeLabel, $osBuild, $isAdmin)
}

# ------------------------------------------------------------------------------
# Step 1: Automatic Timestamped Backup Snapshot (ALWAYS BEFORE ANY CHANGE!)
# ------------------------------------------------------------------------------
Write-Host ""
Write-Host "[STEP 1/2] Creating automatic backup BEFORE changing anything..." -ForegroundColor Cyan
$backupsRoot = Resolve-WritableDir -PreferredPath (Join-Path $RepoRoot 'backups') -FallbackLeaf 'backups'
$backupDir   = Get-UniquePath -BasePath (Join-Path $backupsRoot "backup-$stamp")
New-Item -ItemType Directory -Path $backupDir -Force | Out-Null

$svcBackup     = @()
$taskBackup    = @()
$startupBackup = @()
$appxBackup    = @()
$regBackup     = @()
$powerBackup   = @()

foreach ($s in $selected) {
    switch ($s.Type) {
        'service' {
            $svcBackup += [ordered]@{ Name = $s.Extra.Name; StartMode = $s.Extra.StartMode; State = $s.Extra.State }
        }
        'task' {
            $taskBackup += [ordered]@{ TaskName = $s.Extra.TaskName; TaskPath = $s.Extra.TaskPath; State = $s.Extra.State.ToString() }
        }
        'startup' {
            $startupBackup += [ordered]@{ Name = $s.Extra.Name; Path = $s.Extra.Path; Value = $s.Extra.Value; ValueKind = $s.Extra.ValueKind }
        }
        'appx' {
            $appxBackup += [ordered]@{ Name = $s.Extra.Name; PackageFullName = $s.Extra.PackageFullName; InstallLocation = $s.Extra.InstallLocation }
        }
        'tweak' {
            if ($s.Extra.Kind -eq 'registry') {
                foreach ($act in $s.Extra.Actions) {
                    $regBackup += [ordered]@{
                        Path     = $act.Path
                        Name     = $act.Name
                        HasValue = $act.Previous.HasValue
                        Value    = $act.Previous.Value
                        Type     = $act.Previous.Type
                    }
                }
            } elseif ($s.Extra.Kind -eq 'power_ac') {
                $powerBackup += [ordered]@{
                    SchemeGuid      = $s.Extra.SchemeGuid
                    Subgroup        = $s.Extra.Subgroup
                    Setting         = $s.Extra.Setting
                    PreviousACValue = $s.Extra.PreviousACValue
                }
            }
        }
    }
}

$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText((Join-Path $backupDir 'services.json'), ($svcBackup | ConvertTo-Json -Depth 4), $utf8NoBom)
[System.IO.File]::WriteAllText((Join-Path $backupDir 'tasks.json'), ($taskBackup | ConvertTo-Json -Depth 4), $utf8NoBom)
[System.IO.File]::WriteAllText((Join-Path $backupDir 'startup.json'), ($startupBackup | ConvertTo-Json -Depth 4), $utf8NoBom)
[System.IO.File]::WriteAllText((Join-Path $backupDir 'appx.json'), ($appxBackup | ConvertTo-Json -Depth 4), $utf8NoBom)
[System.IO.File]::WriteAllText((Join-Path $backupDir 'registry.json'), ($regBackup | ConvertTo-Json -Depth 4), $utf8NoBom)
[System.IO.File]::WriteAllText((Join-Path $backupDir 'power.json'), ($powerBackup | ConvertTo-Json -Depth 4), $utf8NoBom)

$manifest = [ordered]@{
    version    = $CleanYourPCVersion
    created_at = (Get-Date -Format 'o')
    os_build   = $osBuild
    is_admin   = $isAdmin
    count      = $selected.Count
    items      = @($selected | ForEach-Object { "$($_.Type):$($_.Target)" })
}
[System.IO.File]::WriteAllText((Join-Path $backupDir 'manifest.json'), ($manifest | ConvertTo-Json -Depth 4), $utf8NoBom)

Write-Host ("[BACKUP] Snapshot saved to: {0}" -f $backupDir) -ForegroundColor Green
Write-SessionLog ("[BACKUP] Saved snapshot ({0} items) to backups\backup-{1}" -f $selected.Count, $stamp)

# Optional native Windows System Restore Point (when running as Admin)
if ($isAdmin) {
    $wantRp = $CreateRestorePoint
    if (-not $ApplyProfile -and -not $wantRp) {
        $rpAns = (Read-Host "Also create a native Windows System Restore Point before applying? [y/N]").Trim().ToLower()
        if ($rpAns -eq 'y') { $wantRp = $true }
    }
    if ($wantRp) {
        try {
            Checkpoint-Computer -Description "CleanYourPC v$CleanYourPCVersion pre-change snapshot" -RestorePointType MODIFY_SETTINGS -ErrorAction Stop
            Write-Host "  [RESTORE-POINT] Windows System Restore Point created." -ForegroundColor Green
            Write-SessionLog "[RESTORE-POINT] Created Windows System Restore Point."
        } catch {
            Write-Host ("  [INFO] System Restore Point skipped ({0}). JSON backup is still active." -f $_.Exception.Message) -ForegroundColor DarkGray
            Write-SessionLog ("[INFO] System Restore Point skipped: {0}" -f $_.Exception.Message)
        }
    }
}

# ------------------------------------------------------------------------------
# Step 2: Apply Selected Changes (Re-checking Protected Guardrails First!)
# ------------------------------------------------------------------------------
Write-Host ""
Write-Host "[STEP 2/2] Applying selected changes (re-verifying protected guardrails)..." -ForegroundColor Cyan
$applied = 0
$failed  = 0

foreach ($s in $selected) {
    if ($s.Type -ne 'tweak') {
        $protReason = Test-IsProtected -Type $s.Type -TargetName $s.Target -ProtectedRules $protectedRules
        if ($protReason) {
            Write-Host ("  [BLOCKED] Refused to touch protected item {0}:{1} ({2})" -f $s.Type, $s.Target, $protReason) -ForegroundColor Red
            Write-SessionLog ("[BLOCKED] {0}:{1} ({2})" -f $s.Type, $s.Target, $protReason)
            continue
        }
    }

    try {
        switch ($s.Type) {
            'appx' {
                if ($s.NeedsAdmin) {
                    Remove-AppxPackage -Package $s.Extra.PackageFullName -AllUsers -ErrorAction Stop
                } else {
                    Remove-AppxPackage -Package $s.Extra.PackageFullName -ErrorAction Stop
                }
                Write-Host ("  [OK] Removed Appx: {0}" -f $s.Target) -ForegroundColor Green
                Write-SessionLog ("[OK] Removed appx:{0}" -f $s.Target)
                $applied++
            }
            'service' {
                $svcAction = if ($s.PSObject.Properties['ServiceAction'] -and $s.ServiceAction) { $s.ServiceAction } else { 'disable' }
                if ($svcAction -eq 'manual') {
                    try {
                        Set-Service -Name $s.Target -StartupType Manual -ErrorAction Stop
                    } catch {
                        $scOut = sc.exe config "$($s.Target)" start= demand 2>&1
                        if ($LASTEXITCODE -ne 0) {
                            Set-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Services\$($s.Target)" -Name Start -Value 3 -ErrorAction Stop
                        }
                    }
                    Write-Host ("  [OK] Set Service to Manual (on-demand): {0}" -f $s.Target) -ForegroundColor Green
                    Write-SessionLog ("[OK] Set service:{0} -> Manual" -f $s.Target)
                } else {
                    if ($s.Extra.State -eq 'Running') {
                        Stop-Service -Name $s.Target -Force -ErrorAction SilentlyContinue
                    }
                    try {
                        Set-Service -Name $s.Target -StartupType Disabled -ErrorAction Stop
                    } catch {
                        $scOut = sc.exe config "$($s.Target)" start= disabled 2>&1
                        if ($LASTEXITCODE -ne 0) {
                            Set-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Services\$($s.Target)" -Name Start -Value 4 -ErrorAction Stop
                        }
                    }
                    Write-Host ("  [OK] Disabled Service: {0}" -f $s.Target) -ForegroundColor Green
                    Write-SessionLog ("[OK] Disabled service:{0}" -f $s.Target)
                }
                $applied++
            }
            'task' {
                if ($s.Extra.State.ToString() -eq 'Running') {
                    Stop-ScheduledTask -TaskName $s.Extra.TaskName -TaskPath $s.Extra.TaskPath -ErrorAction SilentlyContinue
                }
                Disable-ScheduledTask -TaskName $s.Extra.TaskName -TaskPath $s.Extra.TaskPath -ErrorAction Stop | Out-Null
                Write-Host ("  [OK] Disabled Task: {0}{1}" -f $s.Extra.TaskPath, $s.Extra.TaskName) -ForegroundColor Green
                Write-SessionLog ("[OK] Disabled task:{0}{1}" -f $s.Extra.TaskPath, $s.Extra.TaskName)
                $applied++
            }
            'startup' {
                Remove-ItemProperty -Path $s.Extra.Path -Name $s.Extra.Name -ErrorAction Stop
                Write-Host ("  [OK] Removed Startup Entry: {0}" -f $s.Target) -ForegroundColor Green
                Write-SessionLog ("[OK] Removed startup:{0}" -f $s.Target)
                $applied++
            }
            'tweak' {
                if ($s.Extra.Kind -eq 'registry') {
                    foreach ($act in $s.Extra.Actions) {
                        if (-not (Test-Path $act.Path)) { New-Item -Path $act.Path -Force -ErrorAction Stop | Out-Null }
                        New-ItemProperty -Path $act.Path -Name $act.Name -Value $act.NewValue -PropertyType $act.Type -Force -ErrorAction Stop | Out-Null
                    }
                    Write-Host ("  [OK] Applied Tweak: {0}" -f $s.Name) -ForegroundColor Green
                    Write-SessionLog ("[OK] Applied tweak:{0}" -f $s.Target)
                    $applied++
                } elseif ($s.Extra.Kind -eq 'power_ac') {
                    powercfg /setacvalueindex $s.Extra.SchemeGuid $s.Extra.Subgroup $s.Extra.Setting $s.Extra.NewACValue | Out-Null
                    powercfg /setactive $s.Extra.SchemeGuid | Out-Null
                    Write-Host ("  [OK] Applied AC Power Fix: {0} ({1} -> {2})" -f $s.Name, $s.Extra.PreviousACValue, $s.Extra.NewACValue) -ForegroundColor Green
                    Write-SessionLog ("[OK] Applied tweak:{0} (AC {1} -> {2})" -f $s.Target, $s.Extra.PreviousACValue, $s.Extra.NewACValue)
                    $applied++
                }
            }
        }
    } catch {
        Write-Host ("  [WARN] Failed {0}:{1} — {2}" -f $s.Type, $s.Target, $_.Exception.Message) -ForegroundColor Yellow
        Write-SessionLog ("[WARN] Failed {0}:{1} - {2}" -f $s.Type, $s.Target, $_.Exception.Message)
        $failed++
    }
}

Write-SessionLog ("=== Complete | Applied={0} | Failed={1} ===" -f $applied, $failed)
Write-Host ""
Write-Host ("Done! Applied: {0} | Failed: {1}" -f $applied, $failed) -ForegroundColor Cyan
Write-Host ("Session log (sanitized, safe to share for debugging): {0}" -f $script:ActiveLogFile) -ForegroundColor DarkGray
Write-Host ("To undo everything anytime, run: .\tools\restore.ps1 -BackupDir `"{0}`"" -f $backupDir) -ForegroundColor DarkGray
