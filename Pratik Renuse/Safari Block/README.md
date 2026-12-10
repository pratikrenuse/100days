# Safari Block

Closes Safari the moment it opens, about three times a second, on every Mac you install it on. It has no window, no Dock icon and no Quit option.

## Install (this Mac)

Open Terminal, paste this, press Enter and type your Mac password:

    sudo bash "/Users/pratikrenuse/Documents/GitHub/100days/Pratik Renuse/Safari Block/install.sh"

## Install on another Mac

AirDrop the whole "Safari Block" folder. It lands in Downloads. On that Mac, open Terminal and run:

    sudo bash ~/Downloads/"Safari Block"/install.sh

Keep install.sh and safari-block together in the same folder. Run it with `sudo bash` as shown, not by double-clicking, so macOS doesn't block a file that came over AirDrop.

## Why it is hard to stop

- It runs as two system services owned by root, not as an app. Ending either one in Activity Monitor asks for the admin password, and macOS restarts it within a second.
- The two copies watch each other. If one is stopped with launchctl, the other brings it back within 3 seconds.
- It starts at boot, before anyone logs in, so restarting the Mac doesn't help.
- The files live in system folders that need the admin password to change.
- macOS may show "Background Items Added" once after install. That's normal.

## Commands

    safari-block status              is it on?
    sudo safari-block pause 15       let Safari open for 15 minutes (any number)
    sudo safari-block resume         block again right away
    sudo safari-block remove         uninstall; you have to type "remove safari block"

## Files it creates

- /Library/Application Support/SafariBlock/safari-block (the blocker)
- /Library/LaunchDaemons/com.pratikrenuse.safariblock.plist
- /Library/LaunchDaemons/com.pratikrenuse.safariblock.guard.plist
- /usr/local/bin/safari-block (shortcut for the commands above)
