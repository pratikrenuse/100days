import sys, os, json, subprocess, wave
import numpy as np
def load(w):
    with wave.open(w) as f: return np.frombuffer(f.readframes(f.getnframes()), np.int16).astype(np.float32) / 32768.0
from faster_whisper import WhisperModel
model = WhisperModel("small", device="cpu", compute_type="int8", cpu_threads=2)
jobs = []
for k in sorted(os.listdir("src")):
    jobs.append((k[:-4], f"src/{k}", True))
old = "/mnt/user-data/uploads/daily-fuel/videos"
for f in sorted(os.listdir(old)):
    jobs.append(("old_" + f[:2], os.path.join(old, f), False))
for key, path, words in jobs:
    out = f"tx/{key}.json"
    if os.path.exists(out): continue
    wav = f"wav/{key}.wav"
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", path, "-ac", "1", "-ar", "16000", wav], check=True)
    segs, info = model.transcribe(load(wav), word_timestamps=words, vad_filter=True, beam_size=1)
    data = {"lang": info.language, "segments": []}
    for s in segs:
        d = {"start": s.start, "end": s.end, "text": s.text.strip()}
        if words: d["words"] = [{"w": w.word, "s": w.start, "e": w.end} for w in (s.words or [])]
        data["segments"].append(d)
    json.dump(data, open(out, "w"))
    print(key, info.language, len(data["segments"]), flush=True)
print("DONE", flush=True)
