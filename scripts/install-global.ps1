<#
.SYNOPSIS
    Install ProjectSupervisor globally on Windows (PowerShell native version)

.DESCRIPTION
    Builds the Go or Node.js version and installs it to %LOCALAPPDATA%\ProjectSupervisor\bin,
    adds it to the User PATH, and verifies it's executable.

.PARAMETER Variant
    'go' or 'node' — which version to build and install

.EXAMPLE
    .\scripts\install-global.ps1 go
    .\scripts\install-global.ps1 node
#>

param(
    [Parameter(Mandatory=$true)]
    [ValidateSet('go', 'node', 'rust', 'zig')]
    [string]$Variant
)

$ErrorActionPreference = 'Stop'

# ─── Config ──────────────────────────────────────────────────────────────────

$ProjectRoot = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$BinDir = Join-Path $env:LOCALAPPDATA 'ProjectSupervisor\bin'
$DistDir = Join-Path $ProjectRoot 'dist'

# ─── Helpers ─────────────────────────────────────────────────────────────────

function Write-Info($msg) { Write-Host "[install] $msg" -ForegroundColor Cyan }
function Write-Ok($msg)   { Write-Host "[✓] $msg" -ForegroundColor Green }
function Write-Warn($msg) { Write-Host "[!] $msg" -ForegroundColor Yellow }
function Write-Err($msg)  { Write-Host "[✗] $msg" -ForegroundColor Red }

# ─── Build Go ────────────────────────────────────────────────────────────────

function Build-Go {
    Write-Info "Building Go binary..."

    New-Item -ItemType Directory -Force -Path $DistDir | Out-Null
    $outputBinary = Join-Path $DistDir 'project-supervisor.exe'

    try {
        Push-Location $ProjectRoot
        & go build -ldflags="-s -w" -o $outputBinary ./cmd/supervisor
        if ($LASTEXITCODE -ne 0) { throw "go build failed" }
        Pop-Location
        Write-Ok "Go binary built: $outputBinary"
        return $outputBinary
    }
    catch {
        Pop-Location
        Write-Err "Go build failed. Make sure Go is installed (https://go.dev/dl/)"
        exit 1
    }
}

# ─── Build Node ──────────────────────────────────────────────────────────────

function Build-Node {
    Write-Info "Preparing Node.js CLI..."

    New-Item -ItemType Directory -Force -Path $DistDir | Out-Null
    $srcFile = Join-Path $ProjectRoot 'src\supervisor.mjs'

    if (-not (Test-Path $srcFile)) {
        Write-Err "Source file not found: $srcFile"
        exit 1
    }

    # Create a .cmd wrapper
    $wrapperPath = Join-Path $DistDir 'project-supervisor.cmd'
    $content = "@echo off`r`nnode `"$srcFile`" %*`r`n"
    Set-Content -Path $wrapperPath -Value $content -NoNewline
    Write-Ok "Node.js wrapper created: $wrapperPath"
    return $wrapperPath
}

# ─── Install ─────────────────────────────────────────────────────────────────

function Install-Binary($binaryPath) {
    Write-Info "Installing to $BinDir..."

    New-Item -ItemType Directory -Force -Path $BinDir | Out-Null

    if ($Variant -eq 'node') {
        # Create .cmd wrapper pointing to source
        $srcFile = Join-Path $ProjectRoot 'src\supervisor.mjs'
        $destPath = Join-Path $BinDir 'project-supervisor.cmd'
        $content = "@echo off`r`nnode `"$srcFile`" %*`r`n"
        Set-Content -Path $destPath -Value $content -NoNewline
    }
    else {
        $destPath = Join-Path $BinDir 'project-supervisor.exe'
        Copy-Item -Path $binaryPath -Destination $destPath -Force
    }

    Write-Ok "Installed: $destPath"
    return $destPath
}

# ─── PATH Management ────────────────────────────────────────────────────────

function Ensure-OnPath {
    Write-Info "Checking PATH..."

    $currentPath = [Environment]::GetEnvironmentVariable('Path', 'User')
    $pathDirs = $currentPath -split ';' | ForEach-Object { $_.TrimEnd('\') }
    $normalizedBinDir = $BinDir.TrimEnd('\')

    if ($pathDirs -contains $normalizedBinDir) {
        Write-Ok "$BinDir is already on PATH"
        return
    }

    Write-Warn "$BinDir is NOT on PATH. Adding..."

    $newPath = if ($currentPath) { "$currentPath;$BinDir" } else { $BinDir }
    [Environment]::SetEnvironmentVariable('Path', $newPath, 'User')

    # Also update current session
    $env:Path = "$BinDir;$env:Path"

    Write-Ok "Added to User PATH"
    Write-Warn "Restart your terminal for PATH changes to take effect globally"
}

# ─── Verify ──────────────────────────────────────────────────────────────────

function Verify-Installation {
    Write-Info "Verifying installation..."

    $binaryName = if ($Variant -eq 'node') { 'project-supervisor.cmd' } else { 'project-supervisor.exe' }
    $fullPath = Join-Path $BinDir $binaryName

    if (-not (Test-Path $fullPath)) {
        Write-Err "Binary not found at: $fullPath"
        return $false
    }

    Write-Ok "Binary exists: $fullPath"

    # Update current session PATH
    if ($env:Path -notlike "*$BinDir*") {
        $env:Path = "$BinDir;$env:Path"
    }

    try {
        $result = Get-Command 'project-supervisor' -ErrorAction SilentlyContinue
        if ($result) {
            Write-Ok "Found on PATH: $($result.Source)"
        }
        else {
            Write-Warn "Not found via Get-Command (restart terminal)"
        }
    }
    catch {
        Write-Warn "Not found via Get-Command (restart terminal)"
    }

    return $true
}

# ─── Main ────────────────────────────────────────────────────────────────────

Write-Host ""
Write-Info "Installing ProjectSupervisor ($Variant) globally..."
Write-Host ""

# 1. Build
if ($Variant -eq 'go') {
    $binaryPath = Build-Go
}
else {
    $binaryPath = Build-Node
}
Write-Host ""

# 2. Install
$destPath = Install-Binary $binaryPath
Write-Host ""

# 3. PATH
Ensure-OnPath
Write-Host ""

# 4. Verify
Verify-Installation
Write-Host ""

Write-Ok "Installation complete!"
Write-Host ""
Write-Info "Usage:"
Write-Host "  project-supervisor make dev"
Write-Host "  project-supervisor npm run dev"
Write-Host "  project-supervisor python manage.py runserver"
Write-Host ""
