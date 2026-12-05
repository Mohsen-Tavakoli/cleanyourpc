<#
.SYNOPSIS
    CleanYourPC — 100% Offline, Interactive & AI-Agentic Windows 10/11 Cleaner & Tuner.
.DESCRIPTION
    Works on any Windows 10 or Windows 11 PC completely offline using stock PowerShell 5.1.
    Supports:
      - Snapshot reuse (-FromSnapshot) so preview/planning skips redundant full-PC scans.
      - Fast targeted lookups on -ApplyProfile so applying a plan never re-scans the whole OS.
      - Structured machine-readable JSON output (-NonInteractive -Json) for AI models.
      - Double-enforced catalog/protected.json guardrails, timestamped backups, and 1-click rollback.
.PARAMETER DryRun
    Preview everything and walk through selections without modifying the PC.
    In interactive mode, offers to save the selected plan or optionally proceed to backup & apply.
.PARAMETER Tier
    Filter items shown: 'All' (Safe + Optional), 'Safe', or 'Optional'.
.PARAMETER SkipTweaks
    Skip universal Windows privacy/gaming/power tweaks from `catalog/tweaks.json`.
.PARAMETER IncludeUnknown
    Also surface uncataloged non-system Store apps and Startup entries.
.PARAMETER NonInteractive
    Print detected items and exit (read-only). Combine with -Json for structured output.
.PARAMETER Json
    Emit machine-readable sanitized JSON to stdout (for AI agents & automation).
.PARAMETER FromSnapshot
    Reuse an existing `tools\audit.ps1 -SaveSnapshot` JSON file instead of re-scanning the PC.
.PARAMETER ProfilePath
    Optional path to a plain-text `.plan.txt` / `debloat.txt` profile to filter or apply.
.PARAMETER ApplyProfile
    Non-interactively back up and apply all items listed in -ProfilePath (requires -ProfilePath).
.PARAMETER CreateRestorePoint
    Also create a native Windows System Restore Point when running as Administrator.
.PARAMETER HelpGuide
    Display the offline Beginner's Guide & Plain-English Glossary and exit.
.PARAMETER ExportProfile
    Optional output path to save selected items as a clean, reusable plan file.
.PARAMETER LogFile
    Optional path to write a sanitized session log.
#>
param(
    [switch]$DryRun,
    [ValidateSet('All', 'Safe', 'Optional')]
    [string]$Tier = 'All',
    [switch]$SkipTweaks,
    [switch]$IncludeUnknown,
    [switch]$NonInteractive,
    [switch]$Json,
    [string]$FromSnapshot,
    [string]$ProfilePath,
    [switch]$ApplyProfile,
    [switch]$CreateRestorePoint,
    [switch]$HelpGuide,
    [string]$ExportProfile,
    [string]$LogFile
)

. (Join-Path $PSScriptRoot 'lib\common.ps1')
. (Join-Path $PSScriptRoot 'lib\ui.ps1')
. (Join-Path $PSScriptRoot 'lib\engine.ps1')

$RepoRoot           = Get-CleanYourPCRepoRoot
$CleanYourPCVersion = Get-CleanYourPCVersion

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

if ($Json -and -not $NonInteractive -and -not $DryRun) {
    Write-Error "-Json is a read-only preview output mode. Combine -Json with -NonInteractive or -DryRun (cannot combine -Json with live -ApplyProfile)."
    exit 2
}

$ErrorActionPreference = 'Continue'
$isAdmin = Test-IsAdministrator

if ($HelpGuide) {
    Show-BeginnersGuide -Version $CleanYourPCVersion
    exit 0
}

$quietUi = [bool]$Json
$modeLabel = if ($NonInteractive) { 'PREVIEW (Non-Interactive Read-Only)' } elseif ($ApplyProfile -and $DryRun) { 'PROFILE DRY-RUN (Preview Only)' } elseif ($ApplyProfile) { 'PROFILE APPLY (Auto-Backup)' } elseif ($DryRun) { 'DRY-RUN (Preview Only)' } else { 'APPLY (With Auto-Backup)' }

