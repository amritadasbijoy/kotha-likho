#!/bin/bash
# (The Mac runs a copy of this from ~/Library/Application Support/KothaLikho/src, because
#  background jobs may not open the Documents folder. install.sh refreshes that copy.)
# Keeps Kotha Likho working on the iPhone with a free Apple account.
# A free account's app signature lasts 7 days. The Mac runs this every few hours (LaunchAgent);
# when the signature has 2 days or less left and the iPhone is on the same Wi-Fi, it makes a
# fresh signature and installs the app again. Settings and the API key on the phone are kept.
#   ./auto-reinstall.sh          check, and renew only when needed
#   ./auto-reinstall.sh --force  renew now
set -uo pipefail
export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
cd "$(dirname "$0")"
LOG="$HOME/Library/Logs/KothaLikho-reinstall.log"
log() { echo "$(date '+%Y-%m-%d %H:%M') $*" >> "$LOG"; }
notify() { osascript -e "display notification \"$1\" with title \"Kotha Likho\"" >/dev/null 2>&1 || true; }

APP="build/Build/Products/Debug-iphoneos/KothaLikho.app"
PROFILES="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
OLD="$HOME/Library/Developer/Xcode/UserData/KothaLikho-old-profiles"

# Days left on the newest free profile Xcode made for this app.
days_left() {
  local best=0 f exp e
  for f in "$PROFILES"/*.mobileprovision; do
    [ -f "$f" ] || continue
    security cms -D -i "$f" 2>/dev/null | grep -q "com.amritatechworks.kothalikho" || continue
    exp=$(security cms -D -i "$f" 2>/dev/null | plutil -extract ExpirationDate raw - 2>/dev/null) || continue
    e=$(date -j -u -f "%Y-%m-%dT%H:%M:%SZ" "$exp" +%s 2>/dev/null) || continue
    [ "$e" -gt "$best" ] && best=$e
  done
  echo $(( (best - $(date -u +%s)) / 86400 ))
}

LEFT=$(days_left)
if [ "${1:-}" != "--force" ] && [ "$LEFT" -gt 2 ]; then
  exit 0   # nothing to do yet
fi

DEVICE=$(xcrun devicectl list devices 2>/dev/null | grep iPhone | grep -v -E "unavailable|simulated" | grep -oE "[0-9A-F]{8}-[0-9A-F]{16}" | head -1)
if [ -z "$DEVICE" ]; then
  log "renewal needed ($LEFT days left) but iPhone not reachable"
  [ "$LEFT" -le 1 ] && notify "অ্যাপ নবায়ন দরকার: iPhone Mac-এর একই Wi-Fi-তে আনুন ও আনলক রাখুন"
  exit 0
fi

# Put this app's old free profiles aside (not deleted) so Xcode makes fresh 7-day ones.
mkdir -p "$OLD"
for f in "$PROFILES"/*.mobileprovision; do
  [ -f "$f" ] || continue
  if security cms -D -i "$f" 2>/dev/null | grep -q "com.amritatechworks.kothalikho"; then mv "$f" "$OLD/"; fi
done
rm -rf "build/Build/Products/Debug-iphoneos"

if ./install.sh >> "$LOG" 2>&1; then
  log "renewed and installed, signature now $(days_left) days"
  notify "iPhone-এ অ্যাপ নবায়ন হয়েছে। অ্যাপ খুলে সেশন চালু করুন।"
else
  log "renewal FAILED (see above)"
  notify "iPhone অ্যাপ নবায়ন ব্যর্থ হয়েছে। Claude-কে জানান।"
fi
