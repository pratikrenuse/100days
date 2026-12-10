#!/bin/bash
# Installs Safari Block on this Mac. Run from Terminal:
#   sudo bash "/path/to/Safari Block/install.sh"
# It asks for your Mac password once.

if [ "$(id -u)" -ne 0 ]; then exec sudo /bin/bash "$0" "$@"; fi
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DIR="/Library/Application Support/SafariBlock"
LABELS="com.pratikrenuse.safariblock com.pratikrenuse.safariblock.guard"

[ -f "$HERE/safari-block" ] || { echo "STOPPED: safari-block is missing next to install.sh. Keep both files in the same folder."; exit 1; }

# Stop an older copy first so it can be replaced cleanly.
for L in $LABELS; do launchctl bootout "system/$L" 2>/dev/null; done
rm -f "$DIR/removing" "$DIR/paused-until"

mkdir -p "$DIR" /usr/local/bin
cp "$HERE/safari-block" "$DIR/safari-block"
xattr -c "$DIR/safari-block" 2>/dev/null
chown -R root:wheel "$DIR"; chmod 755 "$DIR" "$DIR/safari-block"
ln -sf "$DIR/safari-block" /usr/local/bin/safari-block

/bin/bash "$DIR/safari-block" setup

sleep 1
if pgrep -f "safari-block run" >/dev/null; then
  echo
  echo "Safari Block is ON. Safari will close the moment it opens, on every restart, until you remove it."
  echo "Pause:   sudo safari-block pause 15"
  echo "Remove:  sudo safari-block remove"
else
  echo "STOPPED: the blocker did not start. Send me a screenshot of this window."
  exit 1
fi
