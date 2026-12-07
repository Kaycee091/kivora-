<#
.SYNOPSIS
  Builds the Kivora Android app so that it is guaranteed to contain the current
  code, and proves it.

.DESCRIPTION
  - Gives every build a new, increasing build number (Android versionCode /
    iOS CFBundleVersion), so a phone never mistakes an older APK for an update
    and Settings > About shows which build is installed.
  - Stamps the build (KIVORA_BUILD) into the Dart code; the About screen shows it.
  - Builds with your settings file (Supabase URL, publishable key, API URL).
  - Opens the finished APK and checks that the stamp is inside the compiled
    Dart code (lib/arm64-v8a/libapp.so). If it is not, the APK contains stale
    code and the script fails instead of handing it out.
  - Copies the APK to dist/Kivora-<version>+<build>.apk. Install that file.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File scripts\build-mobile.ps1 -DefinesFile C:\path\phone-defines.json
  powershell -ExecutionPolicy Bypass -File scripts\build-mobile.ps1 -DefinesFile C:\path\phone-defines.json -Target appbundle

.NOTES
  The defines file holds only public client settings (never the Supabase
  service-role key). iOS builds need macOS: use scripts/build-mobile.sh there.
#>
param(
  [Parameter(Mandatory = $true)][string]$DefinesFile,
  [ValidateSet('apk', 'appbundle')][string]$Target = 'apk'
)
$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
$app = Join-Path $root 'app'
$DefinesFile = (Resolve-Path $DefinesFile).Path

# Refuse server-only secrets in a client build.
$defines = Get-Content $DefinesFile -Raw
if ($defines -match 'SERVICE_ROLE|service_role|sb_secret_') {
  throw "The defines file contains a server-only secret. Remove it: the app must only get the publishable key."
}

# Build number: minutes since 2025-01-01 UTC. Always increases, fits Android's limit.
$buildNumber = [int][math]::Floor(((Get-Date).ToUniversalTime() - [datetime]'2025-01-01').TotalMinutes)
$version = ((Select-String -Path (Join-Path $app 'pubspec.yaml') -Pattern '^version:\s*([0-9.]+)').Matches[0].Groups[1].Value)
$stamp = "$(Get-Date -Format 'yyyy-MM-dd HH:mm') #$buildNumber"
Write-Host "Building Kivora $version+$buildNumber ($Target), stamp '$stamp'"

Push-Location $app
try {
  # Remove the previously compiled Android Dart output so nothing stale can be packaged.
  $stale = Join-Path $app 'build\app\intermediates\flutter'
  if (Test-Path $stale) { Remove-Item -Recurse -Force $stale }

  flutter pub get
  if ($LASTEXITCODE -ne 0) { throw 'flutter pub get failed' }

  flutter build $Target --release --build-number $buildNumber `
    --dart-define-from-file="$DefinesFile" "--dart-define=KIVORA_BUILD=$stamp"
  if ($LASTEXITCODE -ne 0) { throw "flutter build $Target failed" }

  if ($Target -eq 'apk') {
    $apk = Join-Path $app 'build\app\outputs\flutter-apk\app-release.apk'
  } else {
    $apk = Join-Path $app 'build\app\outputs\bundle\release\app-release.aab'
  }

  # Prove the compiled Dart code is this build: the stamp must be inside libapp.so.
  Add-Type -AssemblyName System.IO.Compression.FileSystem
  $zip = [System.IO.Compression.ZipFile]::OpenRead($apk)
  try {
    $entry = $zip.Entries | Where-Object { $_.FullName -match '(^|/)lib/arm64-v8a/libapp\.so$' } | Select-Object -First 1
    if (-not $entry) { throw "No compiled Dart code (arm64 libapp.so) found in $apk" }
    $ms = New-Object System.IO.MemoryStream
    $s = $entry.Open(); $s.CopyTo($ms); $s.Close()
    $text = [System.Text.Encoding]::GetEncoding(28591).GetString($ms.ToArray())
    if (-not $text.Contains($stamp)) {
      throw "STALE BUILD: the compiled Dart code in $apk does not contain stamp '$stamp'. Do not install it."
    }
  } finally { $zip.Dispose() }
  Write-Host "Verified: the compiled Dart code in the package is this build ($stamp)."

  $dist = Join-Path $root 'dist'
  New-Item -ItemType Directory -Force $dist | Out-Null
  $ext = [System.IO.Path]::GetExtension($apk)
  $out = Join-Path $dist "Kivora-$version+$buildNumber$ext"
  Copy-Item $apk $out -Force
  Write-Host ""
  Write-Host "Install this file: $out"
  Write-Host "On the phone, Settings > About Kivora must show: Version $version ($buildNumber) / Build $stamp"
} finally {
  Pop-Location
}
