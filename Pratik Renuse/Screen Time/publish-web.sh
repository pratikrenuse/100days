#!/bin/bash
# Builds the Mac app for any Mac (Apple Silicon and Intel) and puts it on pratikrenuse.com/screen-time/.
# Run on this Mac:  bash "/Users/pratikrenuse/Documents/GitHub/100days/Pratik Renuse/Screen Time/publish-web.sh"
# Then commit and push in GitHub Desktop. The device key is NOT in the build; the installer asks for it.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WEB="$(cd "$HERE/../.." && pwd)/screen-time"
OUT="$HERE/build/web"
fail() { echo; echo "STOPPED: $*"; exit 1; }

xcrun --find swiftc >/dev/null 2>&1 || { xcode-select --install >/dev/null 2>&1; fail "Install Apple's developer tools from the window that opened, then run this again."; }
rm -rf "$OUT"; mkdir -p "$OUT"
APP="$OUT/Screen Time.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$HERE/mac/Info.plist" "$APP/Contents/Info.plist"
cp "$HERE/dashboard/index.html" "$APP/Contents/Resources/dashboard.html"
iconutil -c icns "$HERE/mac/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns" || fail "Could not build the app icon."
cp "$HERE/mac/menubar.png" "$HERE/mac/menubar@2x.png" "$APP/Contents/Resources/"
for ARCH in arm64 x86_64; do
  echo "Building for $ARCH..."
  xcrun swiftc -O -target "${ARCH}-apple-macos13.0" -o "$OUT/ScreenTime-$ARCH" "$HERE"/mac/Sources/*.swift \
    -framework AppKit -framework WebKit -framework CoreLocation -framework CoreWLAN \
    -framework UserNotifications -framework ServiceManagement -framework ApplicationServices \
    -framework AVFoundation -framework AVKit -lsqlite3 || fail "The app did not compile for $ARCH. Send me this window."
done
lipo -create -output "$APP/Contents/MacOS/ScreenTime" "$OUT/ScreenTime-arm64" "$OUT/ScreenTime-x86_64" || fail "Could not join the two builds."
codesign --force --deep --sign - "$APP" || fail "Could not sign the app."
mkdir -p "$WEB"
rm -f "$WEB/ScreenTime.zip"
ditto -c -k --keepParent "$APP" "$WEB/ScreenTime.zip" || fail "Could not zip the app."
echo
echo "Done: $WEB/ScreenTime.zip ($(du -h "$WEB/ScreenTime.zip" | cut -f1))"
echo "Now commit and push in GitHub Desktop."
