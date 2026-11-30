"""Posters for every day (540x960 JPEG, a frame at 45%), merged fuel.json, all staged under /mnt/user-data/outputs/df."""
import json, os, shutil, subprocess
OUT = "/mnt/user-data/outputs/df"
os.makedirs(f"{OUT}/videos", exist_ok=True); os.makedirs(f"{OUT}/posters", exist_ok=True)
old = json.load(open("/mnt/user-data/uploads/daily-fuel/fuel.json"))
new = json.load(open("/home/claude/fuel/out_new/fuel_new.json"))
assert [e["n"] for e in old] == list(range(1, 51)), "old fuel.json changed shape"
merged = old + [e for e in new if os.path.exists(f"/home/claude/fuel/out_new/{e['file']}")]
src = {e["file"]: f"/home/claude/fuel/out_old/{e['file']}" for e in old}
src.update({e["file"]: f"/home/claude/fuel/out_new/{e['file']}" for e in new})
missing = [e["file"] for e in merged if not os.path.exists(src[e["file"]])]
assert not missing, f"missing videos: {missing}"
for e in merged:
    v = src[e["file"]]
    shutil.copy(v, f"{OUT}/videos/{e['file']}")
    d = float(subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", v], capture_output=True, text=True).stdout)
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-ss", f"{d * 0.45:.2f}", "-i", v, "-frames:v", "1", "-vf", "scale=540:960",
                    "-q:v", "4", f"{OUT}/posters/{e['n']:02d}.jpg"], check=True)
json.dump(merged, open(f"{OUT}/fuel.json", "w"), indent=1, ensure_ascii=False)
big = [f for f in os.listdir(f"{OUT}/videos") if os.path.getsize(f"{OUT}/videos/{f}") > 24 * 1024 * 1024]
print(len(merged), "days;", "over 24 MB:", big)
