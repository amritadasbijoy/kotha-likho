#!/bin/bash
# Builds "Kotha Likho.app" into ./dist. Pass "install" to also copy it to /Applications and start it.
set -euo pipefail
cd "$(dirname "$0")"

VERSION="0.2.1"
APP="dist/Kotha Likho.app"
INSTALLED="/Applications/Kotha Likho.app"

swift build -c release 2>&1 | tail -20

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/Kotha "$APP/Contents/MacOS/Kotha"
[ -f Resources/Kotha.icns ] && cp Resources/Kotha.icns "$APP/Contents/Resources/Kotha.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>Kotha Likho</string>
    <key>CFBundleDisplayName</key><string>Kotha Likho</string>
    <key>CFBundleIdentifier</key><string>bd.amrita.kotha</string>
    <key>CFBundleExecutable</key><string>Kotha</string>
    <key>CFBundleIconFile</key><string>Kotha</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$VERSION</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSMicrophoneUsageDescription</key><string>Kotha Likho আপনার কথা শুনে লেখায় রূপান্তর করে।</string>
</dict>
</plist>
PLIST

# Sign with the Apple Development certificate if there is one, so macOS keeps the
# Microphone / Accessibility permissions between rebuilds. Otherwise ad-hoc sign.
IDENTITY=$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')
if [ -n "${IDENTITY:-}" ]; then
    codesign --force --sign "$IDENTITY" "$APP"
else
    codesign --force --sign - "$APP"
fi
codesign --verify --verbose=1 "$APP" 2>&1 | tail -2
echo "Built $APP"

if [ "${1:-}" = "install" ]; then
    pkill -x Kotha 2>/dev/null || true
    sleep 1
    # The app used to be called Kotha.app: move it (never delete it), so macOS keeps its permissions.
    if [ -d "/Applications/Kotha.app" ] && [ ! -d "$INSTALLED" ]; then
        mv "/Applications/Kotha.app" "$INSTALLED"
    fi
    # Update in place (never delete the installed app): deleting it makes macOS forget
    # the Accessibility permission.
    if [ -d "$INSTALLED" ]; then
        cp "$APP/Contents/MacOS/Kotha" "$INSTALLED/Contents/MacOS/Kotha"
        cp "$APP/Contents/Info.plist" "$INSTALLED/Contents/Info.plist"
        mkdir -p "$INSTALLED/Contents/Resources"
        cp "$APP/Contents/Resources/"* "$INSTALLED/Contents/Resources/" 2>/dev/null || true
        if [ -n "${IDENTITY:-}" ]; then codesign --force --sign "$IDENTITY" "$INSTALLED"
        else codesign --force --sign - "$INSTALLED"; fi
    else
        ditto "$APP" "$INSTALLED"
    fi
    rm -rf "$APP"   # keep only one copy on the Mac, or macOS gets confused about permissions
    open "$INSTALLED"
    echo "Installed and started $INSTALLED"
fi
