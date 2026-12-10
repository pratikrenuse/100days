# Screen Time

Private screen-time tracker for Pratik's Mac and Android phone. Internal only, not for release.

## What is here

- `install.sh` builds and installs the Mac app, then builds the Android app. Run it from Terminal:
  `bash "/Users/pratikrenuse/Documents/GitHub/100days/Pratik Renuse/Screen Time/install.sh"`
  Use `install.sh mac` or `install.sh android` to build only one of them.
- `mac/` is the Mac menu bar app (Swift). It tracks the front app, the window title and the open website in Chrome, Safari, Arc, Brave, Edge, Vivaldi and Opera. It counts every second the screen is on and unlocked.
- `android/` is the phone app (Java). It reads Android's usage log for app time and the browser address bar for websites, through the Accessibility permission.
- `dashboard/index.html` is the dashboard. Both apps ship it inside and open it with their device key. You can also open the file in a browser and sign in with the dashboard password.
- `backend/` is the Supabase Edge Function `screentime` and the database tables. Both are already deployed to the Supabase project `spymrfgkwfjrcealulfh`.

## Secrets

`.secrets/` holds the device key, the dashboard password and the Android signing key. It is listed in `.gitignore`, so it never reaches GitHub. Keep the signing key: without it, a new Android build cannot update the installed app.

## How the data flows

Mac app and phone app keep a local queue, then upload sessions to the `screentime` function every 1 to 5 minutes. Limits are set in the dashboard and reach both devices within 2 minutes. A limit counts the Mac and the phone together, and a website limit also covers its phone app (youtube.com covers the YouTube app).

## Always on

The Mac app has no Quit option and refuses Cmd+Q. A keep-alive agent (`~/Library/LaunchAgents/com.pratikrenuse.screentime.plist`, set up by `install.sh`) starts it at login and restarts it within 5 seconds if it is force quit. Only a logout, restart or shutdown closes it.

To remove it for good, run in Terminal:
`launchctl bootout gui/$(id -u)/com.pratikrenuse.screentime && rm ~/Library/LaunchAgents/com.pratikrenuse.screentime.plist`
then delete Screen Time from Applications.

## Video nudges (added 30 Nov 2026)

- Every minute (changed 10 Dec 2026): 1 minute on LinkedIn, Facebook, YouTube, Netflix, any other feed, video, news or shopping site, or any time sink found in the last 7 days, plays a clip. While you stay on time wasters, the next clip plays 1 minute after the last one closes. Hopping between time wasters keeps the clock running; going back to real work resets it. Checked every 2 seconds. Ads Manager and the Ad Library never count. Mail, calendar and chat count as wasted in the reports but do not play a clip.
- There is no "5 more minutes" button any more. The 30 minute wasted step still plays a clip while a time waster is in front, and stays a plain notification while you work.
- No clip during or within 3 minutes of a Meet, Zoom, Teams or FaceTime call.
- Clips live in `~/Library/Application Support/ScreenTime/Clips`. `install.sh` copies the Daily Fuel videos (`100days/daily-fuel/videos`) and anything in `Screen Time/clips` (with an optional `clips.json` of {file, headline, who}). Run `install.sh clips` to add new clips without rebuilding. No clip repeats until every clip has played.
- After the clip, a "Build next" card shows one step from the build queue (`st_build_queue` in the database, ranked by money then progress). "Start building" copies a ready prompt and opens Claude.
- Every clip and its outcome (back, snooze, build, closed, seconds until you were back on real work) is saved to `st_nudges` through the database call `st_device_videos`, checked against the device key. Time sinks and the build queue come from `st_device_feed`.
- The daily time-log email reads `st_patterns(user, day)` for its Patterns card: biggest leak, doorways, Facebook streak, Claude drift, building, danger hours, video results, and on Sundays the week.
