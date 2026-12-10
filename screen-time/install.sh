#!/bin/bash
# Screen Time installer for another Mac.
#   curl -fsSL https://www.pratikrenuse.com/screen-time/install.sh | bash
# Local only: this Mac keeps its own data and never sends anything to any server.
set -uo pipefail
SITE="https://www.pratikrenuse.com"
LABEL="com.pratikrenuse.screentime"
fail() { echo; echo "STOPPED: $*"; exit 1; }
[ "$(uname -s)" = "Darwin" ] || fail "Screen Time only runs on a Mac."
[ "$(id -u)" -ne 0 ] || fail "Run it without sudo."

echo "Downloading Screen Time..."
TMP="$(mktemp -d)"
curl -fL --retry 3 -o "$TMP/ScreenTime.zip" "$SITE/screen-time/ScreenTime.zip" || fail "Could not download the app."
ditto -x -k "$TMP/ScreenTime.zip" "$TMP" || fail "Could not unzip the app."
[ -d "$TMP/Screen Time.app" ] || fail "The download looks broken. Try again."

DEST="/Applications"; [ -w "$DEST" ] || { DEST="$HOME/Applications"; mkdir -p "$DEST"; }
launchctl bootout "gui/$(id -u)/$LABEL" >/dev/null 2>&1
pkill -x ScreenTime >/dev/null 2>&1 && sleep 2
rm -rf "$DEST/Screen Time.app"
ditto "$TMP/Screen Time.app" "$DEST/Screen Time.app" || fail "Could not copy the app into $DEST."
xattr -dr com.apple.quarantine "$DEST/Screen Time.app" 2>/dev/null
rm -rf "$TMP"
tccutil reset Accessibility "$LABEL" >/dev/null 2>&1
tccutil reset AppleEvents "$LABEL" >/dev/null 2>&1
defaults delete "$LABEL" token >/dev/null 2>&1
defaults write "$LABEL" local_only -bool true

# Keep-alive: starts at login and restarts within seconds if it is ever closed or force quit.
AGENT="$HOME/Library/LaunchAgents/$LABEL.plist"
mkdir -p "$HOME/Library/LaunchAgents"
cat > "$AGENT" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key><array><string>$DEST/Screen Time.app/Contents/MacOS/ScreenTime</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>ThrottleInterval</key><integer>5</integer>
  <key>ProcessType</key><string>Interactive</string>
  <key>LimitLoadToSessionType</key><string>Aqua</string>
</dict>
</plist>
PLIST
launchctl bootstrap "gui/$(id -u)" "$AGENT" || fail "Could not set up the keep-alive."
launchctl kickstart -k "gui/$(id -u)/$LABEL" >/dev/null 2>&1

# The video clips download in the background (about 800 MB); nudges use them as they arrive.
CLIPS="$HOME/Library/Application Support/ScreenTime/Clips"
mkdir -p "$CLIPS"
nohup /bin/bash -c '
  C="$1"; S="$2"
  curl -fsL --retry 3 -o "$C/fuel.json" "$S/daily-fuel/fuel.json" || exit 0
  grep -o "\"file\": *\"[^\"]*\"" "$C/fuel.json" | sed "s/.*\"\\([^\"]*\\)\"$/\\1/" | while read -r F; do
    [ -s "$C/$F" ] && continue
    curl -fsL --retry 3 -o "$C/$F.part" "$S/daily-fuel/videos/$F" && mv "$C/$F.part" "$C/$F"
  done
' _ "$CLIPS" "$SITE" >/dev/null 2>&1 &
disown 2>/dev/null

echo
echo "Screen Time is installed and running, local only. Click the time in your menu bar to see today."
echo "When macOS asks, allow Accessibility, Automation and Notifications for Screen Time."
echo "The video clips are downloading in the background."
