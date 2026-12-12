"""Nova Imperium · intro cinematic. Every frame is a pure function of global time t,
so any time range can be rendered on its own (one file per scene, crossfades inside)."""
import numpy as np, cv2, math, os, json
from PIL import Image, ImageDraw, ImageFont

HD = __import__('os').path.join(__import__('os').path.dirname(__file__), '..', '..', 'assets', 'hd') + '/'
W, H, FPS = 1280, 720, 30
BAR = 92                       # letterbox bars -> 1280x536 (2.39:1)
VH = H - 2 * BAR
FADE = 0.7                     # crossfade seconds

def load(name):
    im = cv2.imread(HD + name + ".webp", cv2.IMREAD_COLOR)
    if im is None: raise FileNotFoundError(name)
    return im

# ---------------------------------------------------------------- shots ---
# (start, end, image, (zoom0, zoom1), (cx0,cy0)->(cx1,cy1) focus in 0..1, grade, extras)
SHOTS = [
 dict(t0=0.0,  t1=6.6,  img="galaxy-nova-prime", z=(1.05,1.30), c0=(.50,.50), c1=(.52,.48), grade="cold",   fx=["stars"], rot=(0,-4)),
 dict(t0=6.6,  t1=12.6, img="galaxy-oblivion",   z=(1.25,1.05), c0=(.50,.50), c1=(.50,.52), grade="ember",  fx=["embers","pulse"], rot=(3,0)),
 dict(t0=12.6, t1=16.4, img="race-aster",        z=(1.00,1.18), c0=(.50,.33), c1=(.50,.30), grade="aster",  fx=["dust"]),
 dict(t0=16.4, t1=20.2, img="arca",              z=(1.05,1.22), c0=(.42,.52), c1=(.56,.50), grade="aster",  fx=["stars"]),
 dict(t0=20.2, t1=23.8, img="veyrathi-solar",    z=(1.02,1.16), c0=(.50,.45), c1=(.50,.40), grade="veyrathi",fx=["dim","motes"]),
 dict(t0=23.8, t1=27.4, img="race-veyrathi",     z=(1.00,1.15), c0=(.50,.30), c1=(.50,.27), grade="veyrathi",fx=["motes"]),
 dict(t0=27.4, t1=30.8, img="fauce-de-lava",     z=(1.15,1.02), c0=(.50,.45), c1=(.50,.55), grade="kharzul", fx=["embers","shake"]),
 dict(t0=30.8, t1=34.6, img="madre-del-abismo",  z=(1.02,1.20), c0=(.45,.45), c1=(.55,.48), grade="kharzul", fx=["embers"]),
 dict(t0=34.6, t1=38.0, img="race-nexari",       z=(1.00,1.16), c0=(.50,.32), c1=(.50,.30), grade="nexari",  fx=["scan"]),
 dict(t0=38.0, t1=41.8, img="singularidad",      z=(1.05,1.28), c0=(.47,.40), c1=(.47,.40), grade="nexari",  fx=["stars"], rot=(0,6)),
 dict(t0=41.8, t1=43.7, img="semilla-cristal",   z=(1.05,1.18), c0=(.45,.50), c1=(.60,.50), grade="veyrathi",fx=["stars"]),
 dict(t0=43.7, t1=45.6, img="espora-colonial",   z=(1.05,1.18), c0=(.55,.50), c1=(.45,.48), grade="kharzul", fx=["dust"]),
 dict(t0=45.6, t1=47.5, img="nucleo-semilla",    z=(1.05,1.18), c0=(.45,.45), c1=(.55,.45), grade="nexari",  fx=["stars"]),
 dict(t0=47.5, t1=49.4, img="fragata",           z=(1.05,1.20), c0=(.40,.50), c1=(.58,.50), grade="aster",   fx=["stars"]),
 dict(t0=49.4, t1=52.0, img="devastador-abisal", z=(1.10,1.30), c0=(.60,.45), c1=(.70,.50), grade="kharzul", fx=["embers","shake"]),
 dict(t0=52.0, t1=55.6, img="disruptor",         z=(1.10,1.30), c0=(.55,.45), c1=(.68,.45), grade="nexari",  fx=["shake"]),
 dict(t0=55.6, t1=64.0, img="bg-horizon",        z=(1.18,1.04), c0=(.55,.60), c1=(.55,.62), grade="dawn",    fx=["stars","title"]),
]
DURATION = 64.0

