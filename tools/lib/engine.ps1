<#
.SYNOPSIS
    CleanYourPC core scan, snapshot reuse, matching, backup, and apply engine helpers.
.DESCRIPTION
    Dot-sourced by tools\cleanyourpc.ps1 to keep the CLI entrypoint concise, modular,
    and easy to audit. Supports:
      - Full live OS discovery (Get-LiveInventory)
      - Zero-rescan snapshot reuse (Get-InventoryFromSnapshot)
      - Fast targeted lookups for -ApplyProfile (Get-TargetedInventory)
      - Double-enforced catalog/protected.json guardrails, backups, and 1-click rollback.
#>

function ConvertTo-LiveTargetPattern {
    param([string]$Target)
    if (-not $Target) { return '' }
    $p = $Target.Replace('<USER-SID>', 'S-1-5-21-*')
    $p = $p.Replace('<USER>', '*')
    $p = $p.Replace('<PC>', '*')
    return $p
}

function Parse-ProfileTargets {
    param(
        [Parameter(Mandatory = $true)][string]$ProfilePath,
        [Parameter(Mandatory = $true)][array]$ProtectedRules
    )
    if (-not (Test-Path $ProfilePath)) {
        throw "Profile file not found: $ProfilePath"
    }
    $targets = @()
    $blocked = @()
    foreach ($rawLine in (Get-Content $ProfilePath -Encoding UTF8)) {
        $l = $rawLine.Trim()
        if ($l -and -not $l.StartsWith('#') -and $l -match '^(appx|service|task|startup|tweak):([^#]+?)(?:\s*#.*)?$') {
            $pType   = $matches[1].ToLower()
            $pTarget = $matches[2].Trim()
            if ([string]::IsNullOrWhiteSpace($pTarget)) { continue }
            if ($pType -ne 'tweak') {
                $protReason = Test-IsProtected -Type $pType -TargetName $pTarget -ProtectedRules $ProtectedRules
                if ($protReason) {
                    $blocked += [PSCustomObject]@{
                        Type   = $pType
                        Target = $pTarget
                        Reason = $protReason
                    }
                    continue
                }
            }
            $targets += ($pType + ':' + $pTarget.ToLower())
        }
    }
    return [PSCustomObject]@{
        Targets = @($targets)
        Blocked = @($blocked)
    }
}

function Get-StartupRunPaths {
    return @(
        @{
            Path         = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
            ApprovedPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run'
            Scope        = 'HKCU'
            NeedsAdmin   = $false
        },
        @{
            Path         = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run'
            ApprovedPath = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run'
            Scope        = 'HKLM'
            NeedsAdmin   = $true
        },
        @{
            Path         = 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'
            ApprovedPath = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run32'
            Scope        = 'HKLM32'
            NeedsAdmin   = $true
        }
    )
}

function Get-LiveStartupEntries {
    param([switch]$IncludeDisabled)
    $entries = @()
    foreach ($rp in (Get-StartupRunPaths)) {
        if (-not (Test-Path $rp.Path)) { continue }
        try {
            $regItem = Get-Item -Path $rp.Path -ErrorAction Stop
            foreach ($vn in $regItem.GetValueNames()) {
                if ([string]::IsNullOrWhiteSpace($vn)) { continue }
                $isEnabled = Test-StartupEntryEnabled -ApprovedPath $rp.ApprovedPath -EntryName $vn
                if (-not $IncludeDisabled -and -not $isEnabled) { continue }
                $entries += [PSCustomObject]@{
                    Name       = $vn
                    Scope      = $rp.Scope
                    Path       = $rp.Path
                    Value      = $regItem.GetValue($vn)
                    ValueKind  = $regItem.GetValueKind($vn).ToString()
                    NeedsAdmin = $rp.NeedsAdmin
                    Enabled    = $isEnabled
                }
            }
        } catch {}
    }
    return @($entries)
}

function Get-LiveServicesInventory {
    $svcs = @()
    try {
        $svcs = @(Get-CimInstance Win32_Service -ErrorAction Stop | Where-Object { $_.StartMode -ne 'Disabled' })
    } catch {
        $svcs = @()
    }
    if ($svcs.Count -eq 0) {
        try {
            $rawGs = @(Get-Service -ErrorAction SilentlyContinue)
            foreach ($gs in $rawGs) {
                try {
                    $stMode = $gs.StartType.ToString()
                    if ($stMode -eq 'Disabled') { continue }
                    $svcs += [PSCustomObject]@{
                        Name        = $gs.Name
                        DisplayName = $gs.DisplayName
                        StartMode   = $stMode
                        State       = $gs.Status.ToString()
                    }
                } catch {}
            }
        } catch {
            $svcs = @()
        }
    }
    return @($svcs)
}

function Get-LiveInventory {
    $installedAppx    = @(Get-AppxPackage -ErrorAction SilentlyContinue | Where-Object { -not $_.IsFramework })
    $installedSvcs    = Get-LiveServicesInventory
    $installedTasks   = @(Get-ScheduledTask -ErrorAction SilentlyContinue | Where-Object { $_.State -ne 'Disabled' })
    $installedStartup = Get-LiveStartupEntries
    return [PSCustomObject]@{
        Source  = 'live'
        Appx    = @($installedAppx)
        Services = @($installedSvcs)
        Tasks   = @($installedTasks)
        Startup = @($installedStartup)
    }
}

