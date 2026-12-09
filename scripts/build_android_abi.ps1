# BLE Messenger - Android ABI Cross-Compilation Script (Windows PowerShell)
# Builds Go FFI library for all Android ABIs.
# Usage: powershell -ExecutionPolicy Bypass -File scripts\build_android_abi.ps1

$ErrorActionPreference = "Stop"

Write-Host "=== BLE Messenger Android ABI Cross-Compilation ===" -ForegroundColor Cyan
Write-Host "OS: Windows" -ForegroundColor Cyan

try {
  $goVersion = & go version
  Write-Host "Go version: $goVersion" -ForegroundColor Green
}
catch {
  Write-Host "ERROR: Go is not installed or not in PATH" -ForegroundColor Red
  Write-Host "Install from: https://golang.org/dl/" -ForegroundColor Yellow
  exit 1
}

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$projectRoot = Split-Path -Parent $scriptDir
$goDir = Join-Path $projectRoot "go"
$outputDir = Join-Path $projectRoot "build_output"

Write-Host "Project root: $projectRoot" -ForegroundColor Cyan
Write-Host "Go module directory: $goDir" -ForegroundColor Cyan
Write-Host "Output directory: $outputDir" -ForegroundColor Cyan

$abiMap = @{
  "arm64-v8a"   = @{clangTarget = "aarch64-linux-android"; goarch = "arm64"; goarm = ""}
  "armeabi-v7a" = @{clangTarget = "armv7a-linux-androideabi"; goarch = "arm"; goarm = "7"}
  "x86"         = @{clangTarget = "i686-linux-android"; goarch = "386"; goarm = ""}
  "x86_64"      = @{clangTarget = "x86_64-linux-android"; goarch = "amd64"; goarm = ""}
}

foreach ($abi in $abiMap.Keys) {
  $path = Join-Path $outputDir "android\$abi"
  New-Item -ItemType Directory -Path $path -Force | Out-Null
}

if (-not $env:ANDROID_NDK_ROOT) {
  $possiblePaths = @(
    "$env:LOCALAPPDATA\Android\Sdk\ndk",
    "C:\Android\ndk"
  )

  foreach ($path in $possiblePaths) {
    if (Test-Path $path) {
      $env:ANDROID_NDK_ROOT = $path
      break
    }
  }
}

if (-not $env:ANDROID_NDK_ROOT) {
  Write-Host "ERROR: ANDROID_NDK_ROOT not detected. Set it manually:" -ForegroundColor Red
  Write-Host '$env:ANDROID_NDK_ROOT = "C:\path\to\android\ndk"' -ForegroundColor Yellow
  exit 1
}

$ndkPath = $env:ANDROID_NDK_ROOT
if ((Test-Path $ndkPath) -and -not (Test-Path (Join-Path $ndkPath 'toolchains'))) {
  $versions = @(Get-ChildItem $ndkPath -Directory | Where-Object { $_.Name -match '^\d+(\.\d+)+$' } | Sort-Object { [version]$_.Name } -Descending)
  if ($versions) {
    $ndkPath = $versions[0].FullName
  }
}

Write-Host "Android NDK path: $ndkPath" -ForegroundColor Cyan

if (-not (Test-Path $ndkPath)) {
  Write-Host "ERROR: Android NDK not found at $ndkPath" -ForegroundColor Red
  exit 1
}

$toolchain = Join-Path $ndkPath "toolchains\llvm\prebuilt\windows-x86_64"

if (-not (Test-Path $toolchain)) {
  Write-Host "ERROR: Could not find NDK toolchain at $toolchain" -ForegroundColor Red
  Write-Host "Available directories:" -ForegroundColor Yellow
  Get-ChildItem "$ndkPath\toolchains\llvm\prebuilt\" | Select-Object -ExpandProperty Name
  exit 1
}

Write-Host "Toolchain path: $toolchain" -ForegroundColor Cyan

