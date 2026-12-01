<#
.SYNOPSIS
  Read-only environment probe. Prints a JSON document describing the machine.
.DESCRIPTION
  Never installs, downloads, or modifies anything. It does not execute Vite+-managed
  shims for version checks (that could trigger lazy downloads), and reports those
  tools from the vp data layout instead.

  Output is a single JSON object on stdout. Progress/warnings go to stderr.
.PARAMETER IncludeVersions
  Also invoke --version for non-managed tools. Managed shims are always skipped.
#>
[CmdletBinding()]
param(
    [switch]$IncludeVersions
)

$ErrorActionPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

function Write-Note([string]$msg) {
    [Console]::Error.WriteLine("[detect-env] $msg")
}

function Get-ToolInfo {
    param([string]$Name)

    $cmd = Get-Command $Name -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $cmd) {
        return [ordered]@{ found = $false }
    }
    $src = [string]$cmd.Source
    $managedBy = $null
    if ($src -match '\\vite-plus\\bin\\') { $managedBy = 'vite-plus-shim' }

    $info = [ordered]@{
        found       = $true
        path        = $src
        commandType = [string]$cmd.CommandType
        managedBy   = $managedBy
    }

    if ($IncludeVersions -and -not $managedBy) {
        # `go` has no --version flag; the subcommand is `go version`.
        $versionArgs = @('--version')
        if ($Name -eq 'go') { $versionArgs = @('version') }
        $info.version = Get-ToolVersion -Exe $src -Arguments $versionArgs
    }
    return $info
}

