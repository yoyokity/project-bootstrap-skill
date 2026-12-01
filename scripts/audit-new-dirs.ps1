<#
.SYNOPSIS
  Compares before/after snapshots and surfaces directories that were written to C:.
.DESCRIPTION
  Reads snapshot-before.json and snapshot-after.json, finds entries that did not
  exist before, and classifies them:
    - junction   : already redirected (check target if -ExpectedTargetRoot given)
    - realDir    : written to the original location — needs migration
    - unknown    : same name but different link type / restored

  Exit code 1 when any unmapped real directory is found.
.PARAMETER BeforeFile
  Default: %LOCALAPPDATA%\project-bootstrap\cache\snapshot-before.json
.PARAMETER AfterFile
  Default: %LOCALAPPDATA%\project-bootstrap\cache\snapshot-after.json
.PARAMETER ExpectedTargetRoot
  Optional. Flags junctions whose target is not under this root.
.PARAMETER Ignore
  Names to ignore (case-insensitive). Default covers OS noise.
#>
[CmdletBinding()]
param(
    [string]$BeforeFile,
    [string]$AfterFile,
    [string]$ExpectedTargetRoot,
    [string[]]$Ignore
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

function Write-Note([string]$msg) {
    [Console]::Error.WriteLine("[audit-new-dirs] $msg")
}

$cacheDir = Join-Path $env:LOCALAPPDATA 'project-bootstrap\cache'
if (-not $BeforeFile) { $BeforeFile = Join-Path $cacheDir 'snapshot-before.json' }
if (-not $AfterFile)  { $AfterFile  = Join-Path $cacheDir 'snapshot-after.json' }

if (-not (Test-Path -LiteralPath $BeforeFile)) { throw "Before snapshot not found: $BeforeFile (run snapshot-dirs.ps1 -Label before)" }
if (-not (Test-Path -LiteralPath $AfterFile))  { throw "After snapshot not found: $AfterFile (run snapshot-dirs.ps1 -Label after)" }

if (-not $Ignore -or $Ignore.Count -eq 0) {
    $Ignore = @('Temp', 'Microsoft', 'Packages', 'CrashDumps', 'D3DSCache',
                'ConnectedDevicesPlatform', 'ElevatedDiagnostics', 'PlaceholderTileLogoFolder')
}

$before = Get-Content -LiteralPath $BeforeFile -Raw | ConvertFrom-Json
$after  = Get-Content -LiteralPath $AfterFile -Raw | ConvertFrom-Json

$beforeSet = @{}
foreach ($e in $before.entries) { $beforeSet[$e.fullName.ToLowerInvariant()] = $e }

$newJunctions = @()
$newRealDirs  = @()
$wrongTargets = @()
$ignored      = @()

foreach ($e in $after.entries) {
    $key = $e.fullName.ToLowerInvariant()
    if ($beforeSet.ContainsKey($key)) { continue }

    if ($Ignore -contains $e.name) {
        $ignored += $e
        continue
    }

    if ($e.linkType -eq 'Junction') {
        $newJunctions += $e
        if ($ExpectedTargetRoot -and $e.target) {
            $norm = ([string]$e.target).TrimEnd('\').ToLowerInvariant()
            $rootNorm = ([string]$ExpectedTargetRoot).TrimEnd('\').ToLowerInvariant()
            if (-not $norm.StartsWith($rootNorm)) {
                $wrongTargets += $e
            }
        }
    } elseif (-not $e.linkType) {
        $newRealDirs += $e
    } else {
        # symlink or other link type created during install
        $newJunctions += $e
    }
}

$report = [ordered]@{
    beforeFile      = $BeforeFile
    afterFile       = $AfterFile
    expectedRoot    = $ExpectedTargetRoot
    newJunctionCount = $newJunctions.Count
    newRealDirCount  = $newRealDirs.Count
    wrongTargetCount = $wrongTargets.Count
    ignoredCount     = $ignored.Count
    newJunctions     = $newJunctions
    newRealDirs      = $newRealDirs
    wrongTargets     = $wrongTargets
    ignored          = $ignored
}

$report | ConvertTo-Json -Depth 8
Write-Note "new junctions=$($newJunctions.Count) newRealDirs=$($newRealDirs.Count) wrongTargets=$($wrongTargets.Count)"

if ($newRealDirs.Count -gt 0 -or $wrongTargets.Count -gt 0) { exit 1 }
