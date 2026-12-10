# Time Log

Sidhant's screen-time tracker for his Mac. A separate app from Pratik's Screen Time: separate code, separate app ID (`com.pratikrenuse.timelog`), and no connection to it.

## What it does

- Every 2 seconds it records the app in front, the window title, and in Chrome, Safari, Arc, Brave, Edge, Vivaldi or Opera the website, page title and address. Each new page, video, document or chat gets its own line.
- Time counts whenever the screen is on and unlocked. Time with no keyboard or mouse input for over a minute is kept separately as idle.
- It also records unlocks, app launches and the number of open browser tabs.
- Addresses keep only search terms and video ids; everything else after ? and # is dropped. Banking, payment, tax, password and sign-in pages are saved only as "Private".
- No tiers, no videos, no nudges, no emails, no daily summary.

## Where the data lives

One SQLite file on his Mac: `~/Library/Application Support/TimeLog/timelog.sqlite`. The app makes no network calls, and the dashboard page blocks all network access. One year of history is kept.

## Dashboard

Menu bar clock, then Open dashboard (Cmd+D). Today, yesterday, 7 days, 30 days or any date:
- Screen time, websites, pages, apps, switches, unlocks, longest stretch
- Plain-language patterns: biggest time sinks, busiest hour, checking habits, what leads into video and social media, idle time, late night use
- Minute-by-minute timeline, by hour, by type, day by day, weekday and hour heat map
- Every website with every page (time, visits, time per visit, quick visits)
- Apps with their top windows, YouTube videos and Shorts, every search, browsers
- The full log with a filter, and CSV export

## Always on

No Quit option, Cmd+Q is refused. A keep-alive agent starts it at login and restarts it within 5 seconds if it is force quit.

## Publish a new version

On Pratik's Mac: `bash "/Users/pratikrenuse/Documents/GitHub/100days/Pratik Renuse/Time Log/publish-web.sh"`, then commit and push. This builds `100days/time-log/TimeLog.zip`. It does not install anything on Pratik's Mac.

## Install (on Sidhant's Mac)

`curl -fsSL https://www.pratikrenuse.com/time-log/install.sh | bash`, or open https://www.pratikrenuse.com/time-log/

## Remove

`launchctl bootout gui/$(id -u)/com.pratikrenuse.timelog && rm ~/Library/LaunchAgents/com.pratikrenuse.timelog.plist`, then delete Time Log from Applications. The data file stays until its folder is deleted.
