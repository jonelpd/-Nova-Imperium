"""Synthesized cinematic score for the intro: low drones, rising tension, impacts on key cuts."""
import numpy as np, wave, sys
sys.path.insert(0, __import__('os').path.dirname(__file__))
import film
SR = 48000
D = film.DURATION
t = np.arange(int(SR * D)) / SR
rng = np.random.default_rng(3)

def env(a, b, attack=1.0, release=1.5):
    e = np.clip((t - a) / attack, 0, 1) * np.clip((b - t) / release, 0, 1)
    return e * e * (3 - 2 * e)

def lowpass(x, cut):
    X = np.fft.rfft(x); f = np.fft.rfftfreq(len(x), 1 / SR)
    return np.fft.irfft(X / (1 + (f / cut) ** 4), len(x))

def chord(freqs, a, b, amp, detune=.15, attack=2, release=2):
    s = np.zeros_like(t)
    for f in freqs:
        for d in (-detune, 0, detune):
            ph = rng.random() * 6.28
            s += np.sin(2 * np.pi * (f + d) * t + ph) + .3 * np.sin(2 * np.pi * 2 * (f + d) * t + ph)
    return s / (len(freqs) * 3) * amp * env(a, b, attack, release)

# D minor world: D1/A1 drone, darker Bb on the collapse, rising to D major at the title.
L = np.zeros_like(t); R = np.zeros_like(t)
drone = chord([36.71, 55.0], 0, D, .55, attack=4, release=3)
pad1 = chord([146.8, 174.6, 220.0], 0.5, 7.5, .18, attack=3, release=2.5)          # Dm
pad2 = chord([116.5, 146.8, 174.6], 6.0, 13.5, .20, attack=2, release=2)          # Bb (collapse)
pad3 = chord([146.8, 174.6, 220.0, 261.6], 12.5, 42.0, .16, attack=2, release=3)  # Dm7 (the four races)
pad4 = chord([130.8, 164.8, 196.0], 41.5, 49.5, .20, attack=1.5, release=2)       # C (exodus)
pad5 = chord([116.5, 146.8, 174.6, 233.1], 49.0, 56.5, .26, attack=1, release=1)  # Bb (war)
pad6 = chord([146.8, 185.0, 220.0, 293.7], 55.5, D, .30, attack=1.5, release=3)   # D major (title)
music = drone + pad1 + pad2 + pad3 + pad4 + pad5 + pad6

# heartbeat-like pulse that accelerates from 12 s to 55 s
pulse = np.zeros_like(t)
bt = 12.6; period = 1.0
while bt < 55.5:
    i = int(bt * SR); n = int(.5 * SR)
    k = np.arange(n) / SR
    hit = np.sin(2 * np.pi * 52 * k * (1 - k)) * np.exp(-k * 9)
    pulse[i:i + n] += hit[:max(0, min(n, len(t) - i))] * (.35 + .4 * (bt - 12.6) / 43)
    bt += period; period = max(.42, period * .985)

# whoosh risers into cuts and booms on key moments
noise = lowpass(rng.normal(0, 1, len(t)), 900)
fx = np.zeros_like(t)
for c in [s["t0"] for s in film.SHOTS[1:]]:
    fx += noise * np.clip((t - (c - 1.2)) / 1.2, 0, 1) ** 3 * (t < c) * .18
def boom(at, amp):
    i = int(at * SR); n = int(3.5 * SR); k = np.arange(n) / SR
    s = (np.sin(2 * np.pi * (60 * np.exp(-k * 1.5) + 28) * k) * np.exp(-k * 1.4)
         + lowpass(rng.normal(0, 1, n), 300) * np.exp(-k * 3) * .6)
    fx[i:i + n] += s[:len(t) - i] * amp
for at, amp in [(6.6, .7), (12.6, .5), (27.4, .6), (38.0, .5), (49.4, .8), (52.0, .7), (TITLE := film.TITLE_T, 1.0)]:
    boom(at, amp)
# a shimmering high texture over the title
shimmer = sum(np.sin(2 * np.pi * f * t) for f in (587.3, 880.0, 1174.7)) / 3 * env(film.TITLE_T, D, 2, 3) * .05

mono = music + pulse + fx + shimmer
# stereo width: decorrelated pads
L = mono + .25 * lowpass(rng.normal(0, 1, len(t)), 120) * env(0, D, 3, 3) * .2
R = mono + .25 * lowpass(rng.normal(0, 1, len(t)), 120) * env(0, D, 3, 3) * .2
L += np.roll(music, int(.013 * SR)) * .25; R += np.roll(music, int(.021 * SR)) * .25
st = np.stack([L, R], 1)
st *= env(0, D, .8, 1.8)[:, None]
st = np.tanh(st / np.abs(st).max() * 1.6) * .85
with wave.open(__import__('os').path.join(__import__('os').path.dirname(__file__), 'score.wav'), "wb") as w:
    w.setnchannels(2); w.setsampwidth(2); w.setframerate(SR)
    w.writeframes((st * 32767).astype("<i2").tobytes())
print("score ok", D)
