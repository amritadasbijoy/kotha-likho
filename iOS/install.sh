#!/bin/bash
# Builds Kotha Likho for iPhone and installs it on the connected iPhone.
# With a free Apple account the app stops opening after 7 days: run this again to renew it.
set -euo pipefail
cd "$(dirname "$0")"

command -v xcodegen >/dev/null && xcodegen generate >/dev/null

xcodebuild -project KothaLikhoiOS.xcodeproj -scheme KothaLikho -destination 'generic/platform=iOS' \
  -configuration Debug -allowProvisioningUpdates -derivedDataPath build build 2>&1 \
  | grep -E "error:|BUILD (SUCCEEDED|FAILED)" || true

APP="build/Build/Products/Debug-iphoneos/KothaLikho.app"
[ -d "$APP" ] || { echo "Build failed"; exit 1; }

DEVICE=$(xcrun devicectl list devices 2>/dev/null | grep iPhone | grep -v -E "unavailable|simulated" | grep -oE "[0-9A-F]{8}-[0-9A-F]{16}" | head -1)
if [ -z "$DEVICE" ]; then
  echo "No iPhone found. Connect it with a cable, unlock it and tap Trust, then run this again."
  exit 1
fi

xcrun devicectl device install app --device "$DEVICE" "$APP"
echo "Installed Kotha Likho on the iPhone."

# Keep a copy outside Documents for the weekly auto-renewal (background jobs can't read Documents).
MIRROR="$HOME/Library/Application Support/KothaLikho/src"
mkdir -p "$MIRROR/Sources" "$MIRROR/iOS"
rsync -a --delete --exclude build --exclude '*.xcodeproj' ../Sources/ "$MIRROR/Sources/"
rsync -a --delete --exclude build --exclude '*.xcodeproj' ./ "$MIRROR/iOS/"
