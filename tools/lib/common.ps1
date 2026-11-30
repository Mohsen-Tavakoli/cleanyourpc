<#
.SYNOPSIS
    CleanYourPC shared PowerShell 5.1 library — version, paths, logging, JSON, power, and catalog helpers.
.DESCRIPTION
    Dot-sourced by all tools\*.ps1 entrypoints to eliminate duplicated helpers while keeping
    100% offline USB-stick compatibility (stock Windows 10 & 11 PowerShell 5.1, zero modules).
#>

$script:CleanYourPCLibRoot  = $PSScriptRoot
$script:CleanYourPCRepoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)

function Get-CleanYourPCRepoRoot {
    return $script:CleanYourPCRepoRoot
}

function Get-CleanYourPCVersion {
    $versionFile = Join-Path $script:CleanYourPCRepoRoot 'VERSION'
    if (Test-Path $versionFile) {
        return (Get-Content $versionFile -Raw).Trim()
    }
    return '0.6.0'
}

function Test-IsAdministrator {
    return ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator
    )
}

function Resolve-WritableDir {
    param(
        [Parameter(Mandatory = $true)][string]$PreferredPath,
        [Parameter(Mandatory = $true)][string]$FallbackLeaf,
        [switch]$Quiet
    )
    try {
        New-Item -ItemType Directory -Path $PreferredPath -Force -ErrorAction Stop | Out-Null
        $probe = Join-Path $PreferredPath (".write-test-{0}" -f $PID)
        [System.IO.File]::WriteAllText($probe, '')
        Remove-Item -LiteralPath $probe -Force -ErrorAction SilentlyContinue
        return $PreferredPath
    } catch {
        $fallback = Join-Path (Join-Path $env:LOCALAPPDATA 'CleanYourPC') $FallbackLeaf
        New-Item -ItemType Directory -Path $fallback -Force -ErrorAction SilentlyContinue | Out-Null
        if (-not $Quiet) {
            Write-Host ("  [INFO] Folder '{0}' is read-only; using '{1}' instead." -f $PreferredPath, $fallback) -ForegroundColor DarkGray
        }
        return $fallback
    }
}

function Get-UniquePath {
    param(
        [Parameter(Mandatory = $true)][string]$BasePath,
        [string]$Extension = ''
    )
    $candidate = "$BasePath$Extension"
    $n = 2
    while (Test-Path $candidate) {
        $candidate = "${BasePath}-${n}${Extension}"
        $n++
    }
    return $candidate
}

function Protect-SanitizedText {
    param([string]$Text)
    if ($null -eq $Text) { return '' }
    $safe = $Text
    if ($env:USERPROFILE)  { $safe = $safe.Replace($env:USERPROFILE, '<USERPROFILE>') }
    if ($env:USERNAME)     { $safe = $safe -ireplace [regex]::Escape($env:USERNAME), '<USER>' }
    if ($env:COMPUTERNAME) { $safe = $safe -ireplace [regex]::Escape($env:COMPUTERNAME), '<PC>' }
    return $safe
}

function Write-CleanYourPCLog {
    param(
        [string]$Path,
        [string]$Message
    )
    if (-not $Path) { return }
    $safe = Protect-SanitizedText -Text $Message
    $line = "[{0}] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $safe
    Add-Content -Path $Path -Value $line -Encoding utf8 -ErrorAction SilentlyContinue
}

function Write-Utf8NoBomFile {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Content
    )
    $parent = Split-Path -Parent $Path
    if ($parent -and -not (Test-Path $parent)) {
        New-Item -ItemType Directory -Path $parent -Force | Out-Null
    }
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($Path, $Content, $utf8NoBom)
}

function Read-JsonArray {
    param([string]$FilePath)
    if (-not (Test-Path $FilePath)) { return @() }
    $raw = Get-Content $FilePath -Raw -Encoding UTF8
    if (-not $raw -or $raw.Trim() -in @('[]', 'null', '')) { return @() }
    return @($raw | ConvertFrom-Json)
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

function Get-ActivePowerPlan {
    $activeLine = powercfg /getactivescheme 2>$null
    if ($activeLine -match '([0-9a-fA-F-]{36})') {
        $guid = $matches[1]
        $name = ($activeLine -replace '.*\((.+)\).*', '$1').Trim()
        return [PSCustomObject]@{ Guid = $guid; Name = $name }
    }
    return $null
}

function Get-PowerAcIndex {
    param([string]$SchemeGuid, [string]$Subgroup, [string]$Setting)
    $out = (powercfg /query $SchemeGuid $Subgroup $Setting 2>$null) -join "`n"
    if ($out -match 'Current AC Power Setting Index:\s*0x([0-9a-fA-F]+)') {
        return [Convert]::ToInt32($matches[1], 16)
    }
    return $null
}

function Get-PowerDcIndex {
    param([string]$SchemeGuid, [string]$Subgroup, [string]$Setting)
    $out = (powercfg /query $SchemeGuid $Subgroup $Setting 2>$null) -join "`n"
    if ($out -match 'Current DC Power Setting Index:\s*0x([0-9a-fA-F]+)') {
        return [Convert]::ToInt32($matches[1], 16)
    }
    return $null
}

# ------------------------------------------------------------------------------
# Catalog, Protected Guardrails & Examples Consensus Loaders
# ------------------------------------------------------------------------------
function Load-ProtectedRules {
    param([string]$CatalogDir = (Join-Path $script:CleanYourPCRepoRoot 'catalog'))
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
    param([string]$CatalogDir = (Join-Path $script:CleanYourPCRepoRoot 'catalog'))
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
    param([string]$CatalogDir = (Join-Path $script:CleanYourPCRepoRoot 'catalog'))
    $path = Join-Path $CatalogDir 'tweaks.json'
    if (-not (Test-Path $path)) { return @() }
    $doc = Get-Content $path -Raw -Encoding UTF8 | ConvertFrom-Json
    return @($doc.tweaks)
}

function Load-ExamplesConsensus {
    param([string]$ExamplesDir = (Join-Path $script:CleanYourPCRepoRoot 'examples'))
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