function Get-ToolVersion {
    param(
        [string]$Exe,
        [string[]]$Arguments,
        [int]$TimeoutMs = 6000
    )
    $stdout = [System.IO.Path]::GetTempFileName()
    $stderr = [System.IO.Path]::GetTempFileName()
    try {
        $p = Start-Process -FilePath $Exe -ArgumentList $Arguments -NoNewWindow -PassThru `
            -RedirectStandardOutput $stdout -RedirectStandardError $stderr
        if (-not $p.WaitForExit($TimeoutMs)) {
            try { $p.Kill() } catch { }
            return 'timeout'
        }
        $text = (Get-Content -LiteralPath $stdout -Raw -ErrorAction SilentlyContinue)
        if ([string]::IsNullOrWhiteSpace($text)) {
            $text = (Get-Content -LiteralPath $stderr -Raw -ErrorAction SilentlyContinue)
        }
        if ([string]::IsNullOrWhiteSpace($text)) { return $null }
        return (($text.Trim() -split "`r?`n")[0])
    } catch {
        return $null
    } finally {
        Remove-Item -LiteralPath $stdout, $stderr -Force -ErrorAction SilentlyContinue
    }
}

# --- OS -------------------------------------------------------------------
$os = Get-CimInstance Win32_OperatingSystem
$arch = $env:PROCESSOR_ARCHITECTURE

# --- privilege ------------------------------------------------------------
$isElevated = $false
try {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    $isElevated = $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
} catch { }

# --- drives ---------------------------------------------------------------
$drives = @()
foreach ($d in (Get-PSDrive -PSProvider FileSystem -ErrorAction SilentlyContinue)) {
    if ($null -eq $d.Used) { continue }
    $total = $d.Used + $d.Free
    $freeGB = [math]::Round($d.Free / 1GB, 1)
    $totalGB = [math]::Round($total / 1GB, 1)
    $fs = $null
    try { $fs = (Get-Volume -DriveLetter $d.Name -ErrorAction Stop).FileSystemType } catch { }
    $drives += [ordered]@{
        name     = $d.Name
        freeGB   = $freeGB
        totalGB  = $totalGB
        fileSystem = $fs
    }
}

# --- tools ----------------------------------------------------------------
$toolNames = @('vp', 'node', 'npm', 'npx', 'pnpm', 'pnpx', 'yarn', 'bun', 'bunx',
               'python', 'py', 'uv', 'pip', 'go', 'rustc', 'cargo', 'rustup', 'git')
$tools = [ordered]@{}
foreach ($t in $toolNames) {
    $tools[$t] = Get-ToolInfo -Name $t
}

# --- Vite+ layout ---------------------------------------------------------
$vpLocal   = Join-Path $env:LOCALAPPDATA 'vite-plus'
$vpRoaming = Join-Path $env:APPDATA 'vite-plus'
$vpHome    = Join-Path $env:USERPROFILE '.vite-plus'

function Get-LinkInfo([string]$Path) {
    $item = Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
    if (-not $item) { return [ordered]@{ exists = $false } }
    return [ordered]@{
        exists    = $true
        linkType  = if ($item.LinkType) { [string]$item.LinkType } else { $null }
        target    = if ($item.Target) { ($item.Target -join ';') } else { $null }
        lastWrite = $item.LastWriteTime.ToString('o')
    }
}

$vpNodeVersions = @()
$vpPmVersions = [ordered]@{}
$vpData = Join-Path $vpLocal 'data'
if (Test-Path -LiteralPath $vpData) {
    $nodeRoot = Join-Path $vpData 'js_runtime\node'
    if (Test-Path -LiteralPath $nodeRoot) {
        $vpNodeVersions = @(Get-ChildItem -LiteralPath $nodeRoot -Directory -ErrorAction SilentlyContinue | ForEach-Object { $_.Name })
    }
    $pmRoot = Join-Path $vpData 'package_manager'
    if (Test-Path -LiteralPath $pmRoot) {
        foreach ($pm in (Get-ChildItem -LiteralPath $pmRoot -Directory -ErrorAction SilentlyContinue)) {
            $vpPmVersions[$pm.Name] = @(Get-ChildItem -LiteralPath $pm.FullName -Directory -ErrorAction SilentlyContinue | ForEach-Object { $_.Name })
        }
    }
}

# --- Go layout ------------------------------------------------------------
# `go env -json` prints the *resolved* values (defaults included), which the
# environment-variable check above cannot see. It is read-only and does not
# download a toolchain outside a module directory.
$goEnvValues = [ordered]@{}
$goCmd = Get-Command go -ErrorAction SilentlyContinue | Select-Object -First 1
if ($goCmd) {
    # Start-Process -PassThru does not reliably expose ExitCode on Windows
    # PowerShell 5.1, so drive Process directly.
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $goCmd.Source
    $psi.Arguments = 'env -json GOPATH GOMODCACHE GOCACHE GOROOT GOVERSION GOTOOLCHAIN GOPROXY GOPRIVATE'
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
    $psi.StandardErrorEncoding = [System.Text.Encoding]::UTF8

$gp = New-Object System.Diagnostics.Process
    $gp.StartInfo = $psi
    try {
        [void]$gp.Start()
        $stdoutTask = $gp.StandardOutput.ReadToEndAsync()
        $stderrTask = $gp.StandardError.ReadToEndAsync()
        if ($gp.WaitForExit(8000)) {
            $gp.WaitForExit()
            if ($gp.ExitCode -eq 0) {
                try {
                    $parsed = ([string]$stdoutTask.Result) | ConvertFrom-Json
                    foreach ($prop in $parsed.PSObject.Properties) {
                        $val = [string]$prop.Value
                        if (-not [string]::IsNullOrEmpty($val)) { $goEnvValues[$prop.Name] = $val }
                    }
                } catch {
                    Write-Note "could not parse go env: $($_.Exception.Message)"
                }
            } else {
                Write-Note "go env exited $($gp.ExitCode): $(([string]$stderrTask.Result).Trim())"
            }
        } else {
            try { & taskkill /T /F /PID $gp.Id *> $null } catch { }
            Write-Note 'go env timed out'
        }
    } catch {
        Write-Note "go env failed: $($_.Exception.Message)"
    } finally {
        $gp.Dispose()
    }
}

$goLayout = [ordered]@{
    installed = [bool]$goCmd
    env       = $goEnvValues
    gopath    = Get-LinkInfo -Path (Join-Path $env:USERPROFILE 'go')
    gocache   = Get-LinkInfo -Path (Join-Path $env:LOCALAPPDATA 'go-build')
    goConfig  = Get-LinkInfo -Path (Join-Path $env:APPDATA 'go')
    goSdk     = Get-LinkInfo -Path (Join-Path $env:USERPROFILE 'sdk')
    goroot    = Get-LinkInfo -Path (Join-Path $env:ProgramFiles 'Go')
}

# --- PATH -----------------------------------------------------------------
$pathEntries = @($env:Path -split ';' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
$pathHasVp = @($pathEntries | Where-Object { $_ -match '\\vite-plus\\' })

# --- env vars of interest -------------------------------------------------
$envVars = [ordered]@{}
foreach ($name in @('HTTP_PROXY', 'HTTPS_PROXY', 'NO_PROXY', 'NPM_CONFIG_CACHE', 'NPM_CONFIG_PREFIX',
                    'PNPM_HOME', 'YARN_CACHE_FOLDER', 'BUN_INSTALL', 'COREPACK_HOME',
                    'PIP_CACHE_DIR', 'UV_CACHE_DIR', 'CARGO_HOME', 'RUSTUP_HOME',
                    'GOPATH', 'GOMODCACHE', 'GOCACHE', 'GOROOT', 'GOTOOLCHAIN', 'GOPROXY', 'GOPRIVATE',
                    'VP_HOME', 'VP_BIN_DIR', 'VP_DATA_DIR', 'VP_CACHE_DIR', 'VP_NODE_VERSION', 'VP_PACKAGE_MANAGER')) {
    $val = [Environment]::GetEnvironmentVariable($name)
    if (-not [string]::IsNullOrEmpty($val)) { $envVars[$name] = $val }
}

# --- skill state ----------------------------------------------------------
$configDir = Join-Path $env:APPDATA 'project-bootstrap'
$cacheDir  = Join-Path $env:LOCALAPPDATA 'project-bootstrap\cache'
$configPath = Join-Path $configDir 'config.json'

$state = [ordered]@{
    configDir     = $configDir
    configPath    = $configPath
    configExists  = (Test-Path -LiteralPath $configPath)
    cacheDir      = $cacheDir
    cacheExists   = (Test-Path -LiteralPath $cacheDir)
}

# --- user / machine PATH (registry) --------------------------------------
$userPath    = [Environment]::GetEnvironmentVariable('Path', 'User')
$machinePath = [Environment]::GetEnvironmentVariable('Path', 'Machine')

$result = [ordered]@{
    generatedAt = (Get-Date).ToString('o')
    os = [ordered]@{
        platform  = 'Windows'
        caption   = [string]$os.Caption
        version   = [string]$os.Version
        arch      = $arch
    }
    shell = [ordered]@{
        powershellVersion = $PSVersionTable.PSVersion.ToString()
        edition           = [string]$PSVersionTable.PSEdition
        elevated          = $isElevated
    }
    drives = $drives
    tools  = $tools
    vitePlus = [ordered]@{
        local      = Get-LinkInfo -Path $vpLocal
        roaming    = Get-LinkInfo -Path $vpRoaming
        legacyHome = Get-LinkInfo -Path $vpHome
        dataDir    = $vpData
        nodeVersions = $vpNodeVersions
        packageManagerVersions = $vpPmVersions
        pathEntries = $pathHasVp
    }
    go = $goLayout
    path = [ordered]@{
        processEntryCount = $pathEntries.Count
        vitePlusEntries   = $pathHasVp
        userHasVitePlus    = @(($userPath -split ';') | Where-Object { $_ -match 'vite-plus' })
        machineHasVitePlus = @(($machinePath -split ';') | Where-Object { $_ -match 'vite-plus' })
    }
    envVars = $envVars
    state   = $state
}

$result | ConvertTo-Json -Depth 8
