<#
.SYNOPSIS
  Runs the real verification scripts of a scaffolded project.
.DESCRIPTION
  Detects the project kind from marker files and runs its native checks:

  - Node.js (package.json): detects the package manager from lockfiles, then runs
    whichever of these npm scripts exist, in order: typecheck, type-check, lint,
    test, build.
  - Go (go.mod): go vet, go build, go test, and gofmt -l. gofmt output is treated
    as a failure when it lists files outside vendor/.

  Every command runs through cmd.exe /c in the project directory so Windows .cmd
  shims resolve correctly and exit codes are captured. Output is tailed to keep
  the JSON readable.

  Exit code: 0 if all present checks pass, 1 if any fails, times out, or no known
  project marker file is found.
.PARAMETER Path
  Project directory.
.PARAMETER TimeoutSec
  Per-command timeout. Default 600.
.PARAMETER DevServer
  Also start the dev server and request a URL once. Node projects run the `dev`
  script; Go projects run `go run .` (main package in the module root).
.PARAMETER DevUrl
  URL to request for the smoke test. Default http://127.0.0.1:3000
.PARAMETER DevPort
  Port passed to the Node dev script as `-- --port <port>` when DevServer is used.
  Ignored for Go projects: set the port through the project's own environment and
  point -DevUrl at it.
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

