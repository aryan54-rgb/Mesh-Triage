param([string]$Flutter = 'flutter', [switch]$Release)
$ErrorActionPreference = 'Stop'
& "$PSScriptRoot/build_android_abi.ps1"
Push-Location (Join-Path (Split-Path -Parent $PSScriptRoot) 'flutter')
try {
  & $Flutter pub get
  if ($LASTEXITCODE -ne 0) { throw 'Dependency resolution failed' }
  $mode = if ($Release) { '--release' } else { '--debug' }
  & $Flutter build apk $mode
  if ($LASTEXITCODE -ne 0) { throw 'APK build failed' }
} finally { Pop-Location }
