# Daily Fuel pipeline

How the 100 Daily Fuel videos in `100days/daily-fuel/videos` were made.

- `sources/` (one folder up): the original downloaded clips. Kept on this Mac only, not pushed to GitHub (see `.gitignore`). Three long ones are split into parts to fit.
- `clean.py`: removes burned-in subtitles, numbers and watermarks (RapidOCR + OpenCV inpaint).
- `render.py`: builds the cream 1080x1920 layout with our captions (IBM Plex; Noto Sans Devanagari for Hindi).
- `tx.py` / `tx_hi.py`: word-level transcripts with faster-whisper (English small, Hindi medium).
- `build_new.py` (days 51 to 88), `build_extra.py` (days 89 to 100), `finish.py` (posters and fuel.json).
- `jobs/`: the chosen segment, headline, speaker and intro for each day. `jobs/map.json` maps n01 to n50 to the source file names. `jobs/dropped.json` lists clips skipped as repeats.
- `transcripts.zip`: the transcripts of the 50 source clips.
- `fonts/`: fonts the renderer needs (copy them to ~/.fonts).

The Screen Time Mac app reads the videos straight from `daily-fuel/videos` when you run `install.sh mac` or `install.sh clips`.
