"""Removes burned-in subtitles, titles and watermarks from a video by detecting text and inpainting it.
Old Daily Fuel finals: python3 clean.py old IN.mp4 OUT.mp4
  cleans only the clip frame (936x1050 at 72,590) and hides the "NO. XX" in the label; our captions stay.
New sources:           python3 clean.py src IN.mp4 OUT.mp4 START END
  cleans the whole picture between START and END seconds (output starts at 0).
"""
import sys, subprocess, cv2, numpy as np
from rapidocr_onnxruntime import RapidOCR

ENG = RapidOCR()
STEP = 15          # detect every 6th frame (5 times a second at 30 fps)
SCALE = 0.5       # detection runs on a smaller copy for speed
PAD = 7

def boxes(img, scale=None):
    scale = scale or SCALE
    small = cv2.resize(img, None, fx=scale, fy=scale, interpolation=cv2.INTER_AREA)
    res, _ = ENG(small, use_det=True, use_cls=False, use_rec=False)
    out = []
    for b in res or []:
        pts = np.array(b[0] if isinstance(b, (list, tuple)) and len(b) == 3 else b, dtype=np.float32) / scale
        out.append(pts.astype(np.int32))
    return out

def mask_for(img, bxs):
    """Masks the letters inside each text box (bright or dark strokes plus their outline), not the whole box."""
    H, W = img.shape[:2]
    m = np.zeros((H, W), np.uint8)
    gray = cv2.cvtColor(img, cv2.COLOR_BGR2GRAY)
    k = cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (17, 17))
    for p in bxs:
        x, y, w, h = cv2.boundingRect(p)
        x0, y0, x1, y1 = max(x - PAD, 0), max(y - PAD, 0), min(x + w + PAD, W), min(y + h + PAD, H)
        g = gray[y0:y1, x0:x1]
        if g.size == 0: continue
        med = float(np.median(g))
        # Letters are the pixels far from the box's typical tone: white text on video, or dark text on light.
        strokes = (np.abs(g.astype(np.int16) - med) > 40).astype(np.uint8) * 255
        if strokes.mean() < 2:  # nothing stands out: fall back to the whole box
            strokes[:] = 255
        m[y0:y1, x0:x1] |= cv2.dilate(strokes, k)
    return m

def clean_frames(frames_iter, fps):
    """Yields cleaned frames. Each frame's mask is the union of the detections just before and after it."""
    buf, prev_mask, static = [], None, None
    seen = 0
    hits = None
    for i, f in enumerate(frames_iter):
        buf.append(f)
        if i % STEP == 0:
            full = i % 90 == 0
            # Every 3 seconds a full-size pass, so small watermark text is caught too.
            m = mask_for(f, boxes(f, 1.0 if full else None))
            if full:
                # Text in the same place on most full-size passes is a watermark: keep it masked always.
                hits = m.astype(np.float32) / 255 if hits is None else hits + m.astype(np.float32) / 255
                seen += 1
                static = ((hits / seen) > 0.5).astype(np.uint8) * 255 if seen >= 2 else m
            cur = m if static is None else cv2.bitwise_or(m, static)
            both = cur if prev_mask is None else cv2.bitwise_or(prev_mask, cur)
            for g in buf:
                yield inpaint(g, both)
            buf, prev_mask = [], cur
    for g in buf:
        yield inpaint(g, prev_mask if prev_mask is not None else np.zeros(g.shape[:2], np.uint8))

def inpaint(f, m):
    if m is None or not m.any(): return f
    # Work only on the area around the text: much faster than the whole frame.
    ys, xs = np.nonzero(m)
    y0, y1 = max(ys.min() - 12, 0), min(ys.max() + 13, f.shape[0])
    x0, x1 = max(xs.min() - 12, 0), min(xs.max() + 13, f.shape[1])
    out = f.copy()
    out[y0:y1, x0:x1] = cv2.inpaint(f[y0:y1, x0:x1], m[y0:y1, x0:x1], 4, cv2.INPAINT_TELEA)
    return out

def ffmpeg_writer(w, h, fps, out, audio_src, ss=None, t=None):
    a = ["-i", audio_src] if ss is None else ["-ss", f"{ss:.3f}", "-t", f"{t:.3f}", "-i", audio_src]
    return subprocess.Popen(["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "bgr24", "-s", f"{w}x{h}", "-r", str(fps),
                             "-i", "-"] + a + ["-map", "0:v", "-map", "1:a?", "-c:v", "libx264", "-preset", "veryfast", "-crf", "18",
                             "-pix_fmt", "yuv420p", "-c:a", "copy" if ss is None else "aac", "-shortest", out], stdin=subprocess.PIPE)

def run_old(inp, out):
    cap = cv2.VideoCapture(inp)
    fps = cap.get(cv2.CAP_PROP_FPS) or 30
    X, Y, W, H = 72, 590, 936, 1050
    full = []
    def regions():
        while True:
            ok, f = cap.read()
            if not ok: return
            full.append(f)
            yield f[Y:Y + H, X:X + W].copy()
    wr = ffmpeg_writer(1080, 1920, fps, out, inp)
    for k, r in enumerate(clean_frames(regions(), fps)):
        f = full.pop(0)
        f[Y:Y + H, X:X + W] = r
        f[146:192, 330:620] = (241, 242, 246)  # hide "· NO. XX" (BGR of the cream background)
        wr.stdin.write(f.tobytes())
    wr.stdin.close(); wr.wait()

def run_src(inp, out, start, end):
    cap = cv2.VideoCapture(inp)
    fps = cap.get(cv2.CAP_PROP_FPS) or 30
    cap.set(cv2.CAP_PROP_POS_MSEC, start * 1000)
    n = int(round((end - start) * fps))
    w, h = int(cap.get(cv2.CAP_PROP_FRAME_WIDTH)), int(cap.get(cv2.CAP_PROP_FRAME_HEIGHT))
    def frames():
        for _ in range(n):
            ok, f = cap.read()
            if not ok: return
            yield f
    wr = ffmpeg_writer(w, h, fps, out, inp, start, end - start)
    for f in clean_frames(frames(), fps):
        wr.stdin.write(f.tobytes())
    wr.stdin.close(); wr.wait()

if __name__ == "__main__":
    if sys.argv[1] == "old": run_old(sys.argv[2], sys.argv[3])
    else: run_src(sys.argv[2], sys.argv[3], float(sys.argv[4]), float(sys.argv[5]))
