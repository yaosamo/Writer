# Cuts a raw screen recording to its scene, takes the paywall's slice and burns in the captions.
# compose.py <ios|mac> <raw.mp4> <marks.txt> <recording start epoch> <caption dir> <scene> <out.mp4>
import subprocess, sys, os
platform, raw, marks, t0, caps, scene, out = sys.argv[1:]
t0 = float(t0)
events = [(float(t) - t0, e.strip()) for t, e in (l.split(" ", 1) for l in open(marks) if l.strip())]
# The recording's clock and the test's clock differ, so line them up on screen: the app's launch
# is where its stretch of screen time starts (the longest run of frames that aren't the colourful
# home screen); the test logged "launched" at that moment.
import numpy as np
launched = next(t for t, e in events if e == "launched")
size = subprocess.run(["ffprobe", "-v", "error", "-select_streams", "v", "-show_entries", "stream=width,height", "-of", "csv=p=0", raw],
                      capture_output=True, text=True).stdout.strip().split(",")
fw = 40; fh = round(fw * int(size[1]) / int(size[0]))
pix = np.frombuffer(subprocess.run(["ffmpeg", "-v", "error", "-i", raw, "-vf", f"fps=20,scale={fw}:{fh}", "-f", "rawvideo", "-pix_fmt", "rgb24", "-"],
                                   capture_output=True, check=True).stdout, np.uint8)
pix = pix[: len(pix) // (fw * fh * 3) * fw * fh * 3].reshape(-1, fw * fh, 3).astype(int)
home = ((pix.max(2) - pix.min(2)).mean(1) > 40) & (pix.mean((1, 2)) > 90)
runs, start = [], None
for i, h in enumerate(list(home) + [True]):
    if not h and start is None: start = i
    if h and start is not None: runs.append((i - start, start)); start = None
if runs:
    length, first = max(runs)
    # XCTest takes ~2 s to close the app after the scene; much less means the recorder dropped time
    end_mark = next(t for t, e in events if e == "end")
    gap = length / 20 - (end_mark - launched)
    dropped = not 1.6 < gap < 2.4
    if dropped:
        print(f"WARNING {raw}: recording dropped {2.0 - gap:.1f}s", file=sys.stderr)
    shift = first / 20 - launched
    events = [(t + shift, e) for t, e in events]
begin = next(t for t, e in events if e == "begin")
end = next(t for t, e in events if e == "end")
cues = [(t - begin, int(e.split()[1])) for t, e in events if e.startswith("caption")]
dur = end - begin
# Keep each clip near the originals' length: long scenes play faster
speed = min(1.7, max(1.0, dur / 16))

if platform == "ios":
    # iPhone 16 Pro screen 1206x2622: a full-width 5:6 slice below the status bar, at 1080x1296
    frame = "crop=1206:1447:0:313,scale=1080:1296:flags=lanczos"
    center = 1165
else:
    frame = os.environ.get("MAC_FRAME", "scale=1080:1080:flags=lanczos")
    center = 978

inputs = ["-i", raw]
cues = [(t / speed, i) for t, i in cues]
dur = dur / speed
chain = [f"[0:v]trim=start={begin:.3f}:end={end:.3f},setpts=(PTS-STARTPTS)/{speed:.4f},fps=30,{frame},format=yuv420p[v0]"]
last = "v0"
for n, (start, index) in enumerate(cues):
    stop = cues[n + 1][0] - 0.05 if n + 1 < len(cues) else dur - 0.3
    png = os.path.join(caps, f"{scene}-{index}.png")
    inputs += ["-loop", "1", "-t", f"{dur:.3f}", "-i", png]
    k = n + 1
    chain.append(f"[{k}:v]format=rgba,fade=t=in:st={start:.3f}:d=0.25:alpha=1,fade=t=out:st={stop - 0.25:.3f}:d=0.25:alpha=1[c{k}]")
    chain.append(f"[{last}][c{k}]overlay=x=(W-w)/2:y={center}-h/2:enable='between(t,{start:.3f},{stop:.3f})':shortest=1[v{k}]")
    last = f"v{k}"
subprocess.run(["ffmpeg", "-v", "error", "-y", *inputs, "-filter_complex", ";".join(chain), "-map", f"[{last}]",
                "-t", f"{dur:.3f}", "-an", "-c:v", "libx264", "-crf", "25", "-preset", "veryslow", "-pix_fmt", "yuv420p",
                "-movflags", "+faststart", out], check=True)
if runs and dropped:
    sys.exit(3)  # record.sh records it again