function Get-TargetedInventory {
    <#
    .SYNOPSIS
        Fast targeted lookup for -ApplyProfile: only queries the exact OS subsystems
        actually present in the approved plan file (avoiding a redundant full-PC scan).
    #>
    param(
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][array]$ProfileTargets
    )
    $needAppx    = $false
    $needService = $false
    $needTask    = $false
    $needStartup = $false
    $appxPats    = @()
    $svcPats     = @()
    $taskPats    = @()
    $startupPats = @()

    foreach ($pt in $ProfileTargets) {
        $parts = $pt.Split(':', 2)
        if ($parts.Count -lt 2) { continue }
        switch ($parts[0]) {
            'appx'    { $needAppx = $true;    $appxPats    += $parts[1] }
            'service' { $needService = $true; $svcPats     += $parts[1] }
            'task'    { $needTask = $true;    $taskPats    += $parts[1] }
            'startup' { $needStartup = $true; $startupPats += $parts[1] }
        }
    }

    $appx = @()
    if ($needAppx) {
        $seen = @{}
        foreach ($pat in ($appxPats | Select-Object -Unique)) {
            $livePat = ConvertTo-LiveTargetPattern -Target $pat
            $found = @(Get-AppxPackage -Name $livePat -ErrorAction SilentlyContinue | Where-Object { -not $_.IsFramework })
            foreach ($pkg in $found) {
                $k = $pkg.PackageFullName.ToLowerInvariant()
                if (-not $seen.ContainsKey($k)) { $seen[$k] = $true; $appx += $pkg }
            }
        }
    }

    $svcs = @()
    if ($needService) {
        $hasWildcard = @($svcPats | Where-Object { (ConvertTo-LiveTargetPattern -Target $_) -match '[\*\?]' }).Count -gt 0
        if ($hasWildcard) {
            $svcs = Get-LiveServicesInventory
        } else {
            foreach ($pat in ($svcPats | Select-Object -Unique)) {
                $escaped = $pat.Replace("'", "''")
                $s = $null
                try {
                    $s = Get-CimInstance Win32_Service -Filter "Name='$escaped'" -ErrorAction Stop | Select-Object -First 1
                } catch {}
                if (-not $s) {
                    try {
                        $gs = Get-Service -Name $pat -ErrorAction Stop | Select-Object -First 1
                        if ($gs) {
                            $s = [PSCustomObject]@{
                                Name        = $gs.Name
                                DisplayName = $gs.DisplayName
                                StartMode   = $gs.StartType.ToString()
                                State       = $gs.Status.ToString()
                            }
                        }
                    } catch {}
                }
                if ($s -and $s.StartMode -ne 'Disabled') { $svcs += $s }
            }
        }
    }

    $tasks = @()
    if ($needTask) {
        $seenT = @{}
        foreach ($pat in ($taskPats | Select-Object -Unique)) {
            $livePat = ConvertTo-LiveTargetPattern -Target $pat
            $foundT = @(Get-ScheduledTask -TaskName $livePat -ErrorAction SilentlyContinue | Where-Object { $_.State -ne 'Disabled' })
            foreach ($tk in $foundT) {
                $k = ("$($tk.TaskPath)$($tk.TaskName)").ToLowerInvariant()
                if (-not $seenT.ContainsKey($k)) { $seenT[$k] = $true; $tasks += $tk }
            }
        }
    }

    $startup = @()
    if ($needStartup) {
        $startup = Get-LiveStartupEntries
    }

    return [PSCustomObject]@{
        Source   = 'targeted-live'
        Appx     = @($appx)
        Services = @($svcs)
        Tasks    = @($tasks)
        Startup  = @($startup)
    }
}

