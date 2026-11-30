"""Daily Fuel clip renderer, matching the original 50 (no-name version).
Usage: python3 render.py job.json out.mp4
job: {"src", "start", "end", "no", "headline", "who", "words": [{"w","s","e"}] (seconds in source time)}
"""
import json, sys, os, subprocess, tempfile, textwrap
from PIL import Image, ImageDraw, ImageFont

F = os.path.expanduser("~/.fonts")
BG, INK, INK4, GOLD, TRACK = (246, 242, 241), (26, 21, 18), (120, 110, 102), (140, 106, 24), (221, 214, 206)
W, H = 1080, 1920
FX, FY, FW, FH, R = 72, 590, 936, 1050, 24

def font(name, size):
    return ImageFont.truetype(os.path.join(F, name), size)

def spaced(d, xy, text, fnt, fill, spacing):
    x, y = xy
    for ch in text:
        d.text((x, y), ch, font=fnt, fill=fill)
        x += d.textlength(ch, font=fnt) + spacing
    return x

def wrap(d, text, fnt, width):
    words, lines, cur = text.split(), [], ""
    for w in words:
        t = (cur + " " + w).strip()
        if d.textlength(t, font=fnt) <= width: cur = t
        else: lines.append(cur); cur = w
    if cur: lines.append(cur)
    return lines

def background(job, path):
    im = Image.new("RGB", (W, H), BG)
    d = ImageDraw.Draw(im)
    lab = font("IBMPlexSans-Medium.ttf", 26)
    # Label: short gold rule, DAILY FUEL, a dot, NO. XX, letterspaced like the originals.
    d.rectangle((72, 168, 115, 170), fill=GOLD)
    spaced(d, (135, 151), "DAILY FUEL", lab, GOLD, 6.2)  # no episode number: clips also play in random order
    hf = font("IBMPlexSerif-Light.ttf", 60)
    lines = wrap(d, job["headline"], hf, FW)
    y = 226
    for ln in lines[:3]:
        d.text((72, y), ln, font=hf, fill=INK)
        y += 81
    d.text((72, y + 2), job.get("who", ""), font=font("IBMPlexSans-Regular.ttf", 26), fill=INK4)
    d.rectangle((FX, 1662, FX + FW - 1, 1665), fill=TRACK)
    im.save(path)
    mask = Image.new("L", (FW, FH), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, FW - 1, FH - 1), radius=R, fill=255)
    mask.save(path.replace(".png", "_mask.png"))
    return len(lines)

def ass_time(t):
    t = max(t, 0)
    h, m, s = int(t // 3600), int(t % 3600 // 60), t % 60
    return f"{h}:{m:02d}:{s:05.2f}"

def captions(job, path):
    st, en = job["start"], job["end"]
    ws = [w for w in job["words"] if w["e"] > st and w["s"] < en and w["w"].strip()]
    for w in ws:
        w["s"], w["e"] = max(w["s"], st) - st, min(w["e"], en) - st
        w["t"] = w["w"].strip().replace("—", " ").replace("–", " ")
        if job.get("lang", "en") != "hi": w["t"] = w["t"].upper()
    # Chunks of up to 3 words, broken early at sentence ends or pauses.
    chunks, cur = [], []
    for i, w in enumerate(ws):
        cur.append(w)
        nxt = ws[i + 1] if i + 1 < len(ws) else None
        end_sentence = w["t"][-1:] in ".?!,।"
        gap = nxt is not None and nxt["s"] - w["e"] > 0.45
        if len(cur) == 3 or end_sentence or gap or nxt is None:
            chunks.append(cur); cur = []
    head = """[Script Info]
ScriptType: v4.00+
PlayResX: 1080
PlayResY: 1920
WrapStyle: 2

[V4+ Styles]
Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding
Style: Cap,IBM Plex Sans,66,&H0012151A,&H0012151A,&H00000000,&H00000000,-1,0,0,0,100,100,2,0,1,0,0,5,72,72,0,1

[Events]
Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
"""
    ev = []
    for ci, ch in enumerate(chunks):
        c_end = chunks[ci + 1][0]["s"] if ci + 1 < len(chunks) else min(ch[-1]["e"] + 0.6, en - st)
        c_end = min(c_end, ch[-1]["e"] + 1.2)
        for wi, w in enumerate(ch):
            s = ch[0]["s"] if wi == 0 else w["s"]
            e = ch[wi + 1]["s"] if wi + 1 < len(ch) else c_end
            if e - s < 0.02: continue
            parts = []
            for wj, x in enumerate(ch):
                t = x["t"].replace("{", "").replace("}", "")
                parts.append("{\\c&H186A8C&}" + t + "{\\c&H12151A&}" if wj == wi else t)
            fad = "{\\fad(%d,%d)}" % (80 if wi == 0 else 0, 80 if wi == len(ch) - 1 else 0)
            ev.append(f"Dialogue: 0,{ass_time(s)},{ass_time(e)},Cap,,0,0,0,,{{\\pos(540,1728)}}{fad}{' '.join(parts)}")
    if job.get("lang") == "hi":
        head = head.replace("Style: Cap,IBM Plex Sans,66,", "Style: Cap,Noto Sans Devanagari,64,")
    open(path, "w").write(head + "\n".join(ev) + "\n")

def render(job, out):
    tmp = tempfile.mkdtemp()
    bg, ass = os.path.join(tmp, "bg.png"), os.path.join(tmp, "cap.ass")
    background(job, bg)
    captions(job, ass)
    dur = job["end"] - job["start"]
    fc = (
        f"[1:v]scale={FW}:{FH}:force_original_aspect_ratio=increase,crop={FW}:{FH},setsar=1,fps=30,format=rgba[v];"
        f"[2:v]format=gray,scale={FW}:{FH}[m];[v][m]alphamerge[vr];"
        f"[0:v][vr]overlay={FX}:{FY}:shortest=1[a];"
        # Progress: a gold strip slides in from the left; a cream patch hides it left of the frame.
        f"color=c=0x8C6A18:s={FW}x4:r=30[g];[a][g]overlay=x='{FX}-{FW}+{FW}*t/{dur:.3f}':y=1662:shortest=1[b];"
        f"color=c=0xF6F2F1:s={FX}x4:r=30[c];[b][c]overlay=x=0:y=1662:shortest=1,"
        f"subtitles={ass}:fontsdir={F},format=yuv420p[out]"
    )
    cmd = ["ffmpeg", "-v", "error", "-y", "-loop", "1", "-framerate", "30", "-t", f"{dur:.3f}", "-i", bg,
           "-ss", f"{job['start']:.3f}", "-t", f"{dur:.3f}", "-i", job["src"],
           "-loop", "1", "-t", f"{dur:.3f}", "-i", bg.replace(".png", "_mask.png"),
           "-filter_complex", fc, "-map", "[out]", "-map", "1:a?",
           "-af", f"afade=t=in:d=0.15,afade=t=out:st={max(dur - 0.3, 0):.3f}:d=0.3",
           "-c:v", "libx264", "-preset", "veryfast", "-crf", "21", "-r", "30", "-c:a", "aac", "-b:a", "160k",
           "-movflags", "+faststart", "-t", f"{dur:.3f}", out]
    subprocess.run(cmd, check=True)

if __name__ == "__main__":
    render(json.load(open(sys.argv[1])), sys.argv[2])