if (-not $quietUi) {
    Write-Host "========================================================================" -ForegroundColor Cyan
    Write-Host ("  CleanYourPC v{0}  |  100% Offline  |  Win 10 & 11  |  Any PC Brand" -f $CleanYourPCVersion) -ForegroundColor Cyan
    Write-Host "========================================================================" -ForegroundColor Cyan
    Write-Host ("  Mode  : {0} | Admin: {1} | Tier: {2}" -f $modeLabel, $isAdmin, $Tier) -ForegroundColor DarkGray
    Write-Host ""
}
Write-CleanYourPCLog -Path $script:ActiveLogFile -Message ("=== CleanYourPC v{0} | Mode={1} | Admin={2} | Tier={3} ===" -f $CleanYourPCVersion, $modeLabel, $isAdmin, $Tier)

$protectedRules = Load-ProtectedRules
$catalogItems   = Load-CatalogItems
$tweaksCatalog  = Load-TweaksCatalog
$consensus      = Load-ExamplesConsensus

# Parse optional profile early so -ApplyProfile can run fast targeted lookups
$profileTargets = $null
$blockedTargets = @()
if ($ProfilePath) {
    try {
        $parsedProfile  = Parse-ProfileTargets -ProfilePath $ProfilePath -ProtectedRules $protectedRules
        $profileTargets = @($parsedProfile.Targets)
        $blockedTargets = @($parsedProfile.Blocked)
    } catch {
        Write-Error $_.Exception.Message
        exit 1
    }
    if (-not $quietUi) {
        foreach ($blk in $blockedTargets) {
            Write-Host ("  [BLOCKED] Profile requested protected target {0}:{1} ({2})" -f $blk.Type, $blk.Target, $blk.Reason) -ForegroundColor Red
        }
    }
}

# Build inventory using the fastest safe source (Snapshot -> Targeted Live -> Full Live)
$inventory = $null
$osBuild   = 22000
$osTag     = 'win11'
$activePlan = Get-ActivePowerPlan
$activeGuid = if ($activePlan) { $activePlan.Guid } else { $null }

if ($FromSnapshot) {
    if (-not $quietUi) { Write-Host ("Loading saved audit snapshot (skipping redundant full scan): {0}" -f $FromSnapshot) -ForegroundColor Yellow }
    try {
        $inventory = Get-InventoryFromSnapshot -SnapshotPath $FromSnapshot
        $osBuild   = $inventory.OsBuild
        $osTag     = $inventory.OsTag
    } catch {
        Write-Error $_.Exception.Message
        exit 1
    }
} else {
    $osObj   = Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue
    $osBuild = if ($osObj) { [int]$osObj.BuildNumber } else { 22000 }
    $osTag   = if ($osBuild -ge 22000) { 'win11' } else { 'win10' }

    if ($ApplyProfile -and $null -ne $profileTargets) {
        if (-not $quietUi) { Write-Host ("Checking {0} targeted item(s) from profile (skipping full-PC rescan)..." -f $profileTargets.Count) -ForegroundColor Yellow }
        $inventory = Get-TargetedInventory -ProfileTargets $profileTargets
    } else {
        if (-not $quietUi) { Write-Host "Scanning this PC offline..." -ForegroundColor Yellow }
        $inventory = Get-LiveInventory
    }
}

