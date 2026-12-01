<#
.SYNOPSIS
  Runs the real verification scripts of a scaffolded project.
.DESCRIPTION
  Detects the package manager from lockfiles, then runs whichever of these npm
  scripts exist, in order: typecheck, type-check, lint, test, build.

  Every command runs through cmd.exe /c so Windows .cmd shims resolve correctly and
  exit codes are captured. Output is tailed to keep the JSON readable.

  Exit code: 0 if all present checks pass, 1 if any fails or times out.
.PARAMETER Path
  Project directory.
.PARAMETER TimeoutSec
  Per-command timeout. Default 600.
.PARAMETER DevServer
  Also start the dev script and request a URL once.
.PARAMETER DevUrl
  URL to request for the smoke test. Default http://127.0.0.1:3000
.PARAMETER DevPort
  Port passed to the dev script as `-- --port <port>` when DevServer is used.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$Path,

    [int]$TimeoutSec = 600,

    [switch]$DevServer,

    [string]$DevUrl = 'http://127.0.0.1:3000',

    [int]$DevPort = 0
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

function Write-Note([string]$msg) {
    [Console]::Error.WriteLine("[verify-project] $msg")
}

function Invoke-Cmd {
    param(
        [string]$CommandLine,
        [int]$TimeoutSeconds
    )
    $outFile = [System.IO.Path]::GetTempFileName()
    $errFile = [System.IO.Path]::GetTempFileName()
    $result = [ordered]@{
        command    = $CommandLine
        exitCode   = $null
        status     = $null
        outputTail = @()
    }
    try {
        $p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', $CommandLine) -NoNewWindow -PassThru `
            -RedirectStandardOutput $outFile -RedirectStandardError $errFile
        if (-not $p.WaitForExit($TimeoutSeconds * 1000)) {
            try { $p.Kill() } catch { }
            $result.status = 'timeout'
            $result.outputTail = @((Get-Content -LiteralPath $outFile -ErrorAction SilentlyContinue | Select-Object -Last 20))
            return $result
        }
        $result.exitCode = $p.ExitCode
        $result.status = if ($p.ExitCode -eq 0) { 'pass' } else { 'fail' }
        $tail = @()
        $tail += @(Get-Content -LiteralPath $outFile -ErrorAction SilentlyContinue | Select-Object -Last 15)
        $tail += @(Get-Content -LiteralPath $errFile -ErrorAction SilentlyContinue | Select-Object -Last 15)
        $result.outputTail = $tail
        return $result
    } finally {
        Remove-Item -LiteralPath $outFile, $errFile -Force -ErrorAction SilentlyContinue
    }
}

if (-not (Test-Path -LiteralPath $Path)) { throw "Project path not found: $Path" }
$pkgPath = Join-Path $Path 'package.json'
if (-not (Test-Path -LiteralPath $pkgPath)) {
    [ordered]@{
        path   = (Resolve-Path -LiteralPath $Path).Path
        status = 'not-a-node-project'
        detail = 'package.json not found'
    } | ConvertTo-Json -Depth 4
    exit 1
}

$pkg = Get-Content -LiteralPath $pkgPath -Raw | ConvertFrom-Json
$scripts = @()
if ($pkg.scripts) {
    $scripts = @($pkg.scripts.PSObject.Properties.Name)
}

# ---- package manager detection ------------------------------------------
$pm = 'npm'
if (Test-Path -LiteralPath (Join-Path $Path 'pnpm-lock.yaml'))      { $pm = 'pnpm' }
elseif (Test-Path -LiteralPath (Join-Path $Path 'yarn.lock'))       { $pm = 'yarn' }
elseif (Test-Path -LiteralPath (Join-Path $Path 'bun.lock'))        { $pm = 'bun' }
elseif (Test-Path -LiteralPath (Join-Path $Path 'bun.lockb'))       { $pm = 'bun' }
elseif (Test-Path -LiteralPath (Join-Path $Path 'package-lock.json')) { $pm = 'npm' }
elseif ($pkg.packageManager) {
    $spec = [string]$pkg.packageManager
    if ($spec -match '^(npm|pnpm|yarn|bun)@') { $pm = $Matches[1] }
}

Write-Note "project: $Path"
Write-Note "package manager: $pm"
Write-Note "scripts: $($scripts -join ', ')"

# ---- run checks ----------------------------------------------------------
$order = @('typecheck', 'type-check', 'lint', 'test', 'build')
$normalized = @{}
foreach ($s in $scripts) { $normalized[$s.ToLowerInvariant()] = $s }

$checks = @()
foreach ($candidate in $order) {
    if (-not $normalized.ContainsKey($candidate)) { continue }
    $actual = $normalized[$candidate]
    Write-Note "running: $pm run $actual"
    $r = Invoke-Cmd -CommandLine "$pm run $actual" -TimeoutSeconds $TimeoutSec
    $checks += $r
}

# ---- optional dev-server smoke test -------------------------------------
$smoke = $null
if ($DevServer -and $normalized.ContainsKey('dev')) {
    $devScript = $normalized['dev']
    $args = "$pm run $devScript"
    if ($DevPort -gt 0) { $args += " -- --port $DevPort --strictPort" }

    $outFile = [System.IO.Path]::GetTempFileName()
    $errFile = [System.IO.Path]::GetTempFileName()
    $p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', $args) -NoNewWindow -PassThru `
        -RedirectStandardOutput $outFile -RedirectStandardError $errFile

    $smoke = [ordered]@{ url = $DevUrl; statusCode = $null; error = $null }
    Start-Sleep -Seconds 8
    try {
        $resp = Invoke-WebRequest -Uri $DevUrl -UseBasicParsing -TimeoutSec 15
        $smoke.statusCode = [int]$resp.StatusCode
    } catch {
        $smoke.error = $_.Exception.Message
    } finally {
        try { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue } catch { }
        Remove-Item -LiteralPath $outFile, $errFile -Force -ErrorAction SilentlyContinue
    }
}

# ---- report --------------------------------------------------------------
$failed = @($checks | Where-Object { $_.status -ne 'pass' })
$report = [ordered]@{
    path            = (Resolve-Path -LiteralPath $Path).Path
    packageManager  = $pm
    availableScripts = $scripts
    checks          = $checks
    devSmoke        = $smoke
    passed          = @($checks | Where-Object { $_.status -eq 'pass' }).Count
    failed          = $failed.Count
    status          = if ($checks.Count -eq 0) { 'no-checks' } elseif ($failed.Count -eq 0) { 'pass' } else { 'fail' }
}

$report | ConvertTo-Json -Depth 8

if ($failed.Count -gt 0) { exit 1 }
