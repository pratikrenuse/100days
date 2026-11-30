import wave, numpy as np, json
from faster_whisper import WhisperModel
m=WhisperModel("medium", device="cpu", compute_type="int8", cpu_threads=2)
for k in ["n03","n09","n12"]:
    with wave.open(f"wav/{k}.wav") as f: a=np.frombuffer(f.readframes(f.getnframes()),np.int16).astype(np.float32)/32768
    segs,info=m.transcribe(a,language="hi",beam_size=1,vad_filter=True,word_timestamps=True)
    d={"lang":"hi","segments":[{"start":s.start,"end":s.end,"text":s.text.strip(),"words":[{"w":w.word,"s":w.start,"e":w.end} for w in s.words]} for s in segs]}
    json.dump(d,open(f"tx/{k}.json","w"),ensure_ascii=False); print(k, " ".join(s["text"] for s in d["segments"]), flush=True)
print("DONE", flush=True)