function Get-InventoryFromSnapshot {
    <#
    .SYNOPSIS
        Loads Appx, Services, Tasks, Startup, and OS metadata from a saved audit.ps1 JSON snapshot
        so -NonInteractive / -DryRun planning skips redundant full-PC scanning.
    #>
    param(
        [Parameter(Mandatory = $true)][string]$SnapshotPath
    )
    if (-not (Test-Path $SnapshotPath)) {
        throw "Snapshot file not found: $SnapshotPath"
    }
    $snap = Get-Content -Path $SnapshotPath -Raw -Encoding UTF8 | ConvertFrom-Json

    $appx = @()
    foreach ($a in @($snap.appx)) {
        if (-not $a) { continue }
        $appx += [PSCustomObject]@{
            Name            = "$a"
            PackageFullName = "$a"
            InstallLocation = ''
            Publisher       = 'Snapshot'
            SignatureKind   = 'Store'
            FromSnapshot    = $true
        }
    }

    $svcs = @()
    foreach ($s in @($snap.services)) {
        if (-not $s -or -not $s.name) { continue }
        if ("$($s.start_mode)" -eq 'Disabled') { continue }
        $svcs += [PSCustomObject]@{
            Name         = "$($s.name)"
            DisplayName  = if ($s.display_name) { "$($s.display_name)" } else { "$($s.name)" }
            StartMode    = if ($s.start_mode) { "$($s.start_mode)" } else { 'Auto' }
            State        = if ($s.state) { "$($s.state)" } else { 'Stopped' }
            FromSnapshot = $true
        }
    }

    $tasks = @()
    foreach ($t in @($snap.tasks)) {
        if (-not $t -or -not $t.name) { continue }
        if ("$($t.state)" -eq 'Disabled') { continue }
        $tasks += [PSCustomObject]@{
            TaskName     = "$($t.name)"
            TaskPath     = if ($t.path) { "$($t.path)" } else { '\' }
            State        = if ($t.state) { "$($t.state)" } else { 'Ready' }
            FromSnapshot = $true
        }
    }

    $startup = @()
    $scopePathMap = @{
        'HKCU'   = @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'; NeedsAdmin = $false }
        'HKLM'   = @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run'; NeedsAdmin = $true }
        'HKLM32' = @{ Path = 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'; NeedsAdmin = $true }
    }
    foreach ($st in @($snap.startup)) {
        if (-not $st -or -not $st.name) { continue }
        if ($st.PSObject.Properties['enabled'] -and $st.enabled -eq $false) { continue }
        $sc = if ($st.scope -and $scopePathMap.ContainsKey($st.scope)) { $st.scope } else { 'HKCU' }
        $meta = $scopePathMap[$sc]
        $startup += [PSCustomObject]@{
            Name         = "$($st.name)"
            Scope        = $sc
            Path         = $meta.Path
            Value        = ''
            ValueKind    = 'String'
            NeedsAdmin   = $meta.NeedsAdmin
            FromSnapshot = $true
        }
    }

    $osBuild = if ($snap.os -and $snap.os.build) { [int]$snap.os.build } else { 22000 }
    $osTag   = if ($snap.os -and $snap.os.tag) { "$($snap.os.tag)" } elseif ($osBuild -ge 22000) { 'win11' } else { 'win10' }

    return [PSCustomObject]@{
        Source      = 'snapshot'
        Snapshot    = $snap
        OsBuild     = $osBuild
        OsTag       = $osTag
        Appx        = @($appx)
        Services    = @($svcs)
        Tasks       = @($tasks)
        Startup     = @($startup)
    }
}

function Find-ActionableItems {
    param(
        [Parameter(Mandatory = $true)]$Inventory,
        [Parameter(Mandatory = $true)][array]$CatalogItems,
        [Parameter(Mandatory = $true)][array]$TweaksCatalog,
        [Parameter(Mandatory = $true)][array]$ProtectedRules,
        [Parameter(Mandatory = $true)][hashtable]$Consensus,
        [Parameter(Mandatory = $true)][string]$OsTag,
        [Parameter(Mandatory = $true)][int]$OsBuild,
        [string]$ActivePowerGuid,
        [string]$Tier = 'All',
        [switch]$SkipTweaks,
        [switch]$IncludeUnknown,
        [AllowNull()][array]$ProfileTargets = $null,
        [string]$ProfilePath = ''
    )

    $installedAppx    = @($Inventory.Appx)
    $installedSvcs    = @($Inventory.Services)
    $installedTasks   = @($Inventory.Tasks)
    $installedStartup = @($Inventory.Startup)

    $detected = @()
    $seenTargetKeys = @{}
    $catalogHandledTargets = @{}
    $catalogTierFilteredTargets = @{}
    $catalogMatchedAppx = @{}
    $catalogMatchedStartup = @{}
    $runtimeBlocked = @()

    # --- 1. Match Catalog Bloat Items ---
    foreach ($cat in $CatalogItems) {
        if ($cat.os -and ($cat.os -notcontains $OsTag)) { continue }

        # Pre-register catalog-managed targets (including already-Manual services and tier-filtered items)
        # so Section 3b never falls back and downgrades an already-compliant Manual service to 'disable'.
        if ($cat.type -eq 'service') {
            $preSvcAction = if ($cat.PSObject.Properties['service_action'] -and $cat.service_action) { $cat.service_action.ToLower() } else { 'disable' }
            foreach ($sv in $installedSvcs) {
                if ($sv.Name -like $cat.pattern) {
                    if ($preSvcAction -eq 'manual' -and $sv.StartMode -notin @('Auto', 'Automatic')) {
                        $catalogHandledTargets[('service:' + $sv.Name.ToLower())] = $true
                    } elseif (($Tier -eq 'Safe' -and $cat.tier -ne 'safe') -or ($Tier -eq 'Optional' -and $cat.tier -ne 'optional')) {
                        $catalogHandledTargets[('service:' + $sv.Name.ToLower())] = $true
                        $catalogTierFilteredTargets[('service:' + $sv.Name.ToLower())] = $true
                    }
                }
            }
        }

        if ($Tier -eq 'Safe' -and $cat.tier -ne 'safe') { continue }
        if ($Tier -eq 'Optional' -and $cat.tier -ne 'optional') { continue }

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

            $protReason = Test-IsProtected -Type $cat.type -TargetName $m.Target -ProtectedRules $ProtectedRules
            if ($protReason) { continue }

            if ($null -ne $ProfileTargets) {
                $inProfile = $false
                foreach ($pt in $ProfileTargets) {
                    $parts = $pt.Split(':', 2)
                    $livePat = (ConvertTo-LiveTargetPattern -Target $parts[1]).ToLower()
                    if ($parts[0] -eq $cat.type -and ($m.Target.ToLower() -like $livePat)) {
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
                Consensus     = (Get-ConsensusSummary -Type $cat.type -TargetName $m.Target -Consensus $Consensus)
            }
        }
    }

    # --- 2. Match Universal Windows Tweaks (only if NOT already applied!) ---
    if (-not $SkipTweaks) {
        foreach ($tw in $TweaksCatalog) {
            if ($Tier -eq 'Safe' -and $tw.tier -ne 'safe') { continue }
            if ($Tier -eq 'Optional' -and $tw.tier -ne 'optional') { continue }
            if ($tw.os -and ($tw.os -notcontains $OsTag)) { continue }
            if ($tw.PSObject.Properties['min_build'] -and $OsBuild -gt 0 -and $OsBuild -lt [int]$tw.min_build) { continue }
            if ($tw.PSObject.Properties['max_build'] -and $OsBuild -gt 0 -and $OsBuild -gt [int]$tw.max_build) { continue }

            $twTarget = $tw.id -replace '^tweak:', ''
            if ($null -ne $ProfileTargets) {
                if ($ProfileTargets -notcontains ("tweak:" + $twTarget.ToLower())) { continue }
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
            } elseif ($tw.kind -eq 'power_ac' -and $ActivePowerGuid) {
                $curVal = Get-PowerAcIndex -SchemeGuid $ActivePowerGuid -Subgroup $tw.subgroup -Setting $tw.setting
                if ($null -ne $curVal -and $curVal -gt [int]$tw.trigger_gt) {
                    $needsChange = $true
                    $tweakExtra = [PSCustomObject]@{
                        Kind            = 'power_ac'
                        SchemeGuid      = $ActivePowerGuid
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
    if ($IncludeUnknown -and $Tier -ne 'Safe' -and $null -eq $ProfileTargets) {
        foreach ($pkg in $installedAppx) {
            if ($pkg.SignatureKind -eq 'System') { continue }
            if ($catalogMatchedAppx.ContainsKey($pkg.Name.ToLower())) { continue }
            if (Test-IsProtected -Type 'appx' -TargetName $pkg.Name -ProtectedRules $ProtectedRules) { continue }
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
            if (Test-IsProtected -Type 'startup' -TargetName $st.Name -ProtectedRules $ProtectedRules) { continue }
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

    # --- 3b. Uncataloged Targets Explicitly Named in -ProfilePath ---
    if ($null -ne $ProfileTargets) {
        foreach ($pt in $ProfileTargets) {
            $parts = $pt.Split(':', 2)
            $pType = $parts[0]
            $pPat  = (ConvertTo-LiveTargetPattern -Target $parts[1]).ToLower()
            if ($pType -eq 'tweak') { continue }

            $extraMatches = @()
            switch ($pType) {
                'appx' {
                    $extraMatches = @($installedAppx | Where-Object { $_.Name.ToLower() -like $pPat } | ForEach-Object {
                        [PSCustomObject]@{ Target = $_.Name; Detail = $_.PackageFullName; Extra = $_; NeedsAdmin = $false }
                    })
                }
                'service' {
                    $extraMatches = @($installedSvcs | Where-Object {
                        ($_.Name.ToLower() -like $pPat) -and (-not $catalogHandledTargets.ContainsKey(('service:' + $_.Name.ToLower())))
                    } | ForEach-Object {
                        [PSCustomObject]@{ Target = $_.Name; Detail = ("{0} [{1}/{2}]" -f $_.DisplayName, $_.StartMode, $_.State); Extra = $_; NeedsAdmin = $true }
                    })
                }
                'task' {
                    $extraMatches = @($installedTasks | Where-Object { $_.TaskName.ToLower() -like $pPat } | ForEach-Object {
                        [PSCustomObject]@{ Target = $_.TaskName; Detail = ("{0}{1} [{2}]" -f $_.TaskPath, $_.TaskName, $_.State); Extra = $_ }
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

                $protReason = Test-IsProtected -Type $pType -TargetName $em.Target -ProtectedRules $ProtectedRules
                if ($protReason) {
                    $runtimeBlocked += [PSCustomObject]@{ Type = $pType; Target = $em.Target; Reason = $protReason }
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

    $detected = @($detected | Sort-Object `
        @{ Expression = { if ($_.Category -like 'Uncataloged*') { 2 } elseif ($_.Tier -eq 'safe') { 0 } else { 1 } } }, `
        Category, Name, Target)

    # Track explicit per-plan-line outcomes when -ProfilePath was supplied (eliminates silent drops)
    $profileOutcomes = @()
    if ($null -ne $ProfileTargets) {
        $twLookup = @{}
        foreach ($tw in $TweaksCatalog) {
            $k = ($tw.id -replace '^tweak:', '').ToLower()
            $twLookup[$k] = $tw
        }
        foreach ($pt in $ProfileTargets) {
            $parts = $pt.Split(':', 2)
            if ($parts.Count -lt 2) { continue }
            $pType = $parts[0]
            $pRaw  = $parts[1]
            $pPat  = (ConvertTo-LiveTargetPattern -Target $pRaw).ToLower()

            $matchedPending = $false
            foreach ($d in $detected) {
                if ($d.Type -eq $pType) {
                    if ($pType -eq 'tweak' -and $d.Target.ToLower() -eq $pRaw.ToLower()) {
                        $matchedPending = $true; break
                    } elseif ($pType -ne 'tweak' -and $d.Target.ToLower() -like $pPat) {
                        $matchedPending = $true; break
                    }
                }
            }
            if ($matchedPending) {
                $profileOutcomes += [PSCustomObject]@{ PlanLine = $pt; Status = 'pending'; Reason = 'Matched and queued for preview/apply' }
                continue
            }

            $matchedBlocked = $false
            foreach ($rb in $runtimeBlocked) {
                if ($rb.Type -eq $pType -and $rb.Target.ToLower() -like $pPat) {
                    $profileOutcomes += [PSCustomObject]@{ PlanLine = $pt; Status = 'blocked'; Reason = $rb.Reason }
                    $matchedBlocked = $true; break
                }
            }
            if ($matchedBlocked) { continue }

            if ($pType -eq 'tweak') {
                if ($SkipTweaks) {
                    $profileOutcomes += [PSCustomObject]@{ PlanLine = $pt; Status = 'skipped'; Reason = 'Skipped by -SkipTweaks' }
                } elseif (-not $twLookup.ContainsKey($pRaw.ToLower())) {
                    $profileOutcomes += [PSCustomObject]@{ PlanLine = $pt; Status = 'not_found'; Reason = 'Unknown tweak ID (not in catalog/tweaks.json)' }
                } else {
                    $twDef = $twLookup[$pRaw.ToLower()]
                    if ($Tier -eq 'Safe' -and $twDef.tier -ne 'safe') {
                        $profileOutcomes += [PSCustomObject]@{ PlanLine = $pt; Status = 'skipped'; Reason = "Filtered out by -Tier $Tier" }
                    } elseif ($Tier -eq 'Optional' -and $twDef.tier -ne 'optional') {
                        $profileOutcomes += [PSCustomObject]@{ PlanLine = $pt; Status = 'skipped'; Reason = "Filtered out by -Tier $Tier" }
                    } elseif ($twDef.os -and ($twDef.os -notcontains $OsTag)) {
                        $profileOutcomes += [PSCustomObject]@{ PlanLine = $pt; Status = 'skipped'; Reason = "Not applicable on $OsTag" }
                    } elseif ($twDef.PSObject.Properties['min_build'] -and $OsBuild -gt 0 -and $OsBuild -lt [int]$twDef.min_build) {
                        $profileOutcomes += [PSCustomObject]@{ PlanLine = $pt; Status = 'skipped'; Reason = "Requires Windows build >= $($twDef.min_build) (current: $OsBuild)" }
                    } elseif ($twDef.PSObject.Properties['max_build'] -and $OsBuild -gt 0 -and $OsBuild -gt [int]$twDef.max_build) {
                        $profileOutcomes += [PSCustomObject]@{ PlanLine = $pt; Status = 'skipped'; Reason = "Gated to Windows build <= $($twDef.max_build) (current: $OsBuild)" }
                    } else {
                        $profileOutcomes += [PSCustomObject]@{ PlanLine = $pt; Status = 'already_compliant'; Reason = 'Already in desired state' }
                    }
                }
            } elseif ($pType -eq 'service') {
                if ($catalogTierFilteredTargets.ContainsKey(('service:' + $pRaw.ToLower()))) {
                    $profileOutcomes += [PSCustomObject]@{ PlanLine = $pt; Status = 'skipped'; Reason = "Filtered out by -Tier $Tier" }
                } elseif ($catalogHandledTargets.ContainsKey(('service:' + $pRaw.ToLower()))) {
                    $profileOutcomes += [PSCustomObject]@{ PlanLine = $pt; Status = 'already_compliant'; Reason = 'Service already Manual/compliant' }
                } else {
                    $isDisabledSvc = $false
                    if ($Inventory.Source -eq 'snapshot' -and $Inventory.Snapshot) {
                        $hit = @($Inventory.Snapshot.services | Where-Object { $_.name -and $_.name.ToLower() -like $pPat -and "$($_.start_mode)" -eq 'Disabled' })
                        if ($hit.Count -gt 0) { $isDisabledSvc = $true }
                    } else {
                        try {
                            $liveSvcPat = ConvertTo-LiveTargetPattern -Target $pRaw
                            $gs = Get-Service -Name $liveSvcPat -ErrorAction Stop | Where-Object { $_.StartType.ToString() -eq 'Disabled' } | Select-Object -First 1
                            if ($gs) { $isDisabledSvc = $true }
                        } catch {}
                    }
                    if ($isDisabledSvc) {
                        $profileOutcomes += [PSCustomObject]@{ PlanLine = $pt; Status = 'already_compliant'; Reason = 'Service already Disabled' }
                    } else {
                        $profileOutcomes += [PSCustomObject]@{ PlanLine = $pt; Status = 'not_found'; Reason = 'Service not installed on this PC' }
                    }
                }
            } elseif ($pType -eq 'task') {
                $isDisabledTask = $false
                if ($Inventory.Source -eq 'snapshot' -and $Inventory.Snapshot) {
                    $hitT = @($Inventory.Snapshot.tasks | Where-Object { $_.name -and $_.name.ToLower() -like $pPat -and "$($_.state)" -eq 'Disabled' })
                    if ($hitT.Count -gt 0) { $isDisabledTask = $true }
                } else {
                    try {
                        $gt = @(Get-ScheduledTask -TaskName (ConvertTo-LiveTargetPattern -Target $pRaw) -ErrorAction Stop | Where-Object { $_.State -eq 'Disabled' })
                        if ($gt.Count -gt 0) { $isDisabledTask = $true }
                    } catch {}
                }
                if ($isDisabledTask) {
                    $profileOutcomes += [PSCustomObject]@{ PlanLine = $pt; Status = 'already_compliant'; Reason = 'Scheduled task already Disabled' }
                } else {
                    $profileOutcomes += [PSCustomObject]@{ PlanLine = $pt; Status = 'not_found'; Reason = 'Scheduled task not found on this PC' }
                }
            } elseif ($pType -eq 'appx') {
                $profileOutcomes += [PSCustomObject]@{ PlanLine = $pt; Status = 'not_found'; Reason = 'Store app not installed or already removed' }
            } elseif ($pType -eq 'startup') {
                $profileOutcomes += [PSCustomObject]@{ PlanLine = $pt; Status = 'not_found'; Reason = 'Startup entry not active in Run keys' }
            }
        }
    }

    return [PSCustomObject]@{
        Items           = @($detected)
        RuntimeBlocked  = @($runtimeBlocked)
        ProfileOutcomes = @($profileOutcomes)
    }
}

function Resolve-SnapshotSelectionsForApply {
    <#
    .SYNOPSIS
        When selections were built from -FromSnapshot, hydrate live PackageFullName /
        TaskPath / Startup Value metadata ONLY for the chosen items right before backup & apply.
    #>
    param([Parameter(Mandatory = $true)][array]$Selected)
    $resolved = @()
    foreach ($s in $Selected) {
        if ($s.Type -eq 'tweak' -or -not ($s.Extra -and $s.Extra.PSObject.Properties['FromSnapshot'] -and $s.Extra.FromSnapshot)) {
            $resolved += $s
            continue
        }
        $liveExtra = $null
        switch ($s.Type) {
            'appx' {
                $livePat = ConvertTo-LiveTargetPattern -Target $s.Target
                $liveExtra = Get-AppxPackage -Name $livePat -ErrorAction SilentlyContinue | Select-Object -First 1
            }
            'service' {
                $esc = $s.Target.Replace("'", "''")
                try { $liveExtra = Get-CimInstance Win32_Service -Filter "Name='$esc'" -ErrorAction Stop | Select-Object -First 1 } catch {}
                if (-not $liveExtra) {
                    try {
                        $gs = Get-Service -Name $s.Target -ErrorAction Stop | Select-Object -First 1
                        if ($gs) {
                            $liveExtra = [PSCustomObject]@{ Name = $gs.Name; DisplayName = $gs.DisplayName; StartMode = $gs.StartType.ToString(); State = $gs.Status.ToString() }
                        }
                    } catch {}
                }
                if ($liveExtra) {
                    if ($liveExtra.StartMode -eq 'Disabled') { $liveExtra = $null }
                    elseif ($s.PSObject.Properties['ServiceAction'] -and $s.ServiceAction -eq 'manual' -and $liveExtra.StartMode -notin @('Auto', 'Automatic')) {
                        $liveExtra = $null
                    }
                }
            }
            'task' {
                $liveNamePat = ConvertTo-LiveTargetPattern -Target $s.Target
                $wantPathPat = if ($s.Extra.PSObject.Properties['TaskPath'] -and $s.Extra.TaskPath) { ConvertTo-LiveTargetPattern -Target $s.Extra.TaskPath } else { '*' }
                $liveExtra = Get-ScheduledTask -TaskName $liveNamePat -ErrorAction SilentlyContinue | Where-Object {
                    $_.State -ne 'Disabled' -and $_.TaskPath -like $wantPathPat
                } | Select-Object -First 1
                if ($liveExtra) { $s.Target = $liveExtra.TaskName }
            }
            'startup' {
                $wantPath = if ($s.Extra.PSObject.Properties['Path']) { $s.Extra.Path } else { $null }
                $liveExtra = Get-LiveStartupEntries | Where-Object {
                    $_.Name -eq $s.Target -and (-not $wantPath -or $_.Path -eq $wantPath)
                } | Select-Object -First 1
            }
        }
        if ($liveExtra) {
            $s.Extra = $liveExtra
            $resolved += $s
        } else {
            Write-Host ("  [SKIP-STALE] {0}:{1} is no longer active on this PC since the snapshot was taken." -f $s.Type, $s.Target) -ForegroundColor DarkGray
        }
    }
    return @($resolved)
}

function Export-CleanYourPCPlan {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][array]$Selected
    )
    $lines = @(
        "# Generated offline by CleanYourPC",
        "# Preview: powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\cleanyourpc.ps1 -ProfilePath `"$Path`" -ApplyProfile -DryRun",
        "# Apply:   powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\cleanyourpc.ps1 -ProfilePath `"$Path`" -ApplyProfile",
        ""
    )
    foreach ($s in $Selected) {
        $liveTarget = ConvertTo-LiveTargetPattern -Target $s.Target
        $lines += ("{0}:{1}  # {2}" -f $s.Type, $liveTarget, $s.Name)
    }
    Write-Utf8NoBomFile -Path $Path -Content (($lines -join "`n") + "`n")
}

function ConvertTo-JsonArrayString {
    param(
        [AllowEmptyCollection()][array]$Items = @(),
        [int]$Depth = 4
    )
    if ($null -eq $Items -or $Items.Count -eq 0) { return '[]' }
    if ($Items.Count -eq 1) { return (ConvertTo-Json -InputObject @($Items) -Depth $Depth) }
    return ($Items | ConvertTo-Json -Depth $Depth)
}

function Invoke-CleanYourPCBackupAndApply {
    param(
        [Parameter(Mandatory = $true)][array]$Selected,
        [Parameter(Mandatory = $true)][array]$ProtectedRules,
        [Parameter(Mandatory = $true)][string]$RepoRoot,
        [Parameter(Mandatory = $true)][string]$Version,
        [Parameter(Mandatory = $true)][int]$OsBuild,
        [Parameter(Mandatory = $true)][bool]$IsAdmin,
        [Parameter(Mandatory = $true)][string]$ModeLabel,
        [string]$LogFile,
        [switch]$ApplyProfile,
        [switch]$CreateRestorePoint,
        [AllowNull()][array]$ProfileOutcomes = $null,
        [AllowNull()][array]$BlockedTargets = $null,
        [int]$SkippedAdminCount = 0
    )

    $Selected = Resolve-SnapshotSelectionsForApply -Selected $Selected
    if ($Selected.Count -eq 0) {
        Write-Host "No matching live items remain to apply. Nothing was modified." -ForegroundColor Yellow
        return [PSCustomObject]@{ Applied = 0; Failed = 0; BackupDir = $null; LogFile = $LogFile }
    }

    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    if (-not $LogFile) {
        $logsDir = Resolve-WritableDir -PreferredPath (Join-Path $RepoRoot 'logs') -FallbackLeaf 'logs'
        $LogFile = Get-UniquePath -BasePath (Join-Path $logsDir "cleanyourpc-$stamp") -Extension '.log'
        Write-CleanYourPCLog -Path $LogFile -Message ("=== CleanYourPC v{0} | Mode={1} | OSBuild={2} | Admin={3} ===" -f $Version, $ModeLabel, $OsBuild, $IsAdmin)
    }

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

    foreach ($s in $Selected) {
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
                            Path       = $act.Path
                            Name       = $act.Name
                            KeyExisted = if ($act.Previous.PSObject.Properties['KeyExisted']) { [bool]$act.Previous.KeyExisted } else { [bool]$act.Previous.HasValue }
                            HasValue   = $act.Previous.HasValue
                            Value      = $act.Previous.Value
                            Type       = $act.Previous.Type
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

    Write-Utf8NoBomFile -Path (Join-Path $backupDir 'services.json') -Content (ConvertTo-JsonArrayString -Items $svcBackup -Depth 4)
    Write-Utf8NoBomFile -Path (Join-Path $backupDir 'tasks.json') -Content (ConvertTo-JsonArrayString -Items $taskBackup -Depth 4)
    Write-Utf8NoBomFile -Path (Join-Path $backupDir 'startup.json') -Content (ConvertTo-JsonArrayString -Items $startupBackup -Depth 4)
    Write-Utf8NoBomFile -Path (Join-Path $backupDir 'appx.json') -Content (ConvertTo-JsonArrayString -Items $appxBackup -Depth 4)
    Write-Utf8NoBomFile -Path (Join-Path $backupDir 'registry.json') -Content (ConvertTo-JsonArrayString -Items $regBackup -Depth 4)
    Write-Utf8NoBomFile -Path (Join-Path $backupDir 'power.json') -Content (ConvertTo-JsonArrayString -Items $powerBackup -Depth 4)

    $manifest = [ordered]@{
        version    = $Version
        created_at = (Get-Date -Format 'o')
        os_build   = $OsBuild
        is_admin   = $IsAdmin
        count      = $Selected.Count
        items      = @($Selected | ForEach-Object { "$($_.Type):$($_.Target)" })
    }
    Write-Utf8NoBomFile -Path (Join-Path $backupDir 'manifest.json') -Content ($manifest | ConvertTo-Json -Depth 4)

    Write-Host ("[BACKUP] Snapshot saved to: {0}" -f $backupDir) -ForegroundColor Green
    Write-CleanYourPCLog -Path $LogFile -Message ("[BACKUP] Saved snapshot ({0} items) to backups\backup-{1}" -f $Selected.Count, $stamp)
    if ($null -ne $ProfileOutcomes) {
        foreach ($po in $ProfileOutcomes) {
            if ($po.Status -eq 'already_compliant' -or $po.Status -eq 'skipped') {
                Write-CleanYourPCLog -Path $LogFile -Message ("[SKIP] {0} ({1})" -f $po.PlanLine, $po.Reason)
            } elseif ($po.Status -eq 'not_found') {
                Write-CleanYourPCLog -Path $LogFile -Message ("[WARN] {0} ({1})" -f $po.PlanLine, $po.Reason)
            }
        }
    }
    if ($null -ne $BlockedTargets) {
        foreach ($blk in $BlockedTargets) {
            Write-CleanYourPCLog -Path $LogFile -Message ("[BLOCKED] {0}:{1} ({2})" -f $blk.Type, $blk.Target, $blk.Reason)
        }
    }

    if ($IsAdmin) {
        $wantRp = $CreateRestorePoint
        if (-not $ApplyProfile -and -not $wantRp) {
            $rpAns = (Read-HostTrimmed -Prompt "Also create a native Windows System Restore Point before applying? [y/N]").ToLower()
            if ($rpAns -eq 'y' -or $rpAns -eq 'yes') { $wantRp = $true }
        }
        if ($wantRp) {
            $rpResult = New-CleanYourPCRestorePoint -Description "CleanYourPC v$Version pre-change snapshot" -LogPath $LogFile
            if ($rpResult.Status -eq 'Created') {
                Write-Host "  [RESTORE-POINT] Windows System Restore Point created." -ForegroundColor Green
            } else {
                Write-Host ("  [RESTORE-POINT] Failed ({0}). JSON backup is still active." -f $rpResult.Message) -ForegroundColor Yellow
            }
        } else {
            Write-CleanYourPCLog -Path $LogFile -Message "[RESTORE-POINT] Skipped (not requested by user)."
        }
    } else {
        Write-CleanYourPCLog -Path $LogFile -Message "[RESTORE-POINT] Skipped (not running as Administrator)."
    }

    Write-Host ""
    Write-Host "[STEP 2/2] Applying selected changes (re-verifying protected guardrails)..." -ForegroundColor Cyan
    $applied = 0
    $failed  = 0

    foreach ($s in $Selected) {
        if ($s.Type -ne 'tweak') {
            $protReason = Test-IsProtected -Type $s.Type -TargetName $s.Target -ProtectedRules $ProtectedRules
            if ($protReason) {
                Write-Host ("  [BLOCKED] Refused to touch protected item {0}:{1} ({2})" -f $s.Type, $s.Target, $protReason) -ForegroundColor Red
                Write-CleanYourPCLog -Path $LogFile -Message ("[BLOCKED] {0}:{1} ({2})" -f $s.Type, $s.Target, $protReason)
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
                    Write-CleanYourPCLog -Path $LogFile -Message ("[OK] Removed appx:{0}" -f $s.Target)
                    $applied++
                }
                'service' {
                    $svcAction = if ($s.PSObject.Properties['ServiceAction'] -and $s.ServiceAction) { $s.ServiceAction } else { 'disable' }
                    if ($svcAction -eq 'manual') {
                        try {
                            Set-Service -Name $s.Target -StartupType Manual -ErrorAction Stop
                        } catch {
                            $null = sc.exe config "$($s.Target)" start= demand 2>&1
                            if ($LASTEXITCODE -ne 0) {
                                Set-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Services\$($s.Target)" -Name Start -Value 3 -ErrorAction Stop
                            }
                        }
                        Write-Host ("  [OK] Set Service to Manual (on-demand): {0}" -f $s.Target) -ForegroundColor Green
                        Write-CleanYourPCLog -Path $LogFile -Message ("[OK] Set service:{0} -> Manual" -f $s.Target)
                    } else {
                        if ($s.Extra.State -eq 'Running') {
                            Stop-Service -Name $s.Target -Force -ErrorAction SilentlyContinue
                        }
                        try {
                            Set-Service -Name $s.Target -StartupType Disabled -ErrorAction Stop
                        } catch {
                            $null = sc.exe config "$($s.Target)" start= disabled 2>&1
                            if ($LASTEXITCODE -ne 0) {
                                Set-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Services\$($s.Target)" -Name Start -Value 4 -ErrorAction Stop
                            }
                        }
                        Write-Host ("  [OK] Disabled Service: {0}" -f $s.Target) -ForegroundColor Green
                        Write-CleanYourPCLog -Path $LogFile -Message ("[OK] Disabled service:{0}" -f $s.Target)
                    }
                    $applied++
                }
                'task' {
                    if ($s.Extra.State.ToString() -eq 'Running') {
                        Stop-ScheduledTask -TaskName $s.Extra.TaskName -TaskPath $s.Extra.TaskPath -ErrorAction SilentlyContinue
                    }
                    Disable-ScheduledTask -TaskName $s.Extra.TaskName -TaskPath $s.Extra.TaskPath -ErrorAction Stop | Out-Null
                    Write-Host ("  [OK] Disabled Task: {0}{1}" -f $s.Extra.TaskPath, $s.Extra.TaskName) -ForegroundColor Green
                    Write-CleanYourPCLog -Path $LogFile -Message ("[OK] Disabled task:{0}{1}" -f $s.Extra.TaskPath, $s.Extra.TaskName)
                    $applied++
                }
                'startup' {
                    Remove-ItemProperty -Path $s.Extra.Path -Name $s.Extra.Name -ErrorAction Stop
                    Write-Host ("  [OK] Removed Startup Entry: {0}" -f $s.Target) -ForegroundColor Green
                    Write-CleanYourPCLog -Path $LogFile -Message ("[OK] Removed startup:{0}" -f $s.Target)
                    $applied++
                }
                'tweak' {
                    if ($s.Extra.Kind -eq 'registry') {
                        foreach ($act in $s.Extra.Actions) {
                            if (-not (Test-Path $act.Path)) { New-Item -Path $act.Path -Force -ErrorAction Stop | Out-Null }
                            if ($act.Name -eq '(Default)') {
                                Set-ItemProperty -Path $act.Path -Name '(Default)' -Value $act.NewValue -ErrorAction Stop
                            } else {
                                New-ItemProperty -Path $act.Path -Name $act.Name -Value $act.NewValue -PropertyType $act.Type -Force -ErrorAction Stop | Out-Null
                            }
                        }
                        Write-Host ("  [OK] Applied Tweak: {0}" -f $s.Name) -ForegroundColor Green
                        Write-CleanYourPCLog -Path $LogFile -Message ("[OK] Applied tweak:{0}" -f $s.Target)
                        $applied++
                    } elseif ($s.Extra.Kind -eq 'power_ac') {
                        $pcOut = powercfg /setacvalueindex $s.Extra.SchemeGuid $s.Extra.Subgroup $s.Extra.Setting $s.Extra.NewACValue 2>&1
                        if ($LASTEXITCODE -ne 0) { throw "powercfg /setacvalueindex failed ($LASTEXITCODE): $pcOut" }
                        $actOut = powercfg /setactive $s.Extra.SchemeGuid 2>&1
                        if ($LASTEXITCODE -ne 0) { throw "powercfg /setactive failed ($LASTEXITCODE): $actOut" }
                        Write-Host ("  [OK] Applied AC Power Fix: {0} ({1} -> {2})" -f $s.Name, $s.Extra.PreviousACValue, $s.Extra.NewACValue) -ForegroundColor Green
                        Write-CleanYourPCLog -Path $LogFile -Message ("[OK] Applied tweak:{0} (AC {1} -> {2})" -f $s.Target, $s.Extra.PreviousACValue, $s.Extra.NewACValue)
                        $applied++
                    }
                }
            }
        } catch {
            Write-Host ("  [WARN] Failed {0}:{1} — {2}" -f $s.Type, $s.Target, $_.Exception.Message) -ForegroundColor Yellow
            Write-CleanYourPCLog -Path $LogFile -Message ("[WARN] Failed {0}:{1} - {2}" -f $s.Type, $s.Target, $_.Exception.Message)
            $failed++
        }
    }

    if ($null -ne $ProfileOutcomes) {
        $compliantCnt = @($ProfileOutcomes | Where-Object { $_.Status -eq 'already_compliant' }).Count
        $skippedCnt   = @($ProfileOutcomes | Where-Object { $_.Status -eq 'skipped' }).Count + $SkippedAdminCount
        $notFoundCnt  = @($ProfileOutcomes | Where-Object { $_.Status -eq 'not_found' }).Count
        $blockedCnt   = @($ProfileOutcomes | Where-Object { $_.Status -eq 'blocked' }).Count
        $plannedCnt   = $ProfileOutcomes.Count
        $sumLine = "=== Complete | Planned={0} | Applied={1} | Compliant={2} | Skipped={3} | NotFound={4} | Blocked={5} | Failed={6} ===" -f $plannedCnt, $applied, $compliantCnt, $skippedCnt, $notFoundCnt, $blockedCnt, $failed
        Write-CleanYourPCLog -Path $LogFile -Message $sumLine
        Write-Host ""
        Write-Host ("Done! Planned: {0} | Applied: {1} | Already Compliant: {2} | Skipped: {3} | Not Found: {4} | Blocked: {5} | Failed: {6}" -f $plannedCnt, $applied, $compliantCnt, $skippedCnt, $notFoundCnt, $blockedCnt, $failed) -ForegroundColor Cyan
    } else {
        Write-CleanYourPCLog -Path $LogFile -Message ("=== Complete | Applied={0} | Failed={1} ===" -f $applied, $failed)
        Write-Host ""
        Write-Host ("Done! Applied: {0} | Failed: {1}" -f $applied, $failed) -ForegroundColor Cyan
    }
    Write-Host ("Session log (sanitized, safe to share for debugging): {0}" -f $LogFile) -ForegroundColor DarkGray
    Write-Host ("To undo everything anytime, run: .\tools\restore.ps1 -BackupDir `"{0}`"" -f $backupDir) -ForegroundColor DarkGray

    return [PSCustomObject]@{
        Applied   = $applied
        Failed    = $failed
        BackupDir = $backupDir
        LogFile   = $LogFile
    }
}
