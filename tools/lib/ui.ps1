<#
.SYNOPSIS
    CleanYourPC shared PowerShell UI components — banners, Beginner's Guide, and offline Info Cards.
#>

function Write-CleanYourPCBanner {
    param(
        [Parameter(Mandatory = $true)][string]$Title,
        [string]$Version = (Get-CleanYourPCVersion)
    )
    Write-Host "========================================================================" -ForegroundColor Cyan
    Write-Host ("  CleanYourPC v{0} {1}" -f $Version, $Title) -ForegroundColor Cyan
    Write-Host "========================================================================" -ForegroundColor Cyan
}

function Show-BeginnersGuide {
    param([string]$Version = (Get-CleanYourPCVersion))
    Write-Host ""
    Write-Host "========================================================================" -ForegroundColor Cyan
    Write-Host ("  CleanYourPC v{0} — Offline Beginner's Guide & Plain-English Glossary" -f $Version) -ForegroundColor Cyan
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