$matchResult = Find-ActionableItems `
    -Inventory $inventory `
    -CatalogItems $catalogItems `
    -TweaksCatalog $tweaksCatalog `
    -ProtectedRules $protectedRules `
    -Consensus $consensus `
    -OsTag $osTag `
    -OsBuild $osBuild `
    -ActivePowerGuid $activeGuid `
    -Tier $Tier `
    -SkipTweaks:$SkipTweaks `
    -IncludeUnknown:$IncludeUnknown `
    -ProfileTargets $profileTargets `
    -ProfilePath $ProfilePath

$detected        = @($matchResult.Items)
$profileOutcomes = @($matchResult.ProfileOutcomes)
if ($ProfilePath) {
    foreach ($pb in @($blockedTargets)) {
        $profileOutcomes += [PSCustomObject]@{
            PlanLine = ("{0}:{1}" -f $pb.Type, $pb.Target.ToLower())
            Status   = 'blocked'
            Reason   = $pb.Reason
        }
    }
}
foreach ($rb in @($matchResult.RuntimeBlocked)) {
    $blockedTargets += $rb
    if (-not $quietUi) {
        Write-Host ("  [BLOCKED] Refused protected target {0}:{1} ({2})" -f $rb.Type, $rb.Target, $rb.Reason) -ForegroundColor Red
    }
}

$compliantOutcomes = @($profileOutcomes | Where-Object { $_.Status -eq 'already_compliant' })
$skippedOutcomes   = @($profileOutcomes | Where-Object { $_.Status -eq 'skipped' })
$notFoundOutcomes  = @($profileOutcomes | Where-Object { $_.Status -eq 'not_found' })
$blockedOutcomes   = @($profileOutcomes | Where-Object { $_.Status -eq 'blocked' })

if ($ProfilePath -and -not $quietUi) {
    foreach ($co in $compliantOutcomes) {
        Write-Host ("  [SKIP] {0} ({1})" -f $co.PlanLine, $co.Reason) -ForegroundColor DarkGray
    }
    foreach ($so in $skippedOutcomes) {
        Write-Host ("  [SKIP] {0} ({1})" -f $so.PlanLine, $so.Reason) -ForegroundColor Yellow
    }
    foreach ($nf in $notFoundOutcomes) {
        Write-Host ("  [WARN] {0} ({1})" -f $nf.PlanLine, $nf.Reason) -ForegroundColor Yellow
    }
}

$safeCount = @($detected | Where-Object { $_.Tier -eq 'safe' }).Count
$optCount  = @($detected | Where-Object { $_.Tier -eq 'optional' }).Count

# Structured JSON mode (for AI coding assistants & automation — zero Python needed)
if ($Json) {
    $jsonPayload = [ordered]@{
        version               = $CleanYourPCVersion
        mode                  = $modeLabel
        source                = $inventory.Source
        is_admin              = $isAdmin
        os                    = [ordered]@{ build = $osBuild; tag = $osTag }
        protected_rules_count = $protectedRules.Count
        blocked_targets       = @($blockedTargets | ForEach-Object {
            [ordered]@{ type = $_.Type; target = $_.Target; reason = $_.Reason }
        })
        profile_summary       = $(if ($ProfilePath) {
            [ordered]@{
                planned           = $profileOutcomes.Count
                pending           = $detected.Count
                already_compliant = $compliantOutcomes.Count
                skipped           = $skippedOutcomes.Count
                not_found         = $notFoundOutcomes.Count
                blocked           = $blockedOutcomes.Count
            }
        } else { $null })
        profile_outcomes      = $(if ($ProfilePath) {
            @($profileOutcomes | ForEach-Object {
                [ordered]@{ plan_line = $_.PlanLine; status = $_.Status; reason = $_.Reason }
            })
        } else { @() })
        counts                = [ordered]@{
            total    = $detected.Count
            safe     = $safeCount
            optional = $optCount
        }
        items                 = @($detected | ForEach-Object {
            $safePlanTarget = ConvertTo-LiveTargetPattern -Target $_.Target
            [ordered]@{
                plan_line      = "$($_.Type):$safePlanTarget"
                type           = $_.Type
                target         = $_.Target
                name           = $_.Name
                category       = $_.Category
                tier           = $_.Tier
                needs_admin    = [bool]$_.NeedsAdmin
                service_action = if ($_.PSObject.Properties['ServiceAction']) { $_.ServiceAction } else { $null }
                description    = $_.Description
                impact         = $_.Impact
                learn_more     = if ($_.PSObject.Properties['LearnMore']) { $_.LearnMore } else { $null }
                consensus      = $_.Consensus
                detail         = $_.Detail
            }
        })
    }
    $cleanPayload = Protect-SanitizedObject -InputObject $jsonPayload
    Write-Output ($cleanPayload | ConvertTo-Json -Depth 6)
    exit 0
}

Write-Host ("  Found {0} actionable item(s) on this PC ({1} Safe, {2} Optional)." -f $detected.Count, $safeCount, $optCount) -ForegroundColor Green
Write-Host ("  Safety guardrails active: {0} hard-protected OS/AV/hardware/controller rules loaded." -f $protectedRules.Count) -ForegroundColor DarkGray

if ($detected.Count -eq 0) {
    Write-Host ""
    if ($ProfilePath) {
        $plannedCnt = $profileOutcomes.Count
        $sumMsg = "Profile Summary: Planned={0} | Pending=0 | Already Compliant={1} | Skipped={2} | Not Found={3} | Blocked={4}" -f $plannedCnt, $compliantOutcomes.Count, $skippedOutcomes.Count, $notFoundOutcomes.Count, $blockedOutcomes.Count
        Write-Host $sumMsg -ForegroundColor Cyan
        Write-CleanYourPCLog -Path $script:ActiveLogFile -Message $sumMsg
    }
    Write-Host "Your PC looks clean and tuned! No pending items found for tier '$Tier'." -ForegroundColor Green
    exit 0
}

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
$skippedAdminCount = 0

if ($ApplyProfile) {
    foreach ($item in $detected) {
        if ($item.NeedsAdmin -and -not $isAdmin -and -not $DryRun) {
            Write-Host ("  [SKIP-ADMIN] {0}:{1} requires Administrator privileges." -f $item.Type, $item.Target) -ForegroundColor Yellow
            $skippedAdminCount++
            continue
        }
        $selected += $item
    }
} else {
    Write-Host ""
    Write-Host "Review each item 1-by-1. Nothing changes until final confirmation." -ForegroundColor Cyan
    Write-Host "Controls: [D]isable/Apply (or Y)  [K]eep (Enter)  [I]nfo  [A]ll Safe  [S]kip cat  [H]elp  [Q]uit" -ForegroundColor DarkGray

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
            $ans = (Read-HostTrimmed -Prompt "  Action? $verb / [K]eep (Enter) / [I]nfo / [A]ll Safe / [S]kip cat / [H]elp / [Q]uit").ToLower()
            switch ($ans) {
                ''  { $decided = $true }
                'k' { $decided = $true }
                'i' { Show-ItemInfoCard -Item $item }
                '?' { Show-ItemInfoCard -Item $item }
                'h' { Show-BeginnersGuide }
                { $_ -in @('d', 'y', 'yes') } {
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
                default { Write-Host "  Please enter D (or Y), K, I (more info), A, S, H (glossary), or Q." -ForegroundColor Yellow }
            }
        }
    }
}

# ------------------------------------------------------------------------------
# Final Confirmation Summary, Optional Export & Dry-Run -> Apply Handoff
# ------------------------------------------------------------------------------
Write-Host ""
Write-Host "========================================================================" -ForegroundColor Cyan
Write-Host ("  Review Summary: {0} item(s) selected" -f $selected.Count) -ForegroundColor Cyan
Write-Host "========================================================================" -ForegroundColor Cyan

if ($selected.Count -eq 0) {
    if ($ProfilePath) {
        $plannedCnt = $profileOutcomes.Count
        $skipTot = $skippedOutcomes.Count + $skippedAdminCount
        $sumMsg = "Profile Summary: Planned={0} | Selected=0 | Already Compliant={1} | Skipped={2} | Not Found={3} | Blocked={4}" -f $plannedCnt, $compliantOutcomes.Count, $skipTot, $notFoundOutcomes.Count, $blockedOutcomes.Count
        Write-Host $sumMsg -ForegroundColor Cyan
        Write-CleanYourPCLog -Path $script:ActiveLogFile -Message $sumMsg
    }
    Write-Host "No items selected. Nothing was modified." -ForegroundColor Green
    exit 0
}

foreach ($s in $selected) {
    Write-Host ("  - [{0,-7}] {1} ({2})" -f $s.Type.ToUpper(), $s.Name, $s.Target)
}

if ($ExportProfile) {
    Export-CleanYourPCPlan -Path $ExportProfile -Selected $selected
    Write-Host ("`n[EXPORT] Saved reusable profile to: {0}" -f $ExportProfile) -ForegroundColor Cyan
}

