<#
.SYNOPSIS
  Idempotently creates or repairs directory junctions from a mapping spec.
.DESCRIPTION
  Spec shape:
    {
      "targetRoot": "D:\\APP\\Programming\\Core",
      "layout": "lang",            // "lang" (default) or "flat"
      "language": "js",            // used when layout = lang
      "mappings": [
        { "c": "%LOCALAPPDATA%\\vite-plus", "target": "vite-plus" }
      ]
    }

  Behaviour per mapping:
    - target missing      -> create directory
    - link missing        -> create junction
    - link is junction    -> validate target, skip if correct
    - link is real dir    -> migrate with robocopy /MOVE, then replace with junction
    - link is a file      -> warn, do not touch
    - link under system   -> refuse, do not touch

  Protected roots:
    The Windows tree (%SystemRoot%) is always refused. The application roots
    %ProgramFiles%, %ProgramFiles(x86)% and %ProgramData% are refused by default;
    pass -AllowProtectedRoots to manage application subdirectories under them
    (for example C:\Program Files\Go). Even then:
      - the protected root itself is never replaced,
      - any create/migrate action requires an elevated shell.

  Deleting a junction never uses -Recurse (PowerShell 5.1 can follow the link and
  delete the target contents — see references/environment/junction.md).
.PARAMETER MappingsFile
  Path to the spec JSON.
.PARAMETER MappingsJson
  Spec JSON as a string (alternative to -MappingsFile).
.PARAMETER DryRun
  Report intended actions without changing anything. Migration size is estimated
  by listing entries, not by copying.
.PARAMETER AllowProtectedRoots
  Permit mappings for application subdirectories under %ProgramFiles%,
  %ProgramFiles(x86)% and %ProgramData%. The protected root itself stays refused,
  %SystemRoot% stays refused, and an elevated shell is required for any
  create/migrate action under these roots.
