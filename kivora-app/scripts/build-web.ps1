<#
.SYNOPSIS
  Builds the Kivora web app (Chrome) from the same code and settings as the
  phone apps, without the offline-cache service worker.

.DESCRIPTION
  Flutter's default web build installs a service worker that serves the
  previously cached app first, so after a new deploy Chrome can keep showing
  the old version. --pwa-strategy=none ships an empty service worker instead:
  it replaces the old caching one in browsers that already have it, and every
  load gets the current files. The Firebase push worker (firebase-messaging-sw.js)
  is separate and unaffected.

  The build number and stamp follow scripts/build-mobile.ps1, so Settings >
  About shows the same kind of build information on every platform.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File scripts\build-web.ps1 -DefinesFile C:\path\web-defines.json
#>
param([Parameter(Mandatory = $true)][string]$DefinesFile)
$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
$app = Join-Path $root 'app'
$DefinesFile = (Resolve-Path $DefinesFile).Path
if ((Get-Content $DefinesFile -Raw) -match 'SERVICE_ROLE|service_role|sb_secret_') {
  throw "The defines file contains a server-only secret. Remove it."
}
$buildNumber = [int][math]::Floor(((Get-Date).ToUniversalTime() - [datetime]'2025-01-01').TotalMinutes)
$stamp = "$(Get-Date -Format 'yyyy-MM-dd HH:mm') #$buildNumber"

Push-Location $app
try {
  flutter build web --release --no-wasm-dry-run --pwa-strategy=none --build-number $buildNumber `
    --dart-define-from-file="$DefinesFile" "--dart-define=KIVORA_BUILD=$stamp"
  if ($LASTEXITCODE -ne 0) { throw 'flutter build web failed' }
  if (-not (Select-String -Path 'build\web\main.dart.js' -SimpleMatch -Pattern $stamp -Quiet)) {
    throw "STALE BUILD: build\web\main.dart.js does not contain stamp '$stamp'."
  }
  Write-Host "Web build ready in $app\build\web (stamp '$stamp')."
} finally {
  Pop-Location
}