# English subtitles (shown in the lower letterbox bar).
SUBS = [
 (0.9,  6.2,  "Four civilizations rose among the stars of the Nova Sector."),
 (6.9,  12.3, "Then the sector began to die. Its suns dimmed. Its worlds broke apart."),
 (12.9, 16.2, "The Aster watched their oceans boil..."),
 (16.6, 20.0, "...and loaded what was left of humanity into the arks."),
 (20.5, 23.6, "On Veyrath, the singing crystals fell silent."),
 (24.0, 27.2, "Without their light, the Veyrathi would fade forever."),
 (27.7, 30.6, "The molten homeworld of the Khar'Zul devoured its own brood."),
 (31.0, 34.4, "The Hive Mother awoke, and the swarm took flight."),
 (34.9, 37.8, "The Nexari calculated ten billion futures."),
 (38.2, 41.6, "Only one of them ended in survival: expansion."),
 (42.0, 47.3, "Four exoduses. Four fleets. One universe."),
 (49.6, 55.3, "But habitable worlds are few... and every one of them will be fought for."),
]
TITLE_T = 57.2

# ---------------------------------------------------------------- grading ---
def lut(r, g, b, lift=0, gamma=1.0, gain=1.0):
    x = np.arange(256) / 255.0
    def ch(k):
        y = np.clip((x ** gamma) * gain * k + lift, 0, 1)
        y = y * y * (3 - 2 * y) * .35 + y * .65          # gentle filmic S-curve
        return np.clip(y * 255, 0, 255).astype(np.uint8)
    return [ch(b), ch(g), ch(r)]                         # BGR order
GRADES = {
 "cold":    lut(.92,1.0,1.10, gamma=1.05),
 "ember":   lut(1.12,.92,.85, gamma=1.08),
 "aster":   lut(1.04,1.0,1.02, gamma=1.03),
 "veyrathi":lut(1.0,.98,1.10, gamma=1.0),
 "kharzul": lut(1.10,.95,.88, gamma=1.05),
 "nexari":  lut(.90,1.04,1.06, gamma=1.06),
 "dawn":    lut(1.08,1.0,.98, gamma=1.0, gain=1.05),
}

# ---------------------------------------------------------------- caches ---
_src, _mask = {}, None
def source(name):
    if name not in _src:
        im = load(name)
        # cover the 2.39:1 viewport at 1.35x so every zoom/pan stays inside the picture
        s = max(W * 1.35 / im.shape[1], VH * 1.35 / im.shape[0])
        if s > 1: im = cv2.resize(im, None, fx=s, fy=s, interpolation=cv2.INTER_LANCZOS4)
        im = cv2.detailEnhance(im, sigma_s=6, sigma_r=0.08) if s > 1.4 else im
        _src[name] = im
    return _src[name]

def vignette():
    global _mask
    if _mask is None:
        yy, xx = np.mgrid[0:VH, 0:W]
        d = np.sqrt(((xx - W / 2) / (W / 2)) ** 2 + ((yy - VH / 2) / (VH / 1.6)) ** 2)
        _mask = np.clip(1.08 - .42 * d ** 2, .35, 1.0)[..., None].astype(np.float32)
    return _mask