function ConvertTo-Lines([string]$Text) {
    # Split captured output into plain strings (no PSPath/NoteProperty noise in
    # ConvertTo-Json output) and drop empty lines.
    if ([string]::IsNullOrEmpty($Text)) { return @() }
    return @($Text -split "`r?`n" | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
}

function Invoke-Cmd {
    param(
        [string]$CommandLine,
        [int]$TimeoutSeconds,
        [string]$WorkingDirectory,
        [switch]$ExpectEmptyOutput,
        [string]$IgnorePattern
    )
    $result = [ordered]@{
        command    = $CommandLine
        exitCode   = $null
        status     = $null
        outputTail = @()
    }

    # Start-Process -PassThru does not reliably expose ExitCode after a timed
    # WaitForExit on Windows PowerShell 5.1, so drive Process directly.
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = 'cmd.exe'
    $psi.Arguments = '/c ' + $CommandLine
    $psi.WorkingDirectory = if ($WorkingDirectory) { $WorkingDirectory } else { (Get-Location).Path }
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
    $psi.StandardErrorEncoding = [System.Text.Encoding]::UTF8

    $proc = New-Object System.Diagnostics.Process
    $proc.StartInfo = $psi
    try {
        [void]$proc.Start()
        $stdoutTask = $proc.StandardOutput.ReadToEndAsync()
        $stderrTask = $proc.StandardError.ReadToEndAsync()
        if (-not $proc.WaitForExit($TimeoutSeconds * 1000)) {
            try { & taskkill /T /F /PID $proc.Id *> $null } catch { }
            $result.status = 'timeout'
            return $result
        }
        $proc.WaitForExit()

        $result.exitCode = $proc.ExitCode
        $stdout = ConvertTo-Lines ([string]$stdoutTask.Result)
        $stderr = ConvertTo-Lines ([string]$stderrTask.Result)

        if ($ExpectEmptyOutput) {
            # Used by gofmt -l: exit 0 plus a non-empty file list means unformatted files.
            $meaningful = @($stdout | Where-Object {
                -not $IgnorePattern -or $_ -notmatch $IgnorePattern
            })
            $result.status = if ($proc.ExitCode -ne 0) { 'fail' } elseif ($meaningful.Count -gt 0) { 'fail' } else { 'pass' }
            $result.outputTail = @($meaningful | Select-Object -First 20)
            return $result
        }

        $result.status = if ($proc.ExitCode -eq 0) { 'pass' } else { 'fail' }
        $tail = @()
        $tail += @($stdout | Select-Object -Last 15)
        $tail += @($stderr | Select-Object -Last 15)
        $result.outputTail = $tail
        return $result
    } catch {
        $result.status = 'error'
        $result.error = $_.Exception.Message
        return $result
    } finally {
        $proc.Dispose()
    }
}

function Get-FailedCount {
    param([array]$Checks)
    return @($Checks | Where-Object { $_.status -ne 'pass' }).Count
}

function Invoke-DevSmoke {
    param(
        [string]$CommandLine,
        [string]$WorkingDirectory,
        [string]$Url,
        [int]$WaitSeconds = 8
    )
    $outFile = [System.IO.Path]::GetTempFileName()
    $errFile = [System.IO.Path]::GetTempFileName()
    $startArgs = @{
        FilePath               = 'cmd.exe'
        ArgumentList           = @('/c', $CommandLine)
        NoNewWindow            = $true
        PassThru               = $true
        RedirectStandardOutput = $outFile
        RedirectStandardError  = $errFile
    }
    if ($WorkingDirectory) { $startArgs['WorkingDirectory'] = $WorkingDirectory }
    $p = Start-Process @startArgs

    $smoke = [ordered]@{
        command    = $CommandLine
        url        = $Url
        statusCode = $null
        error      = $null
    }
    Start-Sleep -Seconds $WaitSeconds
    try {
        $resp = Invoke-WebRequest -Uri $Url -UseBasicParsing -TimeoutSec 15
        $smoke.statusCode = [int]$resp.StatusCode
    } catch {
        $smoke.error = $_.Exception.Message
        # Surface the server's own output, which usually explains the failure.
        $serverLines = @()
        $serverLines += ConvertTo-Lines (Get-Content -LiteralPath $outFile -Raw -ErrorAction SilentlyContinue)
        $serverLines += ConvertTo-Lines (Get-Content -LiteralPath $errFile -Raw -ErrorAction SilentlyContinue)
        $smoke.serverTail = @($serverLines | Select-Object -Last 20)
    } finally {
        # go run and npm both spawn children; kill the whole tree.
        try { & taskkill /T /F /PID $p.Id *> $null } catch { }
        Remove-Item -LiteralPath $outFile, $errFile -Force -ErrorAction SilentlyContinue
    }
    return $smoke
}

function Invoke-NodeChecks {
    param(
        [string]$Root,
        [int]$TimeoutSec,
        [switch]$DevServer,
        [string]$DevUrl,
        [int]$DevPort
    )

    $pkgPath = Join-Path $Root 'package.json'
    $pkg = Get-Content -LiteralPath $pkgPath -Raw | ConvertFrom-Json
    $scripts = @()
    if ($pkg.scripts) {
        $scripts = @($pkg.scripts.PSObject.Properties.Name)
    }

    # ---- package manager detection --------------------------------------
    $pm = 'npm'
    if (Test-Path -LiteralPath (Join-Path $Root 'pnpm-lock.yaml'))      { $pm = 'pnpm' }
    elseif (Test-Path -LiteralPath (Join-Path $Root 'yarn.lock'))       { $pm = 'yarn' }
    elseif (Test-Path -LiteralPath (Join-Path $Root 'bun.lock'))        { $pm = 'bun' }
    elseif (Test-Path -LiteralPath (Join-Path $Root 'bun.lockb'))       { $pm = 'bun' }
    elseif (Test-Path -LiteralPath (Join-Path $Root 'package-lock.json')) { $pm = 'npm' }
    elseif ($pkg.packageManager) {
        $spec = [string]$pkg.packageManager
        if ($spec -match '^(npm|pnpm|yarn|bun)@') { $pm = $Matches[1] }
    }

    Write-Note "project kind: node"
    Write-Note "package manager: $pm"
    Write-Note "scripts: $($scripts -join ', ')"

    # ---- run checks ------------------------------------------------------
    $order = @('typecheck', 'type-check', 'lint', 'test', 'build')
    $normalized = @{}
    foreach ($s in $scripts) { $normalized[$s.ToLowerInvariant()] = $s }

    $checks = @()
    foreach ($candidate in $order) {
        if (-not $normalized.ContainsKey($candidate)) { continue }
        $actual = $normalized[$candidate]
        Write-Note "running: $pm run $actual"
        $checks += Invoke-Cmd -CommandLine "$pm run $actual" -TimeoutSeconds $TimeoutSec -WorkingDirectory $Root
    }

    # ---- optional dev-server smoke test ----------------------------------
    $smoke = $null
    if ($DevServer -and $normalized.ContainsKey('dev')) {
        $devScript = $normalized['dev']
        $devArgs = "$pm run $devScript"
        if ($DevPort -gt 0) { $devArgs += " -- --port $DevPort --strictPort" }
        Write-Note "starting: $devArgs"
        $smoke = Invoke-DevSmoke -CommandLine $devArgs -WorkingDirectory $Root -Url $DevUrl -WaitSeconds 8
    }

    $failed = Get-FailedCount -Checks $checks
    return [ordered]@{
        kind             = 'node'
        path             = (Resolve-Path -LiteralPath $Root).Path
        packageManager   = $pm
        availableScripts = $scripts
        checks           = $checks
        devSmoke         = $smoke
        passed           = @($checks | Where-Object { $_.status -eq 'pass' }).Count
        failed           = $failed
        status           = if ($checks.Count -eq 0) { 'no-checks' } elseif ($failed -eq 0) { 'pass' } else { 'fail' }
    }
}

function Invoke-GoChecks {
    param(
        [string]$Root,
        [int]$TimeoutSec,
        [switch]$DevServer,
        [string]$DevUrl
    )

    $goCmd = Get-Command go -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $goCmd) {
        return [ordered]@{
            kind   = 'go'
            path   = (Resolve-Path -LiteralPath $Root).Path
            status = 'fail'
            detail = 'go is not on PATH'
            passed = 0
            failed = 1
            checks = @()
        }
    }

    $goVersion = (& $goCmd.Source version 2>$null | Select-Object -First 1)

    $modLine = Get-Content -LiteralPath (Join-Path $Root 'go.mod') -ErrorAction SilentlyContinue |
        Where-Object { $_ -match '^\s*module\s+' } | Select-Object -First 1
    $module = if ($modLine) { ($modLine -replace '^\s*module\s+', '').Trim() } else { $null }

    Write-Note "project kind: go"
    Write-Note "module: $module"
    Write-Note "toolchain: $goVersion"

    # ---- run checks ------------------------------------------------------
    # `-count=1` defeats the test cache so a passing run reflects the current tree.
    # `go build ./...` writes an executable into the project root when the module
    # has exactly one main package, so build into a throwaway directory instead.
    $checks = @()
    $buildOut = Join-Path ([System.IO.Path]::GetTempPath()) ('pb-verify-build-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $buildOut -Force | Out-Null
    try {
        foreach ($cmd in @('go vet ./...', 'go test ./... -count=1')) {
            Write-Note "running: $cmd"
            $checks += Invoke-Cmd -CommandLine $cmd -TimeoutSeconds $TimeoutSec -WorkingDirectory $Root
        }
        Write-Note "running: go build -o <tempdir> ./..."
        $buildCheck = Invoke-Cmd -CommandLine ('go build -o "' + $buildOut + '" ./...') `
            -TimeoutSeconds $TimeoutSec -WorkingDirectory $Root
        $buildCheck.command = 'go build -o <tempdir> ./...'
        $checks += $buildCheck
    } finally {
        Remove-Item -LiteralPath $buildOut -Recurse -Force -ErrorAction SilentlyContinue
    }

    if (Get-Command gofmt -ErrorAction SilentlyContinue) {
        Write-Note "running: gofmt -l ."
        $fmt = Invoke-Cmd -CommandLine 'gofmt -l .' -TimeoutSeconds $TimeoutSec -WorkingDirectory $Root `
            -ExpectEmptyOutput -IgnorePattern '(^|[\\/])vendor[\\/]'
        $fmt.command = 'gofmt -l . (fails when files are listed)'
        $checks += $fmt
    }

    # ---- optional dev-server smoke test ----------------------------------
    $smoke = $null
    if ($DevServer) {
        # go run compiles first; give it more headroom than a JS dev server.
        Write-Note "starting: go run ."
        $smoke = Invoke-DevSmoke -CommandLine 'go run .' -WorkingDirectory $Root -Url $DevUrl -WaitSeconds 12
    }

    $failed = Get-FailedCount -Checks $checks
    return [ordered]@{
        kind     = 'go'
        path     = (Resolve-Path -LiteralPath $Root).Path
        module   = $module
        toolchain = $goVersion
        checks   = $checks
        devSmoke = $smoke
        passed   = @($checks | Where-Object { $_.status -eq 'pass' }).Count
        failed   = $failed
        status   = if ($checks.Count -eq 0) { 'no-checks' } elseif ($failed -eq 0) { 'pass' } else { 'fail' }
    }
}

# ---- dispatch -------------------------------------------------------------
if (-not (Test-Path -LiteralPath $Path)) { throw "Project path not found: $Path" }
$resolved = (Resolve-Path -LiteralPath $Path).Path
$isNode = Test-Path -LiteralPath (Join-Path $resolved 'package.json')
$isGo   = Test-Path -LiteralPath (Join-Path $resolved 'go.mod')

if ($isNode -and $isGo) {
    Write-Note "both package.json and go.mod found; verifying as Node (pass a subdirectory to verify the Go side)"
}

$report = $null
if ($isNode) {
    $report = Invoke-NodeChecks -Root $resolved -TimeoutSec $TimeoutSec `
        -DevServer:$DevServer -DevUrl $DevUrl -DevPort $DevPort
} elseif ($isGo) {
    $report = Invoke-GoChecks -Root $resolved -TimeoutSec $TimeoutSec `
        -DevServer:$DevServer -DevUrl $DevUrl
} else {
    [ordered]@{
        path   = $resolved
        status = 'unknown-project'
        detail = 'neither package.json nor go.mod found'
    } | ConvertTo-Json -Depth 4
    exit 1
}

$report | ConvertTo-Json -Depth 8

if ($report.failed -gt 0) { exit 1 }
