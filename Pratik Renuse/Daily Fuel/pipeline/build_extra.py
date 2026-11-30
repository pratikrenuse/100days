"""Builds Daily Fuel 51 onward from work/new_jobs.json: clean the chosen segment, then render it.
Output: out_extra/NN_Name.mp4 and out_extra/fuel_new.json (entries to append to fuel.json)."""
import json, os, re, subprocess, sys
sys.path.insert(0, "/home/claude/fuel")
from render import render

W = "/home/claude/fuel/work"
OUT = "/home/claude/fuel/out_extra"
os.makedirs(OUT, exist_ok=True); os.makedirs(f"{W}/clean", exist_ok=True)
jobs = json.load(open(f"{W}/extra_jobs.json"))
first = int(sys.argv[1]) if len(sys.argv) > 1 and sys.argv[1].isdigit() else 51

def slug(s):
    s = re.sub(r"[^A-Za-z0-9 ]+", "", s or "").strip()
    return "_".join(s.split()[:5]) or "Daily_Fuel"

entries = []
for i, j in enumerate(jobs):
    no = first + i
    name = slug(j["who"]) if j.get("who") and not j["who"].lower().startswith(("on ", "podcast", "a ", "an ")) else slug(j["headline"])
    out = f"{OUT}/{no:02d}_{name}.mp4"
    entries.append({"n": no, "file": os.path.basename(out), "headline": j["headline"], "who": j.get("who", ""), "intro": j.get("intro", "")})
    if os.path.exists(out): continue
    k, st, en = j["key"], float(j["start"]), float(j["end"])
    cl = f"{W}/clean/{k}.mp4"
    mac = f"/mnt/user-data/uploads/Desktop/Daily Fuel work/clean/{k}.mp4"   # cleaned on the Mac
    if not os.path.exists(cl) and os.path.exists(mac) and os.path.getsize(mac) > 1000: cl = mac
    if not os.path.exists(cl) and "--no-clean" in sys.argv:
        print("waiting for", k, flush=True); continue
    if not os.path.exists(cl):
        subprocess.run(["python3", "/home/claude/fuel/clean.py", "src", f"{W}/src/{k}.mp4", cl + ".tmp.mp4", str(st), str(en)], check=True,
                       stderr=subprocess.DEVNULL)
        os.rename(cl + ".tmp.mp4", cl)
    t = json.load(open(f"{W}/tx/{k}.json"))
    words = [dict(w, s=w["s"] - st, e=w["e"] - st) for s in t["segments"] for w in s.get("words", []) if w["e"] > st and w["s"] < en]
    dur = float(subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", cl], capture_output=True, text=True).stdout)
    render({"src": cl, "start": 0.0, "end": min(en - st, dur), "no": no, "headline": j["headline"], "who": j.get("who", ""),
            "words": words, "lang": j.get("lang", "en")}, out + ".tmp.mp4")
    os.rename(out + ".tmp.mp4", out)
    print("done", no, k, flush=True)
json.dump(entries, open(f"{OUT}/fuel_new.json", "w"), indent=1, ensure_ascii=False)
print("ALLDONE", flush=True)
