#!/bin/bash
# Safari Block installer. Closes Safari the moment it opens, on every boot, until you remove it.
# Install:  curl -fsSL https://www.pratikrenuse.com/safari-block/install.sh | sudo bash
# Or, from the downloaded folder:  sudo bash install.sh

if [ "$(id -u)" -ne 0 ]; then
  if [ -f "$0" ]; then exec sudo /bin/bash "$0" "$@"; fi
  echo "Run it with sudo:  curl -fsSL https://www.pratikrenuse.com/safari-block/install.sh | sudo bash"; exit 1
fi
[ "$(uname -s)" = "Darwin" ] || { echo "Safari Block only runs on a Mac."; exit 1; }

DIR="/Library/Application Support/SafariBlock"
LABELS="com.pratikrenuse.safariblock com.pratikrenuse.safariblock.guard"

# Stop an older copy first so it can be replaced cleanly.
for L in $LABELS; do launchctl bootout "system/$L" 2>/dev/null; done
rm -f "$DIR/removing" "$DIR/paused-until"
mkdir -p "$DIR" /usr/local/bin

cat > "$DIR/safari-block" <<'SAFARIBLOCK_EOF'
#!/bin/bash
# Safari Block: closes Safari the moment it opens, about 3 times a second.
# Runs as two system services that watch each other. No window, no Quit, no Dock icon.
#
#   safari-block status              show whether it is on
#   sudo safari-block pause 15       let Safari open for 15 minutes (any number)
#   sudo safari-block resume         block again right away
#   sudo safari-block remove         uninstall completely (asks you to type a phrase)

DIR="/Library/Application Support/SafariBlock"
SCRIPT="$DIR/safari-block"
PAUSE="$DIR/paused-until"
REMOVING="$DIR/removing"
LABELS="com.pratikrenuse.safariblock com.pratikrenuse.safariblock.guard"
# Matches the Safari app itself (wherever macOS keeps it), not the shared web engine other apps use.
MATCH='/Safari( Technology Preview)?\.app/Contents/MacOS/Safari'

plist_path() { echo "/Library/LaunchDaemons/$1.plist"; }

write_plist() {
  local L="$1" P; P="$(plist_path "$L")"
  cat > "$P" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$L</string>
  <key>ProgramArguments</key>
  <array><string>/bin/bash</string><string>$SCRIPT</string><string>run</string><string>$L</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>ThrottleInterval</key><integer>1</integer>
</dict>
</plist>
PLIST
  chown root:wheel "$P"; chmod 644 "$P"
}

load() {
  local L="$1"
  [ -f "$(plist_path "$L")" ] || write_plist "$L"
  launchctl enable "system/$L" 2>/dev/null
  launchctl bootstrap system "$(plist_path "$L")" 2>/dev/null
}

paused() {
  [ -f "$PAUSE" ] || return 1
  local until; until="$(tr -cd '0-9' < "$PAUSE" 2>/dev/null)"
  [ -n "$until" ] && [ "$(date +%s)" -lt "$until" ]
}

need_root() {
  if [ "$(id -u)" -ne 0 ]; then echo "This needs your Mac password. Run: sudo safari-block $*"; exit 1; fi
}

case "${1:-status}" in
  run)
    ME="${2:-}"; n=0
    while true; do
      [ -f "$REMOVING" ] && exit 0
      paused || pkill -9 -f "$MATCH" 2>/dev/null
      n=$((n + 1))
      if [ $n -ge 10 ]; then   # every 3 seconds: bring back the other copy if it was stopped
        n=0
        for L in $LABELS; do
          [ "$L" = "$ME" ] && continue
          launchctl print "system/$L" >/dev/null 2>&1 || load "$L"
        done
      fi
      sleep 0.3
    done
    ;;
  setup)
    need_root setup
    for L in $LABELS; do write_plist "$L"; load "$L"; launchctl kickstart -k "system/$L" 2>/dev/null; done
    ;;
  pause)
    need_root pause "${2:-15}"
    M="$(echo "${2:-15}" | tr -cd '0-9')"; [ -z "$M" ] && M=15
    echo $(( $(date +%s) + M * 60 )) > "$PAUSE"
    echo "Paused. Safari can open until $(date -r $(( $(date +%s) + M * 60 )) '+%H:%M'). It closes again after that."
    ;;
  resume)
    need_root resume
    rm -f "$PAUSE"; pkill -9 -f "$MATCH" 2>/dev/null
    echo "Blocking again. Safari closes the moment it opens."
    ;;
  remove)
    need_root remove
    echo "This removes Safari Block from this Mac."
    printf 'Type  remove safari block  to confirm: '
    read -r A
    [ "$A" = "remove safari block" ] || { echo "Not removed. Safari is still blocked."; exit 1; }
    touch "$REMOVING"
    for L in $LABELS; do launchctl bootout "system/$L" 2>/dev/null; rm -f "$(plist_path "$L")"; done
    rm -f /usr/local/bin/safari-block
    rm -rf "$DIR"
    echo "Removed. Safari opens normally again on this Mac."
    ;;
  status|*)
    if pgrep -f "safari-block run" >/dev/null 2>&1; then
      if paused; then echo "Installed, PAUSED until $(date -r "$(tr -cd '0-9' < "$PAUSE")" '+%H:%M')."
      else echo "ON. Safari closes the moment it opens ($(pgrep -f 'safari-block run' | wc -l | tr -d ' ') watchers running)."; fi
    else
      echo "Not running on this Mac."
    fi
    ;;
esac
SAFARIBLOCK_EOF

chown -R root:wheel "$DIR"; chmod 755 "$DIR" "$DIR/safari-block"
ln -sf "$DIR/safari-block" /usr/local/bin/safari-block
/bin/bash "$DIR/safari-block" setup
pkill -9 -f '/Safari( Technology Preview)?\.app/Contents/MacOS/Safari' 2>/dev/null

sleep 1
if pgrep -f "safari-block run" >/dev/null; then
  echo
  echo "Safari Block is ON. Safari closes the moment it opens, including after every restart, until you remove it."
  echo "Check:   safari-block status"
  echo "Pause:   sudo safari-block pause 15"
  echo "Remove:  sudo safari-block remove"
else
  echo "STOPPED: the blocker did not start. Take a screenshot of this window."
  exit 1
fi
