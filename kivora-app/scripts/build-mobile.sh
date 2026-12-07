#!/usr/bin/env bash
# Builds Kivora for iOS (macOS only) or Android with a new build number and a
# build stamp shown in Settings > About, like scripts/build-mobile.ps1.
#
#   scripts/build-mobile.sh path/to/phone-defines.json ipa   # iOS (App Store / TestFlight)
#   scripts/build-mobile.sh path/to/phone-defines.json ios   # iOS app for a device (no signing export)
#   scripts/build-mobile.sh path/to/phone-defines.json apk   # Android
#
# The defines file holds only public client settings (never the service-role key).
set -euo pipefail
DEFINES="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
TARGET="${2:-ipa}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/app"

if grep -qE 'SERVICE_ROLE|service_role|sb_secret_' "$DEFINES"; then
  echo "The defines file contains a server-only secret. Remove it." >&2; exit 1
fi

BUILD_NUMBER=$(( ( $(date -u +%s) - $(date -u -j -f %Y-%m-%d 2025-01-01 +%s 2>/dev/null || date -u -d 2025-01-01 +%s) ) / 60 ))
VERSION=$(sed -n 's/^version:[[:space:]]*\([0-9.]*\).*/\1/p' "$APP/pubspec.yaml")
STAMP="$(date '+%Y-%m-%d %H:%M') #$BUILD_NUMBER"
echo "Building Kivora $VERSION+$BUILD_NUMBER ($TARGET), stamp '$STAMP'"

cd "$APP"
rm -rf build/app/intermediates/flutter
flutter pub get
if [ "$TARGET" = "ios" ]; then
  (cd ios && pod install)
fi
flutter build "$TARGET" --release --build-number "$BUILD_NUMBER" \
  --dart-define-from-file="$DEFINES" "--dart-define=KIVORA_BUILD=$STAMP"

echo
echo "Done. On the device, Settings > About Kivora must show: Version $VERSION ($BUILD_NUMBER) / Build $STAMP"
