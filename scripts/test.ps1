param([string]$Flutter = 'flutter')
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Push-Location $root
$savedLibrary = $env:BLE_PACKET_LIBRARY
try {
  & "$PSScriptRoot/build_go_library.ps1"
  $env:BLE_PACKET_LIBRARY = Join-Path $root 'build_output/libble_packet.dll'
  Push-Location (Join-Path $root 'go')
  try { & go test ./...; if ($LASTEXITCODE -ne 0) { throw 'Go tests failed' } }
  finally { Pop-Location }
  Push-Location (Join-Path $root 'flutter')
  try {
    & $Flutter pub get
    if ($LASTEXITCODE -ne 0) { throw 'Dependency resolution failed' }
    & $Flutter analyze
    if ($LASTEXITCODE -ne 0) { throw 'Flutter analysis failed' }
    & $Flutter test
    if ($LASTEXITCODE -ne 0) { throw 'Flutter tests failed' }
  } finally { Pop-Location }
} finally {
  $env:BLE_PACKET_LIBRARY = $savedLibrary
  Pop-Location
}
