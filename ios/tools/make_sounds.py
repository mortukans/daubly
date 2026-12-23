#!/usr/bin/env python3
"""Synthesises the paint sounds: filtered noise shaped like a bristle stroke, a lid on a tin, and a soft closing chord.
usage: python3 tools/make_sounds.py      writes Daubly/Resources/Sounds/*.wav, 44.1 kHz mono 16 bit"""
import os, wave
import numpy as np
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../Daubly/Resources/Sounds"); os.makedirs(OUT, exist_ok=True); R = 44100
def save(name, x, peak=0.7):
    x = x / np.max(np.abs(x)) * peak; n = 220; x[:n] *= np.linspace(0, 1, n); x[-n * 4:] *= np.linspace(1, 0, n * 4)
    with wave.open(f"{OUT}/{name}.wav", "wb") as w: w.setnchannels(1); w.setsampwidth(2); w.setframerate(R); w.writeframes((x * 32767).astype("<i2").tobytes())
    print(name, round(len(x) / R, 2), "s")
def band(x, low, high):
    """Smooth band pass in the frequency domain, slopes of about 12 dB per octave."""
    f = np.fft.rfft(x); q = np.fft.rfftfreq(len(x), 1 / R) + 1e-9; return np.fft.irfft(f / (1 + (low / q) ** 2) / (1 + (q / high) ** 2), len(x))
def brush(seed, seconds, low, high, wobble):
    g = np.random.default_rng(seed); n = int(R * seconds); t = np.linspace(0, 1, n); body = band(g.normal(size=n), low, high); hair = band(g.normal(size=n), 3200, 7000) * 0.22
    grain = 1 + 0.35 * np.interp(np.arange(n), np.linspace(0, n, int(seconds * wobble)), g.uniform(-1, 1, int(seconds * wobble)))   # bristles catch on the weave
    env = np.sin(np.pi * t ** 0.55) ** 1.4; return (body / body.std() + hair / hair.std() * 0.25) * env * grain
save("brush_1", brush(1, 0.30, 380, 1500, 95)); save("brush_2", brush(2, 0.34, 300, 1300, 80)); save("brush_3", brush(5, 0.27, 450, 1700, 110))
def lid():
    n = int(R * 0.32); t = np.arange(n) / R; tap = sum(a * np.exp(-t * d) * np.sin(2 * np.pi * f * t) for f, a, d in ((410, 1, 38), (962, .55, 52), (1710, .3, 70), (2630, .16, 95)))
    click = band(np.random.default_rng(7).normal(size=n), 900, 5000) * np.exp(-t * 160); x = tap + click / np.abs(click).max() * 0.6; second = np.zeros(n); k = int(0.055 * R); second[k:] = x[:-k] * 0.45; return x + second
save("lid", lid(), 0.6)
def varnish():
    n = int(R * 1.9); t = np.arange(n) / R; out = np.zeros(n)
    for i, f in enumerate((261.63, 392.0, 523.25, 659.26)):
        k = int(i * 0.11 * R); u = np.maximum(0, t - i * 0.11); tone = sum(np.sin(2 * np.pi * f * h * u) / h ** 2.2 for h in (1, 2, 3)); out += np.where(t >= i * 0.11, tone * np.exp(-u * 2.4) * (1 - np.exp(-u * 90)), 0)
    sweep = brush(11, 1.9, 500, 2600, 60); return out / np.abs(out).max() + sweep / np.abs(sweep).max() * 0.18
save("varnish", varnish(), 0.6)