#>
[CmdletBinding()]
param(
    [string]$MappingsFile,
    [string]$MappingsJson,
    [switch]$DryRun,
    [switch]$AllowProtectedRoots
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

function Write-Note([string]$msg) {
    [Console]::Error.WriteLine("[apply-junctions] $msg")
}

function Get-DirStats([string]$Path) {
    $files = @(Get-ChildItem -LiteralPath $Path -Recurse -File -Force -ErrorAction SilentlyContinue)
    $bytes = ($files | Measure-Object -Property Length -Sum).Sum
    if (-not $bytes) { $bytes = 0 }
    return [ordered]@{ files = $files.Count; bytes = $bytes }
}

# ---- load spec -----------------------------------------------------------
if ($MappingsFile) {
    if (-not (Test-Path -LiteralPath $MappingsFile)) { throw "Spec not found: $MappingsFile" }
    $spec = Get-Content -LiteralPath $MappingsFile -Raw | ConvertFrom-Json
} elseif ($MappingsJson) {
    $spec = $MappingsJson | ConvertFrom-Json
} else {
    throw "Provide -MappingsFile or -MappingsJson."
}

if (-not $spec.targetRoot)            { throw "Spec is missing targetRoot." }
if (-not $spec.mappings)              { throw "Spec is missing mappings." }
if (@($spec.mappings).Count -eq 0)    { throw "Spec mappings is empty." }

$layout   = if ($spec.layout) { [string]$spec.layout } else { 'lang' }
$language = if ($spec.language) { [string]$spec.language } else { '' }

$targetBase = [string]$spec.targetRoot
if ($layout -ne 'flat' -and $language) {
    $targetBase = Join-Path $targetBase $language
}
Write-Note "target base: $targetBase"
if ($AllowProtectedRoots) { Write-Note "protected app roots allowed (elevated shell still required for writes)" }

if (-not (Test-Path -LiteralPath $targetBase)) {
    if ($DryRun) {
        Write-Note "would create target base $targetBase"
    } else {
        New-Item -ItemType Directory -Path $targetBase -Force | Out-Null
    }
}

# ---- guards --------------------------------------------------------------
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

# Always forbidden, regardless of -AllowProtectedRoots: the whole Windows tree.
$hardForbidden = @()
if ($env:SystemRoot) { $hardForbidden += $env:SystemRoot.TrimEnd('\') }

# Application roots: refused by default; subdirectories can be managed with
# -AllowProtectedRoots from an elevated shell. The roots themselves stay refused.
$softForbidden = @()
foreach ($f in @($env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:ProgramData)) {
    if ($f) { $softForbidden += $f.TrimEnd('\') }
}

function Get-RootMatch([string[]]$Roots, [string]$Path) {
    foreach ($f in $Roots) {
        if ($Path -like ($f + '\*')) { return @{ root = $f; isRoot = $false } }
        if ($Path -ieq $f)           { return @{ root = $f; isRoot = $true } }
    }
    return $null
}

$results = @()

foreach ($m in $spec.mappings) {
    $rawLink = [string]$m.c
    $linkPath = [Environment]::ExpandEnvironmentVariables($rawLink)
    $targetPath = Join-Path $targetBase ([string]$m.target)

    $r = [ordered]@{
        c             = $rawLink
        link          = $linkPath
        target        = $targetPath
        protectedRoot = $null
        action        = $null
        detail        = $null
        ok            = $false
        migratedFiles = $null
        migratedBytes = $null
    }

    $hard = Get-RootMatch -Roots $hardForbidden -Path $linkPath
    if ($hard) {
        $r.action = 'refused'
        $r.detail = "link path is under the always-forbidden system root: $($hard.root)"
        $results += $r
        continue
    }

    $soft = Get-RootMatch -Roots $softForbidden -Path $linkPath
    if ($soft) {
        if ($soft.isRoot) {
            $r.action = 'refused'
            $r.detail = "refusing to replace the protected root itself: $($soft.root)"
            $results += $r
            continue
        }
        if (-not $AllowProtectedRoots) {
            $r.action = 'refused'
            $r.detail = "link path is under a protected app root ($($soft.root)); rerun with -AllowProtectedRoots to permit app subdirectories"
            $results += $r
            continue
        }
        $r.protectedRoot = $soft.root
    }

    if ($linkPath.TrimEnd('\') -ieq $targetPath.TrimEnd('\')) {
        $r.action = 'refused'
        $r.detail = 'link and target are identical'
        $results += $r
        continue
    }

    $item = Get-Item -LiteralPath $linkPath -Force -ErrorAction SilentlyContinue

    # Under a protected app root, any actual write needs elevation. Check this
    # before touching anything, so a non-elevated run fails with a clear reason.
    if ($soft -and -not $DryRun) {
        $needsWrite = $true
        if ($item -and $item.LinkType -eq 'Junction') {
            $cur = ($item.Target | Select-Object -First 1)
            if ($cur -and ($cur.TrimEnd('\') -ieq $targetPath.TrimEnd('\'))) { $needsWrite = $false }
        }
        if ($needsWrite -and -not $isAdmin) {
            $r.action = 'refused'
            $r.detail = "admin rights required to create/migrate under $($soft.root); run from an elevated shell"
            $results += $r
            continue
        }
    }

    if (-not $item) {
        $r.action = 'created'
        if ($DryRun) {
            $r.detail = 'dry-run: would create target + junction'
        } else {
            if (-not (Test-Path -LiteralPath $targetPath)) {
                New-Item -ItemType Directory -Path $targetPath -Force | Out-Null
            }
            New-Item -ItemType Junction -Path $linkPath -Target $targetPath | Out-Null
            $r.detail = 'created junction'
        }
        $r.ok = $true
        $results += $r
        continue
    }

    if ($item.LinkType -eq 'Junction') {
        $cur = ($item.Target | Select-Object -First 1)
        if ($cur -and ($cur.TrimEnd('\') -ieq $targetPath.TrimEnd('\'))) {
            $r.action = 'ok'
            $r.detail = 'junction already correct'
            $r.ok = $true
        } else {
            $r.action = 'warn'
            $r.detail = "junction points to '$cur' instead of '$targetPath' (not changed)"
        }
        $results += $r
        continue
    }

    if (-not $item.PSIsContainer) {
        $r.action = 'warn'
        $r.detail = 'path exists and is a file (not changed)'
        $results += $r
        continue
    }

    # real directory
    $childCount = @(Get-ChildItem -LiteralPath $linkPath -Force -ErrorAction SilentlyContinue).Count
    if ($childCount -eq 0) {
        $r.action = 'created'
        if ($DryRun) {
            $r.detail = 'dry-run: empty real dir would be replaced by junction'
        } else {
            Remove-Item -LiteralPath $linkPath -Force
            if (-not (Test-Path -LiteralPath $targetPath)) {
                New-Item -ItemType Directory -Path $targetPath -Force | Out-Null
            }
            New-Item -ItemType Junction -Path $linkPath -Target $targetPath | Out-Null
            $r.detail = 'empty real dir replaced by junction'
        }
        $r.ok = $true
        $results += $r
        continue
    }

    # non-empty real directory -> migrate
    $stats = Get-DirStats -Path $linkPath
    $r.migratedFiles = $stats.files
    $r.migratedBytes = $stats.bytes
    $r.action = 'migrated'

    if ($DryRun) {
        $r.detail = "dry-run: would move $($stats.files) files ($([math]::Round($stats.bytes/1MB,1)) MB) then create junction"
        $r.ok = $true
        $results += $r
        continue
    }

    Write-Note "migrating $linkPath -> $targetPath ($($stats.files) files)"
    if (-not (Test-Path -LiteralPath $targetPath)) {
        New-Item -ItemType Directory -Path $targetPath -Force | Out-Null
    }

    & robocopy $linkPath $targetPath /E /MOVE /NFL /NDL /NJH /NJS /R:2 /W:2 | Out-Null
    $rc = $LASTEXITCODE
    if ($rc -ge 8) {
        $r.ok = $false
        $r.detail = "robocopy failed with exit code $rc; left both paths in place"
        $results += $r
        continue
    }

    if (Test-Path -LiteralPath $linkPath) {
        try {
            Remove-Item -LiteralPath $linkPath -Force
        } catch {
            $r.ok = $false
            $r.detail = "source dir could not be removed: $($_.Exception.Message)"
            $results += $r
            continue
        }
    }

    New-Item -ItemType Junction -Path $linkPath -Target $targetPath | Out-Null
    $r.ok = $true
    $r.detail = 'migrated and linked'
    $results += $r
}

$summary = [ordered]@{
    dryRun              = [bool]$DryRun
    allowProtectedRoots = [bool]$AllowProtectedRoots
    elevated            = $isAdmin
    targetBase          = $targetBase
    total               = $results.Count
    ok                  = @($results | Where-Object { $_.ok }).Count
    failed              = @($results | Where-Object { -not $_.ok }).Count
    actions             = $results
}

$summary | ConvertTo-Json -Depth 8

if (@($results | Where-Object { -not $_.ok }).Count -gt 0) { exit 1 }
