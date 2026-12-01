<#
.SYNOPSIS
  Snapshots the top level of user directories so installs can be audited afterwards.
.DESCRIPTION
  Records name, full path, link type, junction target, and last-write time for each
  direct child of the watched roots. Junctions are recorded with their type so the
  audit can distinguish "real directory written to C:" from "junction pointing at D:".

  Output: %LOCALAPPDATA%\project-bootstrap\cache\snapshot-<label>.json
.PARAMETER Label
  before | after
.PARAMETER Roots
  Directories to snapshot. Defaults to LOCALAPPDATA, APPDATA, USERPROFILE.
.PARAMETER OutDir
  Defaults to %LOCALAPPDATA%\project-bootstrap\cache
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('before', 'after')]
    [string]$Label,

    [string[]]$Roots,

    [string]$OutDir
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

function Write-Note([string]$msg) {
    [Console]::Error.WriteLine("[snapshot-dirs] $msg")
}

if (-not $Roots -or $Roots.Count -eq 0) {
    $Roots = @($env:LOCALAPPDATA, $env:APPDATA, $env:USERPROFILE)
}
if (-not $OutDir) {
    $OutDir = Join-Path $env:LOCALAPPDATA 'project-bootstrap\cache'
}
if (-not (Test-Path -LiteralPath $OutDir)) {
    New-Item -ItemType Directory -Path $OutDir -Force | Out-Null
}

$entries = @()

foreach ($root in $Roots) {
    if (-not (Test-Path -LiteralPath $root)) { continue }
    Write-Note "scanning $root"
    $children = Get-ChildItem -LiteralPath $root -Directory -Force -ErrorAction SilentlyContinue
    foreach ($child in $children) {
        $linkType = $null
        $target = $null
        if ($child.LinkType) { $linkType = [string]$child.LinkType }
        if ($child.Target)  { $target = ($child.Target -join ';') }

        $entries += [ordered]@{
            root      = $root
            name      = $child.Name
            fullName  = $child.FullName
            linkType  = $linkType
            target    = $target
            lastWrite = $child.LastWriteTime.ToString('o')
        }
    }
}

$snapshot = [ordered]@{
    label       = $Label
    generatedAt = (Get-Date).ToString('o')
    roots       = @($Roots)
    entryCount  = $entries.Count
    junctions   = @($entries | Where-Object { $_.linkType -eq 'Junction' }).Count
    realDirs    = @($entries | Where-Object { -not $_.linkType }).Count
    entries     = $entries
}

$outFile = Join-Path $OutDir ("snapshot-$Label.json")
$snapshot | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $outFile -Encoding UTF8

Write-Note "entries=$($entries.Count) junctions=$($snapshot.junctions) realDirs=$($snapshot.realDirs)"
Write-Note "written: $outFile"

[ordered]@{
    label      = $Label
    outFile    = $outFile
    entryCount = $entries.Count
    junctions  = $snapshot.junctions
    realDirs   = $snapshot.realDirs
} | ConvertTo-Json -Depth 4
