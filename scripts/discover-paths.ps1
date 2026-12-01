<#
.SYNOPSIS
  Fetches official sources that describe where a toolchain writes files.
.DESCRIPTION
  Reads assets/path-sources.json, fetches every probe URL for the selected tools,
  saves the raw responses under %LOCALAPPDATA%\project-bootstrap\cache\discovery,
  and prints a JSON index. Parsing/extraction is the model's job — this script only
  collects evidence.

  Proxy resolution order: -Proxy parameter > config.json network.proxy > environment.
.PARAMETER Tools
  Tool keys from path-sources.json, e.g. vite-plus,node-ecosystem
.PARAMETER All
  Fetch every tool in the registry.
.PARAMETER Proxy
  Explicit proxy URL, e.g. http://127.0.0.1:7890
.PARAMETER RegistryPath
  Defaults to ../assets/path-sources.json relative to this script.
.PARAMETER OutDir
  Defaults to %LOCALAPPDATA%\project-bootstrap\cache\discovery
.PARAMETER TimeoutSec
  Per-request timeout. Default 30.
#>
[CmdletBinding()]
param(
    [string[]]$Tools,
    [switch]$All,
    [string]$Proxy,
    [string]$RegistryPath,
    [string]$OutDir,
    [int]$TimeoutSec = 30
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

function Write-Note([string]$msg) {
    [Console]::Error.WriteLine("[discover-paths] $msg")
}

function ConvertTo-Slug([string]$Url) {
    $u = $Url.TrimEnd('/')
    $seg = ($u -split '/')[-1]
    if ([string]::IsNullOrWhiteSpace($seg)) { $seg = 'index' }
    $seg = $seg -replace '[^A-Za-z0-9._-]', '_'
    if ($seg.Length -gt 80) { $seg = $seg.Substring(0, 80) }
    return $seg
}

if (-not $RegistryPath) {
    $RegistryPath = Join-Path $PSScriptRoot '..\assets\path-sources.json'
}
if (-not (Test-Path -LiteralPath $RegistryPath)) {
    throw "Registry not found: $RegistryPath"
}

if (-not $OutDir) {
    $OutDir = Join-Path $env:LOCALAPPDATA 'project-bootstrap\cache\discovery'
}
if (-not (Test-Path -LiteralPath $OutDir)) {
    New-Item -ItemType Directory -Path $OutDir -Force | Out-Null
}

# Resolve proxy from config when not passed explicitly
if (-not $Proxy) {
    $configPath = Join-Path $env:APPDATA 'project-bootstrap\config.json'
    if (Test-Path -LiteralPath $configPath) {
        try {
            $cfg = Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json
            if ($cfg.network -and $cfg.network.proxy) { $Proxy = [string]$cfg.network.proxy }
        } catch {
            Write-Note "could not parse config.json: $($_.Exception.Message)"
        }
    }
}
if ($Proxy) { Write-Note "using proxy $Proxy" }

# TLS 1.2 is required by most vendor hosts; older PowerShell 5.1 defaults may fail.
try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
} catch { }

$registry = Get-Content -LiteralPath $RegistryPath -Raw | ConvertFrom-Json
$available = @($registry.tools.PSObject.Properties.Name)

if ($All) {
    $selected = $available
} elseif ($Tools -and $Tools.Count -gt 0) {
    $selected = @()
    foreach ($t in ($Tools -split ',')) {
        $name = $t.Trim()
        if ([string]::IsNullOrWhiteSpace($name)) { continue }
        if ($available -notcontains $name) {
            throw "Unknown tool '$name'. Available: $($available -join ', ')"
        }
        $selected += $name
    }
} else {
    throw "Specify -Tools <csv> or -All. Available: $($available -join ', ')"
}

$index = [ordered]@{
    generatedAt = (Get-Date).ToString('o')
    registry    = (Resolve-Path -LiteralPath $RegistryPath).Path
    proxy       = $Proxy
    outDir      = $OutDir
    tools       = @()
}

foreach ($toolName in $selected) {
    $tool = $registry.tools.$toolName
    Write-Note "fetching $toolName ($($tool.displayName))"

    $toolDir = Join-Path $OutDir $toolName
    if (-not (Test-Path -LiteralPath $toolDir)) {
        New-Item -ItemType Directory -Path $toolDir -Force | Out-Null
    }

    $probeResults = @()
    foreach ($probe in $tool.probe) {
        $url = [string]$probe.url
        $ext = 'txt'
        if ($url -match '\.ps1(\?|$)') { $ext = 'ps1' }
        elseif ($url -match '\.json(\?|$)') { $ext = 'json' }

        $fileName = ConvertTo-Slug -Url $url
        if (-not $fileName.ToLowerInvariant().EndsWith('.' + $ext)) {
            $fileName = $fileName + '.' + $ext
        }
        $savedTo = Join-Path $toolDir $fileName

        $entry = [ordered]@{
            url      = $url
            extract  = [string]$probe.extract
            hint     = [string]$probe.hint
            status   = $null
            bytes    = $null
            savedTo  = $null
            error    = $null
        }

        $params = @{
            Uri             = $url
            UseBasicParsing = $true
            TimeoutSec      = $TimeoutSec
            UserAgent       = 'project-bootstrap/1.0'
            ErrorAction     = 'Stop'
        }
        if ($Proxy) { $params['Proxy'] = $Proxy }

        try {
            $resp = Invoke-WebRequest @params
            $content = [string]$resp.Content
            Set-Content -LiteralPath $savedTo -Value $content -Encoding UTF8
            $entry.status  = [int]$resp.StatusCode
            $entry.bytes   = (Get-Item -LiteralPath $savedTo).Length
            $entry.savedTo = $savedTo
            Write-Note "  OK  $url -> $fileName"
        } catch {
            $ex = $_.Exception
            $status = $null
            try { if ($ex.Response) { $status = [int]$ex.Response.StatusCode } } catch { }
            $entry.status = $status
            $entry.error  = $ex.Message
            Write-Note "  ERR $url : $($ex.Message)"
        }

        $probeResults += $entry
    }

    $index.tools += [ordered]@{
        tool   = $toolName
        probes = $probeResults
    }
}

$indexFile = Join-Path $OutDir ('index-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.json')
$index | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $indexFile -Encoding UTF8
Write-Note "index written to $indexFile"

$index | ConvertTo-Json -Depth 8
