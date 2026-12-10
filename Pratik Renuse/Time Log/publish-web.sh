#!/bin/bash
# Builds Time Log for any Mac (Apple Silicon and Intel) and puts it on pratikrenuse.com/time-log/.
# Run on your Mac:  bash "/Users/pratikrenuse/Documents/GitHub/100days/Pratik Renuse/Time Log/publish-web.sh"
# Then commit and push in GitHub Desktop. It does NOT install anything on your Mac.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WEB="$(cd "$HERE/../.." && pwd)/time-log"
OUT="$HERE/build"
fail() { echo; echo "STOPPED: $*"; exit 1; }

xcrun --find swiftc >/dev/null 2>&1 || { xcode-select --install >/dev/null 2>&1; fail "Install Apple's developer tools from the window that opened, then run this again."; }
rm -rf "$OUT"; mkdir -p "$OUT"
APP="$OUT/Time Log.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$HERE/mac/Info.plist" "$APP/Contents/Info.plist"
cp "$HERE/dashboard/index.html" "$APP/Contents/Resources/dashboard.html"
iconutil -c icns "$HERE/mac/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns" || fail "Could not build the app icon."
for ARCH in arm64 x86_64; do
  echo "Building for $ARCH..."
  xcrun swiftc -O -target "${ARCH}-apple-macos13.0" -o "$OUT/TimeLog-$ARCH" "$HERE"/mac/Sources/*.swift \
    -framework AppKit -framework WebKit -framework ApplicationServices -lsqlite3 \
    || fail "The app did not compile for $ARCH. Send me this window."
done
lipo -create -output "$APP/Contents/MacOS/TimeLog" "$OUT/TimeLog-arm64" "$OUT/TimeLog-x86_64" || fail "Could not join the two builds."
codesign --force --deep --sign - "$APP" || fail "Could not sign the app."
mkdir -p "$WEB"
rm -f "$WEB/TimeLog.zip"
ditto -c -k --keepParent "$APP" "$WEB/TimeLog.zip" || fail "Could not zip the app."
echo
echo "Done: $WEB/TimeLog.zip ($(du -h "$WEB/TimeLog.zip" | cut -f1))"
echo "Now commit and push in GitHub Desktop. Then Sidhant can install it from https://www.pratikrenuse.com/time-log/"
