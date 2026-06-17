# BLE Messenger - Go FFI Library Build Script (Windows PowerShell)
# This script builds the Go library for FFI usage on Windows
# Usage: powershell -ExecutionPolicy Bypass -File scripts\build_go_library.ps1

$ErrorActionPreference = "Stop"

Write-Host "=== BLE Messenger Go FFI Build ===" -ForegroundColor Cyan
Write-Host "OS: Windows" -ForegroundColor Cyan

$EXT = "dll"
$PLATFORM = "Windows"

# Verify Go is installed
try {
  $goVersion = & go version
  Write-Host "Go version: $goVersion" -ForegroundColor Green
}
catch {
  Write-Host "ERROR: Go is not installed or not in PATH" -ForegroundColor Red
  Write-Host "Install from: https://golang.org/dl/" -ForegroundColor Yellow
  exit 1
}

# Get absolute paths
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$projectRoot = Split-Path -Parent $scriptDir
$goDir = Join-Path $projectRoot "go"
$outputDir = Join-Path $projectRoot "build_output"

Write-Host "Go module directory: $goDir" -ForegroundColor Cyan
Write-Host "Output directory: $outputDir" -ForegroundColor Cyan

# Create output directory if it doesn't exist
if (-not (Test-Path $outputDir)) {
  New-Item -ItemType Directory -Path $outputDir | Out-Null
}

# Build the shared library
Write-Host "Building libble_packet.$EXT..." -ForegroundColor Cyan

Push-Location $goDir
try {
  & go build `
    -o "$outputDir\libble_packet.$EXT" `
    -buildmode=c-shared `
    .\cmd\ble-packet
  
  if ($LASTEXITCODE -ne 0) {
    Write-Host "Build failed!" -ForegroundColor Red
    exit 1
  }
}
finally {
  Pop-Location
}

# Verify build succeeded
$libPath = Join-Path $outputDir "libble_packet.$EXT"
if (Test-Path $libPath) {
  Write-Host "✅ Build successful!" -ForegroundColor Green
  Write-Host "Library: $libPath" -ForegroundColor Green
  $fileSize = (Get-Item $libPath).Length
  Write-Host "Size: $($fileSize / 1MB) MB" -ForegroundColor Green
}
else {
  Write-Host "❌ Build failed!" -ForegroundColor Red
  exit 1
}

# Also check for C header (for reference)
$headerPath = Join-Path $outputDir "libble_packet.h"
if (Test-Path $headerPath) {
  Write-Host "✅ C header generated: $headerPath" -ForegroundColor Green
}

Write-Host "Done!" -ForegroundColor Cyan