rng = np.random.default_rng(7)
GRAIN = [rng.normal(0, 9, (VH // 2, W // 2, 1)).astype(np.float32) for _ in range(6)]
STARS = rng.random((260, 4))   # x, y, speed, brightness
EMBERS = rng.random((140, 5))

ease = lambda u: u * u * (3 - 2 * u)

def shot_frame(sh, t):
    u = np.clip((t - sh["t0"]) / (sh["t1"] - sh["t0"]), 0, 1)
    e = ease(u)
    src = source(sh["img"])
    sh_, sw_ = src.shape[:2]
    z = sh["z"][0] + (sh["z"][1] - sh["z"][0]) * e
    cx = (sh["c0"][0] + (sh["c1"][0] - sh["c0"][0]) * e) * sw_
    cy = (sh["c0"][1] + (sh["c1"][1] - sh["c0"][1]) * e) * sh_
    base = max(W / sw_, VH / sh_) * z                     # px out per px in
    # keep the window inside the picture
    hw, hh = W / 2 / base, VH / 2 / base
    cx = min(max(cx, hw), sw_ - hw); cy = min(max(cy, hh), sh_ - hh)
    ang = 0
    if "rot" in sh: ang = sh["rot"][0] + (sh["rot"][1] - sh["rot"][0]) * e
    if "shake" in sh["fx"]:
        k = max(0.0, math.sin(t * 2.1)) ** 6 * 1.0 + .25
        cx += math.sin(t * 37) * 3 * k / base; cy += math.cos(t * 41) * 3 * k / base
    M = cv2.getRotationMatrix2D((cx, cy), ang, base)
    M[0, 2] += W / 2 - cx; M[1, 2] += VH / 2 - cy
    img = cv2.warpAffine(src, M, (W, VH), flags=cv2.INTER_LINEAR, borderMode=cv2.BORDER_REFLECT)
    g = GRADES[sh["grade"]]
    img = cv2.merge([cv2.LUT(c, g[i]) for i, c in enumerate(cv2.split(img))])
    f = img.astype(np.float32)
    if "dim" in sh["fx"]:                                # Veyrathi light failing: flicker and fade
        flick = 1 - .45 * e - .12 * max(0, math.sin(t * 23)) * (math.sin(t * 3.1) > .4)
        f *= flick
    if "pulse" in sh["fx"]:
        f[..., 2] *= 1 + .12 * (.5 + .5 * math.sin(t * 2.6))
    overlay(f, sh, t, u)
    return f

def overlay(f, sh, t, u):
    fx = sh["fx"]
    ov = None
    if "stars" in fx or "dust" in fx or "motes" in fx or "embers" in fx:
        ov = np.zeros((VH, W, 3), np.float32)
    if "stars" in fx or "dust" in fx or "motes" in fx:
        n = 160 if "stars" in fx else 90
        col = (230, 240, 255) if "stars" in fx else (200, 225, 255) if "dust" in fx else (255, 215, 235)
        for x, y, sp, b in STARS[:n]:
            px = (x * W + (t - sh["t0"]) * (8 + sp * 40) * (1 if "motes" not in fx else -.3)) % W
            py = (y * VH + ((t - sh["t0"]) * 10 * sp if "motes" in fx else 0)) % VH
            a = b * b * (.6 if "stars" in fx else .4) * (.7 + .3 * math.sin(t * (2 + sp * 5) + x * 40))
            cv2.circle(ov, (int(px), int(py)), 1 if b < .85 else 2, tuple(c * a for c in col), -1, lineType=cv2.LINE_AA)
    if "embers" in fx:
        for x, y, sp, b, w in EMBERS:
            age = (t * (.08 + sp * .12) + y) % 1
            px = int((x * W + math.sin(t * (1 + w) + x * 9) * 20) % W); py = int(VH - age * VH * 1.1)
            a = math.sin(age * math.pi) * (.5 + b * .8)
            cv2.circle(ov, (px, py), 1 + int(b * 2), (40 * a, 140 * a, 255 * a), -1, lineType=cv2.LINE_AA)
    if ov is not None:
        f += cv2.GaussianBlur(ov, (0, 0), .8) * 1.4
    if "scan" in fx:
        yy = (t * 150) % (VH + 200) - 100
        rows = np.arange(VH, dtype=np.float32)
        band = np.exp(-((rows - yy) / 26) ** 2)[:, None, None]
        f += band * np.array([60, 90, 30], np.float32)

_title = None
def title_layer():
    global _title
    if _title is None:
        im = Image.new("RGBA", (W, VH), (0, 0, 0, 0)); d = ImageDraw.Draw(im)
        f1 = ImageFont.truetype("/usr/share/fonts/truetype/google-fonts/ofl/cardo/Cardo-Bold.ttf", 86)
        f2 = ImageFont.truetype("/usr/share/fonts/opentype/inter/Inter-Light.otf", 22)
        def spaced(text, font, y, fill, track):
            ws = [d.textlength(ch, font=font) for ch in text]; total = sum(ws) + track * (len(text) - 1)
            x = (W - total) / 2
            for ch, w in zip(text, ws): d.text((x, y), ch, font=font, fill=fill); x += w + track
        spaced("NOVA IMPERIUM", f1, VH * .16, (240, 210, 150, 255), 14)
        spaced("CONQUER THE STARS — OR VANISH WITH THEM", f2, VH * .16 + 112, (220, 232, 245, 235), 7)
        a = np.asarray(im).astype(np.float32)
        glow = cv2.GaussianBlur(a, (0, 0), 14)
        shade = cv2.GaussianBlur(cv2.dilate(a[..., 3], np.ones((25, 25), np.uint8)), (0, 0), 30) / 255
        _title = (a, glow, shade[..., None])
    return _title

def composite_title(f, t):
    a, glow, shade = title_layer()
    k = ease(float(np.clip((t - TITLE_T) / 2.2, 0, 1)))
    if k <= 0: return
    sweep = float(np.clip(1 - abs((t - TITLE_T - 1.4) * 1.2), 0, 1))
    f *= 1 - .55 * shade * k                               # dark halo for legibility
    ga = glow[..., 3:4] / 255 * k * (1.1 + 1.6 * sweep)
    f += glow[..., [2, 1, 0]] * ga * .9                     # additive glow, BGR
    al = a[..., 3:4] / 255 * k
    f[:] = f * (1 - al) + a[..., [2, 1, 0]] * al

_subfont = None
def sub_layer(text):
    global _subfont
    if _subfont is None: _subfont = ImageFont.truetype("/usr/share/fonts/opentype/inter/Inter-Regular.otf", 28)
    im = Image.new("L", (W, BAR), 0); d = ImageDraw.Draw(im)
    tw = d.textlength(text, font=_subfont)
    d.text(((W - tw) / 2, BAR / 2 - 17), text, font=_subfont, fill=255)
    return np.asarray(im).astype(np.float32) / 255

_subcache = {}
def subtitle_at(t):
    for a, b, text in SUBS:
        if a <= t < b:
            if text not in _subcache: _subcache[text] = sub_layer(text)
            k = min(1, (t - a) / .25, (b - t) / .25)
            return _subcache[text], k
    return None, 0

def frame(t, subs):
    # active shot(s) with crossfade
    cur = [s for s in SHOTS if s["t0"] <= t < s["t1"] + (FADE if s is not SHOTS[-1] else 0)]
    nxt = [s for s in SHOTS if s["t0"] <= t < s["t1"]]
    sh = nxt[0] if nxt else SHOTS[-1]
    f = shot_frame(sh, t)
    i = SHOTS.index(sh)
    if i > 0 and t < sh["t0"] + FADE:                       # crossfade from the previous shot
        prev = SHOTS[i - 1]; k = ease((t - sh["t0"]) / FADE)
        f = cv2.addWeighted(shot_frame(prev, t), 1 - k, f, k, 0)
    if "title" in sh["fx"]: composite_title(f, t)
    f *= vignette()
    g = cv2.resize(GRAIN[int(t * FPS) % len(GRAIN)], (W, VH), interpolation=cv2.INTER_LINEAR)[..., None]
    f += g
    # fade from / to black
    f *= min(1, t / 1.2, max(0, (DURATION - t) / 1.6))
    out = np.zeros((H, W, 3), np.uint8)
    out[BAR:BAR + VH] = np.clip(f, 0, 255).astype(np.uint8)
    if subs:
        layer, k = subtitle_at(t)
        if layer is not None:
            band = out[H - BAR:].astype(np.float32)
            band += (layer[..., None] * 235 * k)
            out[H - BAR:] = np.clip(band, 0, 255).astype(np.uint8)
    return out

def vtt():
    fmt = lambda s: "%02d:%02d:%06.3f" % (s // 3600, s % 3600 // 60, s % 60)
    return "WEBVTT\n\n" + "\n".join(f"{i+1}\n{fmt(a)} --> {fmt(b)}\n{tx}\n" for i, (a, b, tx) in enumerate(SUBS))