if ($DryRun) {
    # In interactive -DryRun (not -ApplyProfile), offer to save the plan or apply right away without re-scanning
    $proceedToApply = $false
    if (-not $ApplyProfile) {
        Write-Host ""
        $nextChoice = Read-HostTrimmed -Prompt "[DRY-RUN] Next? [Enter] Finish (zero changes) / [S]ave plan file / type APPLY to back up & apply now"
        if ($nextChoice -ieq 's') {
            $planOut = Join-Path (Resolve-WritableDir -PreferredPath $RepoRoot -FallbackLeaf 'plans' -Quiet) ("plan-{0}.plan.txt" -f (Get-Date -Format 'yyyyMMdd-HHmmss'))
            Export-CleanYourPCPlan -Path $planOut -Selected $selected
            Write-Host ("[SAVED] Reusable plan written to: {0}" -f $planOut) -ForegroundColor Cyan
            Write-Host ("        Apply later without rescanning: powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\cleanyourpc.ps1 -ProfilePath `"{0}`" -ApplyProfile" -f $planOut) -ForegroundColor DarkGray
        } elseif ($nextChoice -ceq 'APPLY') {
            $eligible = @()
            foreach ($s in $selected) {
                if ($s.NeedsAdmin -and -not $isAdmin) {
                    Write-Host ("  [SKIP-ADMIN] {0}:{1} requires Administrator privileges." -f $s.Type, $s.Target) -ForegroundColor Yellow
                } else {
                    $eligible += $s
                }
            }
            $selected = $eligible
            if ($selected.Count -gt 0) {
                $proceedToApply = $true
                $modeLabel = 'DRY-RUN -> APPLY (With Auto-Backup)'
            }
        }
    }

    if (-not $proceedToApply) {
        if ($ProfilePath) {
            $plannedCnt = $profileOutcomes.Count
            $drySum = "Profile Summary: Planned={0} | Pending={1} | Already Compliant={2} | Skipped={3} | Not Found={4} | Blocked={5}" -f $plannedCnt, $selected.Count, $compliantOutcomes.Count, ($skippedOutcomes.Count + $skippedAdminCount), $notFoundOutcomes.Count, $blockedOutcomes.Count
            Write-Host $drySum -ForegroundColor Cyan
            Write-CleanYourPCLog -Path $script:ActiveLogFile -Message $drySum
        }
        Write-CleanYourPCLog -Path $script:ActiveLogFile -Message ("DRY-RUN complete. Selected={0} item(s). Zero changes made." -f $selected.Count)
        Write-Host ""
        Write-Host "[DRY-RUN] Preview complete. Zero changes were made to your PC." -ForegroundColor Green
        if ($script:ActiveLogFile) {
            Write-Host ("[LOG] Sanitized session log saved to: {0}" -f $script:ActiveLogFile) -ForegroundColor DarkGray
        }
        exit 0
    }
}

if (-not $ApplyProfile) {
    Write-Host ""
    $confirm = Read-HostTrimmed -Prompt "Type YES to create an automatic backup first and apply these changes (anything else cancels)"
    if ($confirm -ne 'YES') {
        Write-CleanYourPCLog -Path $script:ActiveLogFile -Message "User cancelled before backup/apply."
        Write-Host "Cancelled. Nothing was modified." -ForegroundColor Yellow
        exit 0
    }
}

$null = Invoke-CleanYourPCBackupAndApply `
    -Selected $selected `
    -ProtectedRules $protectedRules `
    -RepoRoot $RepoRoot `
    -Version $CleanYourPCVersion `
    -OsBuild $osBuild `
    -IsAdmin $isAdmin `
    -ModeLabel $modeLabel `
    -LogFile $script:ActiveLogFile `
    -ApplyProfile:$ApplyProfile `
    -CreateRestorePoint:$CreateRestorePoint `
    -ProfileOutcomes $(if ($ProfilePath) { $profileOutcomes } else { $null }) `
    -BlockedTargets $(if ($ProfilePath) { $blockedTargets } else { $null }) `
    -SkippedAdminCount $skippedAdminCount