function Build-ABI {
  param(
    [string]$abi,
    [string]$clangTarget,
    [string]$goarch,
    [string]$goarm
  )

  $apiLevel = 21
  Write-Host ""
  Write-Host "Building for $abi (clang: $clangTarget, GoArch: $goarch, API: $apiLevel)..." -ForegroundColor Cyan

  $clangBase = Join-Path $toolchain "bin\${clangTarget}${apiLevel}-clang"
  $clang = @("$clangBase.cmd", "$clangBase.exe", $clangBase) | Where-Object { Test-Path $_ } | Select-Object -First 1
  if (-not $clang) {
    Write-Host "ERROR: Clang not found for target ${clangTarget}${apiLevel}" -ForegroundColor Red
    Write-Host "Available compilers in toolchain:" -ForegroundColor Yellow
    Get-ChildItem "$toolchain\bin\" -Filter "*clang*" | Select-Object -First 8 | ForEach-Object { Write-Host "  $($_.Name)" }
    exit 1
  }

  $env:CGO_ENABLED = 1
  $env:GOOS = "android"
  $env:GOARCH = $goarch
  if ($goarm) {
    $env:GOARM = $goarm
  }
  else {
    Remove-Item Env:\GOARM -ErrorAction SilentlyContinue
  }
  $env:CC = $clang

  Push-Location $goDir
  try {
    & go build `
      -trimpath `
      -ldflags="-s -w" `
      -o "$outputDir\android\$abi\libble_packet.so" `
      -buildmode=c-shared `
      .\cmd\ble-packet

    if ($LASTEXITCODE -ne 0) {
      Write-Host "ERROR: Build failed for $abi" -ForegroundColor Red
      exit 1
    }
  }
  finally {
    Pop-Location
  }

  $libPath = Join-Path $outputDir "android\$abi\libble_packet.so"
  if (Test-Path $libPath) {
    $destination = Join-Path $projectRoot "flutter\android\app\src\main\jniLibs\$abi"
    New-Item -ItemType Directory -Path $destination -Force | Out-Null
    Copy-Item -LiteralPath $libPath -Destination (Join-Path $destination 'libble_packet.so') -Force
    $size = (Get-Item $libPath).Length / 1MB
    Write-Host "OK: Build successful: $abi ($([Math]::Round($size, 2)) MB)" -ForegroundColor Green
  }
  else {
    Write-Host "ERROR: Build failed for $abi" -ForegroundColor Red
    exit 1
  }
}

$savedEnvironment = @{}
foreach ($name in @('CGO_ENABLED', 'GOOS', 'GOARCH', 'GOARM', 'CC')) {
  $savedEnvironment[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
}
try {
  foreach ($abi in $abiMap.Keys) {
    $config = $abiMap[$abi]
    Build-ABI -abi $abi -clangTarget $config.clangTarget -goarch $config.goarch -goarm $config.goarm
  }
} finally {
  foreach ($name in $savedEnvironment.Keys) {
    [Environment]::SetEnvironmentVariable($name, $savedEnvironment[$name], 'Process')
  }
}

Write-Host ""
Write-Host "OK: All Android ABIs compiled successfully!" -ForegroundColor Green
Write-Host ""
Write-Host "Output structure:" -ForegroundColor Cyan
Get-ChildItem "$outputDir\android\" -Recurse -Filter "*.so" | ForEach-Object {
  Write-Host "  $($_.FullName.Substring($projectRoot.Length + 1))" -ForegroundColor Gray
}

Write-Host ""
Write-Host "Next steps:" -ForegroundColor Yellow
Write-Host "1. Libraries have been copied to Android native library directories:" -ForegroundColor Yellow
Write-Host "   flutter/android/app/src/main/jniLibs/<abi>/libble_packet.so" -ForegroundColor Gray
Write-Host "2. Run: cd flutter && flutter pub get && flutter build apk --debug" -ForegroundColor Gray
