"""Render the intro as segments (one encoder per segment, crossfades inside), then concat + audio."""
import sys, os, subprocess, numpy as np
sys.path.insert(0, __import__('os').path.dirname(__file__))
import film
OUT = __import__('os').path.join(__import__('os').path.dirname(__file__), 'out'); os.makedirs(OUT, exist_ok=True)
subs = sys.argv[1] == "subs" if len(sys.argv) > 1 else True
which = [int(x) for x in sys.argv[2:]] if len(sys.argv) > 2 else None
# segment boundaries on frame indices (cuts land where no crossfade is in progress)
cuts = [0] + [round(s["t1"] * film.FPS) + round(film.FADE * film.FPS) + 1 for s in film.SHOTS[:-1]][1::2] + [round(film.DURATION * film.FPS)]
cuts = sorted(set(cuts))
for i, (a, b) in enumerate(zip(cuts, cuts[1:])):
    if which is not None and i not in which: continue
    name = f"{OUT}/seg{'S' if subs else 'C'}{i:02d}.mp4"
    p = subprocess.Popen(["ffmpeg", "-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "bgr24", "-s", f"{film.W}x{film.H}",
                          "-r", str(film.FPS), "-i", "-", "-c:v", "libx264", "-preset", "veryfast", "-crf", "17",
                          "-pix_fmt", "yuv420p", "-movflags", "+faststart", name + ".tmp.mp4"], stdin=subprocess.PIPE)
    for n in range(a, b):
        p.stdin.write(film.frame(n / film.FPS, subs).tobytes())
    p.stdin.close()
    if p.wait() == 0: os.replace(name + ".tmp.mp4", name)
    print("segment", i, a, b, flush=True)
print("CUTS", len(cuts) - 1)
