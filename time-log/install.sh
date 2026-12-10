#!/bin/bash
# Time Log installer.
#   curl -fsSL https://www.pratikrenuse.com/time-log/install.sh | bash
# Installs the app, keeps it running from login, and that is all. The app never sends data anywhere.
set -uo pipefail
SITE="https://www.pratikrenuse.com"
LABEL="com.pratikrenuse.timelog"
fail() { echo; echo "STOPPED: $*"; exit 1; }
[ "$(uname -s)" = "Darwin" ] || fail "Time Log only runs on a Mac."
[ "$(id -u)" -ne 0 ] || fail "Run it without sudo."

echo "Downloading Time Log..."
TMP="$(mktemp -d)"
curl -fL --retry 3 -o "$TMP/TimeLog.zip" "$SITE/time-log/TimeLog.zip" || fail "Could not download the app."
ditto -x -k "$TMP/TimeLog.zip" "$TMP" || fail "Could not unzip the app."
[ -d "$TMP/Time Log.app" ] || fail "The download looks broken. Try again."

DEST="/Applications"; [ -w "$DEST" ] || { DEST="$HOME/Applications"; mkdir -p "$DEST"; }
launchctl bootout "gui/$(id -u)/$LABEL" >/dev/null 2>&1
pkill -x TimeLog >/dev/null 2>&1 && sleep 2
rm -rf "$DEST/Time Log.app"
ditto "$TMP/Time Log.app" "$DEST/Time Log.app" || fail "Could not copy the app into $DEST."
xattr -dr com.apple.quarantine "$DEST/Time Log.app" 2>/dev/null
rm -rf "$TMP"
# A new build has a new signature, so the old permissions are cleared and asked for once more.
tccutil reset Accessibility "$LABEL" >/dev/null 2>&1
tccutil reset AppleEvents "$LABEL" >/dev/null 2>&1

# Keep-alive: starts at login and restarts within seconds if it is ever closed or force quit.
AGENT="$HOME/Library/LaunchAgents/$LABEL.plist"
mkdir -p "$HOME/Library/LaunchAgents"
cat > "$AGENT" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key><array><string>$DEST/Time Log.app/Contents/MacOS/TimeLog</string></array>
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

echo
echo "Time Log is installed and running. Look for the clock in your menu bar."
echo "A setup window opens: allow Accessibility and browser access there."
echo "Everything stays on this Mac."
