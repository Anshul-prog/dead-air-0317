#!/usr/bin/env python3
"""DEAD AIR: 03:17 - procedural audio generator.

Synthesizes every sound in the game from scratch (no samples, no downloads) as
16-bit mono 44.1 kHz WAV files in assets/sounds/. Fully deterministic: each
file is seeded from SEED + its own name, so regenerating one file never
changes another.

    python tools/audio/generate_audio.py            # generate everything
    python tools/audio/generate_audio.py --only listener_   # name-prefix filter
    python tools/audio/generate_audio.py --check    # verify existing files only

Exit code is non-zero if any file is missing, silent, clipped, or (for loops)
has a discontinuity at the loop point.
"""
from __future__ import annotations

import argparse
import sys
import wave
import zlib
from pathlib import Path

import numpy as np

SR = 44100
SEED = 317
ROOT = Path(__file__).resolve().parents[2]
OUT_DIR = ROOT / "assets" / "sounds"
TAU = 2.0 * np.pi

_WRAP = False  # True while a loop is being built: all FFT ops become circular.

# --------------------------------------------------------------------------
# DSP toolkit
# --------------------------------------------------------------------------


def N(sec: float) -> int:
    return int(round(sec * SR))


def T(n: int) -> np.ndarray:
    return np.arange(n) / SR


def white(n: int, r) -> np.ndarray:
    return r.standard_normal(n)


def rms(x) -> float:
    return float(np.sqrt(np.mean(np.square(x)) + 1e-20))


def unit(x):
    return x / (np.max(np.abs(x)) + 1e-12)


def fftfilt(x, lo=0.0, hi=None, order=3, peaks=(), tilt=0.0, wrap=None):
    """Zero-phase Butterworth-magnitude band filter + resonant peaks + spectral tilt.

    peaks: iterable of (centre_hz, q, gain) -> multiplies by 1 + gain * lorentzian.
    tilt:  spectrum multiplied by f**(-tilt)  (0.5 = pink, 1.0 = brown).
    wrap:  circular (seamless for loops). When False the signal is zero padded.
    """
    if wrap is None:
        wrap = _WRAP
    n0 = len(x)
    pad = 0 if wrap else min(n0, 4096)
    if pad:
        x = np.concatenate([np.zeros(pad), x, np.zeros(pad)])
    n = len(x)
    X = np.fft.rfft(x)
    f = np.fft.rfftfreq(n, 1.0 / SR)
    fs = np.maximum(f, 1e-3)
    H = np.ones_like(f)
    if lo and lo > 0:
        H *= 1.0 / np.sqrt(1.0 + (lo / fs) ** (2 * order))
    if hi:
        H *= 1.0 / np.sqrt(1.0 + (f / hi) ** (2 * order))
    if tilt:
        H *= np.maximum(fs, 20.0) ** (-tilt)
    for fc, q, g in peaks:
        hw = fc / (2.0 * q)
        H *= 1.0 + g / (1.0 + ((f - fc) / hw) ** 2)
    y = np.fft.irfft(X * H, n)
    return y[pad:pad + n0] if pad else y


def formant(x, forms, wrap=None):
    """Parallel resonator bank. forms: (centre_hz, bandwidth_hz, amp)."""
    if wrap is None:
        wrap = _WRAP
    n0 = len(x)
    pad = 0 if wrap else min(n0, 2048)
    if pad:
        x = np.concatenate([np.zeros(pad), x, np.zeros(pad)])
    n = len(x)
    X = np.fft.rfft(x)
    f = np.fft.rfftfreq(n, 1.0 / SR)
    H = np.zeros_like(f)
    for fc, bw, a in forms:
        H += a / (1.0 + ((f - fc) / (bw * 0.5)) ** 2)
    y = np.fft.irfft(X * H, n)
    return y[pad:pad + n0] if pad else y


def slow_rand(n, rate, r, lo=0.0, hi=1.0):
    """Smooth periodic random curve (always circular) scaled to lo..hi."""
    X = np.fft.rfft(r.standard_normal(n))
    f = np.fft.rfftfreq(n, 1.0 / SR)
    X *= 1.0 / (1.0 + (f / rate) ** 4)
    X[0] = 0
    y = np.fft.irfft(X, n)
    y = (y - y.min()) / (y.max() - y.min() + 1e-12)
    return lo + (hi - lo) * y


def softclip(x, drive=2.0):
    return np.tanh(x * drive) / np.tanh(drive)


def fade(x, t_in=0.001, t_out=0.008):
    x = x.copy()
    a, b = min(N(t_in), len(x) // 2), min(N(t_out), len(x) // 2)
    if a > 0:
        x[:a] *= np.linspace(0, 1, a)
    if b > 0:
        x[-b:] *= np.linspace(1, 0, b) ** 2
    return x


def bell(n, peak_pos=0.5, sharp=2.0):
    """Smooth 0->1->0 envelope peaking at peak_pos (0..1)."""
    x = np.linspace(0, 1, n)
    up = np.clip(x / max(peak_pos, 1e-6), 0, 1)
    dn = np.clip((1 - x) / max(1 - peak_pos, 1e-6), 0, 1)
    return (np.sin(np.minimum(up, dn) * np.pi / 2)) ** sharp


def place(buf, sig, pos, gain=1.0, wrap=None):
    if wrap is None:
        wrap = _WRAP
    pos = int(pos)
    n = len(buf)
    if wrap:
        idx = (pos + np.arange(len(sig))) % n
        np.add.at(buf, idx, sig * gain)
    else:
        if pos >= n or pos < 0:
            return
        m = min(len(sig), n - pos)
        buf[pos:pos + m] += sig[:m] * gain


def cyc(f, dur):
    """Nearest frequency with an integer number of cycles in dur (for loops)."""
    return max(1, round(f * dur)) / dur


def phase(freq_curve):
    return np.cumsum(freq_curve) / SR


def sweep(n, f0, f1, curve=1.0):
    return f0 * (f1 / f0) ** (np.linspace(0, 1, n) ** curve)


def thump(dur, f0, f1, tau, r=None, curve=0.5):
    n = N(dur)
    t = T(n)
    x = np.sin(TAU * phase(sweep(n, f0, f1, curve))) * np.exp(-t / tau)
    return x * np.minimum(1, t / 0.002)


def click(r, ms=4.0, lo=800, hi=6000, tau_ms=1.0):
    n = N(ms / 1000.0) + 64
    x = white(n, r) * np.exp(-T(n) / (tau_ms / 1000.0))
    return fftfilt(x, lo, hi, 2, wrap=False)


PLATE = (1, 1.59, 2.14, 2.65, 3.16, 3.89, 4.5, 5.3, 6.2, 7.4, 8.9, 10.3, 12.1)
BAR = (1, 2.76, 5.40, 8.93, 13.34, 18.64)
SHEET = (1, 1.31, 1.73, 2.09, 2.52, 2.97, 3.41, 4.06, 4.77, 5.6, 6.6, 7.9, 9.3, 11.0)


def modal(dur, f0, ratios, r, decay=0.4, damp=0.5, tilt=0.7, detune=0.012):
    """Struck resonant body: sum of inharmonic exponentially decaying partials."""
    n = N(dur)
    t = T(n)
    out = np.zeros(n)
    for q in ratios:
        f = f0 * q * (1 + r.uniform(-detune, detune))
        if f > SR * 0.45:
            continue
        d = decay / (1 + damp * (q - 1)) * r.uniform(0.7, 1.3)
        a = q ** (-tilt) * r.uniform(0.4, 1.0)
        # two slightly split partials per mode -> beating, like real sheet metal
        out += a * np.sin(TAU * f * t + r.uniform(0, TAU)) * np.exp(-t / d)
        out += 0.4 * a * np.sin(TAU * f * (1 + r.uniform(0.002, 0.008)) * t) * np.exp(-t / (d * 0.8))
    return out * np.minimum(1, t / 0.0006)


def metal_hit(dur, f0, ratios, r, decay=0.5, damp=0.5, tilt=0.6, strike=0.5):
    x = modal(dur, f0, ratios, r, decay, damp, tilt)
    x = unit(x)
    place(x, unit(click(r, 6, 600, 9000, 1.2)), 0, strike, wrap=False)
    place(x, thump(min(dur, 0.2), f0 * 0.6, f0 * 0.35, 0.03), 0, strike * 0.8, wrap=False)
    return x


_IR_CACHE: dict = {}


def make_ir(t60, bright):
    key = (round(t60, 3), int(bright))
    if key in _IR_CACHE:
        return _IR_CACHE[key]
    r = np.random.default_rng([SEED, 777, int(t60 * 1000), int(bright)])
    L = N(t60 * 1.3) + N(0.05)
    t = T(L)
    diff = fftfilt(white(L, r) * np.exp(-6.91 * t / t60), 120, bright, 2, wrap=True)
    low = fftfilt(white(L, r) * np.exp(-6.91 * t / (t60 * 1.25)), 60, 700, 2, wrap=True)
    # impulse response of a bank of parallel feedback (comb) delays
    comb = np.zeros(L)
    for D in (1116, 1188, 1277, 1356, 1422, 1491, 1557, 1617):
        D = int(D * r.uniform(0.9, 1.6))
        k = np.arange(1, L // D)
        if len(k) == 0:
            continue
        g = 10 ** (-3.0 * D / (SR * t60))
        comb[k * D] += (g ** k) * r.choice([-1.0, 1.0], len(k))
    b = N(0.012)
    comb = np.convolve(comb, white(b, r) * np.hanning(b))[:L]  # allpass-like diffusion
    comb = fftfilt(comb, 150, bright * 0.8, 2, wrap=True)
    ir = diff / rms(diff) + 0.6 * low / rms(low) + 0.8 * comb / rms(comb)
    pre = N(0.008)
    ir[:pre] *= np.linspace(0, 1, pre)
    ir /= np.sqrt(np.sum(ir ** 2))
    _IR_CACHE[key] = ir
    return ir


def reverb(x, t60=1.2, wet=0.25, bright=4500, tail=None, wrap=None):
    """Feedback-delay-network impulse response applied by FFT convolution."""
    if wrap is None:
        wrap = _WRAP
    ir = make_ir(t60, bright)
    n = len(x)
    if wrap:
        irw = np.zeros(n)
        np.add.at(irw, np.arange(len(ir)) % n, ir)
        y = np.fft.irfft(np.fft.rfft(x) * np.fft.rfft(irw), n)
        return x + wet * y
    extra = N(t60 if tail is None else tail)
    m = n + len(ir)
    y = np.fft.irfft(np.fft.rfft(x, m) * np.fft.rfft(ir, m), m)[:n + extra]
    out = np.zeros(n + extra)
    out[:n] = x
    return out + wet * y


def crackle(n, rate, r, lo=1500, hi=9000):
    """Poisson impulse train -> electrical crackle / vinyl pops."""
    imp = (r.random(n) < rate / SR) * r.exponential(1.0, n) * r.choice([-1.0, 1.0], n)
    return fftfilt(imp, lo, hi, 2)


def grain_env(n, count, r, glen=(0.003, 0.012), density=None):
    """Amplitude envelope made of many tiny decaying grains."""
    env = np.zeros(n)
    p = None if density is None else density / density.sum()
    pos = r.choice(n, size=count, p=p)
    for s in pos:
        m = N(r.uniform(*glen))
        g = np.exp(-np.arange(m) / (m * 0.3)) * r.uniform(0.3, 1.0)
        place(env, g, s)
    return env


def glottal(f0_curve, r, jitter=0.03):
    """Differentiated Rosenberg-ish glottal pulse train with pitch jitter."""
    n = len(f0_curve)
    f = f0_curve * (1 + jitter * slow_rand(n, 25, r, -1, 1))
    fr = phase(f) % 1.0
    g = np.where(fr < 0.6, 0.5 * (1 - np.cos(np.pi * fr / 0.6)), np.cos(0.5 * np.pi * (fr - 0.6) / 0.4))
    d = np.diff(g, prepend=g[0])
    return d / (np.max(np.abs(d)) + 1e-9)


VOWELS = (
    (730, 1090, 2440), (270, 2290, 3010), (300, 870, 2240), (530, 1840, 2480),
    (660, 1720, 2410), (570, 840, 2410), (440, 1020, 2240), (390, 1990, 2550),
    (490, 1350, 1690),
)


def _vowel_forms(v, scale, bw=1.0):
    return [(v[0] * scale, 90 * bw, 1.0), (v[1] * scale, 120 * bw, 0.6), (v[2] * scale, 170 * bw, 0.3),
            (3400 * scale, 250 * bw, 0.1)]


def garble(dur, f0, r, scale=1.0, voiced=1.0, breath=0.08, rate=4.6, bw=1.0, f0_range=0.18):
    """Unintelligible speech-rhythm formant babble: syllables, pauses, intonation."""
    n = N(dur)
    out = np.zeros(n)
    pos = N(0.04)
    decl = 1.0  # pitch declination across a phrase
    while pos < n - N(0.14):
        if r.random() < 0.14:  # phrase break
            pos += N(r.uniform(0.14, 0.38))
            decl = 1.0
            continue
        sd = r.uniform(0.55, 1.5) / rate
        m = N(sd) + N(0.05)
        v1, v2 = VOWELS[r.integers(len(VOWELS))], VOWELS[r.integers(len(VOWELS))]
        fa = f0 * decl * (1 + r.uniform(-f0_range, f0_range))
        fb = fa * (1 + r.uniform(-0.12, 0.08))
        src = voiced * glottal(np.linspace(fa, fb, m), r) + breath * white(m, r) * 0.3
        if voiced < 0.5:
            src = white(m, r) * 0.3
        a = formant(src, _vowel_forms(v1, scale, bw), wrap=False)
        b = formant(src, _vowel_forms(v2, scale, bw), wrap=False)
        w = np.linspace(0, 1, m) ** r.uniform(0.6, 1.6)
        seg = (a * (1 - w) + b * w) * bell(m, r.uniform(0.2, 0.45), 1.0) * r.uniform(0.55, 1.0)
        seg = seg / (np.max(np.abs(seg)) + 1e-9) * r.uniform(0.5, 1.0)
        if r.random() < 0.45:  # consonant: fricative / plosive burst before the vowel
            cm = N(r.uniform(0.02, 0.07))
            c = fftfilt(white(cm, r), r.uniform(1800, 3500), r.uniform(5000, 8000), 2, wrap=False)
            c *= np.exp(-T(cm) / r.uniform(0.008, 0.03))
            place(out, unit(c), max(0, pos - cm // 2), r.uniform(0.12, 0.3), wrap=False)
        place(out, seg, pos, 1.0, wrap=False)
        pos += int(N(sd) * r.uniform(0.8, 1.0))
        decl *= 0.975
    return out


def creak_src(dur, r, f_lo, f_hi, res, wobble=0.35):
    """Stick-slip friction: irregular relaxation pulses through body resonances."""
    n = N(dur)
    rate = sweep(n, f_lo, f_hi, r.uniform(0.6, 1.6)) * (1 + wobble * slow_rand(n, 3.0, r, -1, 1))
    rate *= 1 + 0.08 * slow_rand(n, 40, r, -1, 1)
    fr = phase(rate) % 1.0
    p = np.exp(-fr * r.uniform(8, 16)) * (1 + 0.3 * white(n, r))
    p -= p.mean()
    x = formant(p, res, wrap=False)
    stick = slow_rand(n, 2.5, r, 0.0, 1.0) ** 1.5
    return unit(x * stick)


def xfade_loop(x, n):
    """Crossfade the overhang (len(x) - n) back into the head -> seamless loop."""
    xf = len(x) - n
    if xf <= 0:
        return x[:n]
    w = np.linspace(0, 1, xf)
    out = x[:n].copy()
    out[:xf] = x[:xf] * np.sqrt(w) + x[n:n + xf] * np.sqrt(1 - w)  # equal power
    return out


# --------------------------------------------------------------------------
# Registry
# --------------------------------------------------------------------------

REG: list = []  # (name, builder, peak, is_loop)


def reg(name, fn, peak=None):
    loop = name.endswith("_loop")
    REG.append((name, fn, peak if peak is not None else (0.5 if loop else 0.75), loop))


def snd(name, peak=None):
    def deco(fn):
        reg(name, fn, peak)
        return fn
    return deco


# --------------------------------------------------------------------------
# Footsteps
# --------------------------------------------------------------------------


def footstep(surface, i, r):
    n = N(0.36)
    x = np.zeros(n)
    toe = N(r.uniform(0.055, 0.095))  # heel -> toe roll
    if surface == "concrete":
        for at, g in ((0, 1.0), (toe, 0.55)):
            place(x, thump(0.12, r.uniform(85, 110), 48, 0.022), at, 0.6 * g)
            sc = fftfilt(white(N(0.07), r) * np.exp(-T(N(0.07)) / r.uniform(0.012, 0.022)), 350, 3200, 2, tilt=0.3)
            place(x, unit(sc), at, 0.9 * g)
        grit = fftfilt(white(n, r) * grain_env(n, 9, r, (0.002, 0.006)), 1800, 7000, 2)
        x += 0.12 * unit(grit) * bell(n, 0.25)
        return reverb(x, 0.35, 0.12, 3500, tail=0.12)
    if surface == "metal":
        f0 = r.uniform(150, 230)
        for at, g in ((0, 1.0), (toe, 0.5)):
            place(x, thump(0.1, 120, 60, 0.02), at, 0.8 * g)
            place(x, unit(modal(0.3, f0 * r.uniform(0.97, 1.03), PLATE, r, 0.11, 0.9, 0.9)), at, 0.55 * g)
            place(x, unit(click(r, 5, 900, 7000, 0.8)), at, 0.35 * g)
        return reverb(x, 0.5, 0.18, 5000, tail=0.2)
    if surface == "grate":
        f0 = r.uniform(420, 640)
        for at, g in ((0, 1.0), (toe, 0.6)):
            place(x, unit(modal(0.25, f0 * r.uniform(0.95, 1.05), SHEET, r, 0.07, 0.4, 0.45)), at, 0.7 * g)
            place(x, thump(0.08, 140, 70, 0.015), at, 0.45 * g)
        for _ in range(r.integers(3, 6)):  # loose bars rattling after the step
            at = N(r.uniform(0.02, 0.2))
            place(x, unit(modal(0.1, f0 * r.uniform(1.4, 2.6), BAR, r, 0.03, 0.3, 0.5)), at, r.uniform(0.08, 0.25))
        x += 0.1 * unit(fftfilt(white(n, r) * grain_env(n, 12, r), 2500, 9000, 2)) * bell(n, 0.2)
        return reverb(x, 0.45, 0.15, 6500, tail=0.2)
    if surface == "gravel":
        dens = bell(n, 0.22, 1.5) + 0.02
        g1 = fftfilt(white(n, r) * grain_env(n, int(r.integers(34, 52)), r, (0.003, 0.014), dens), 1200, 7500, 2,
                     peaks=((r.uniform(2200, 3400), 3, 1.5),))
        g2 = fftfilt(white(n, r) * grain_env(n, 14, r, (0.006, 0.02), dens), 350, 1500, 2)
        x = unit(g1) * 0.8 + unit(g2) * 0.5
        place(x, thump(0.1, 80, 45, 0.02), 0, 0.35)
        return x
    # rubber: dull, damped thud with an occasional faint squeak
    for at, g in ((0, 1.0), (toe, 0.5)):
        place(x, thump(0.12, r.uniform(70, 90), 42, 0.026), at, g)
        d = fftfilt(white(N(0.06), r) * np.exp(-T(N(0.06)) / 0.014), 120, 650, 2)
        place(x, unit(d), at, 0.45 * g)
    if i % 2 == 0:
        m = N(0.07)
        sq = np.sin(TAU * phase(sweep(m, r.uniform(800, 1000), r.uniform(1300, 1700)))) * bell(m, 0.4)
        sq = softclip(sq * (1 + 0.5 * white(m, r)), 2.0)
        place(x, fftfilt(sq, 600, 3000, 2), toe, 0.06)
    return fftfilt(x, 30, 2600, 2)


for _s in ("concrete", "metal", "grate", "gravel", "rubber"):
    for _i in range(1, 5):
        reg(f"footstep_{_s}_{_i}", (lambda r, s=_s, i=_i: footstep(s, i, r)), 0.7)

# --------------------------------------------------------------------------
# Doors / world
# --------------------------------------------------------------------------

HINGE = ((310, 60, 0.6), (640, 90, 1.0), (1180, 140, 0.8), (1900, 200, 0.5), (2850, 300, 0.25))


@snd("door_metal_open")
def _(r):
    n = N(1.75)
    x = np.zeros(n)
    place(x, metal_hit(0.4, 140, PLATE, r, 0.12, 0.8, 0.8, 0.9), 0, 0.8)       # latch release
    place(x, unit(click(r, 8, 500, 5000, 2)), N(0.06), 0.4)
    place(x, creak_src(1.25, r, 16, 62, HINGE), N(0.22), 0.85)                 # hinge
    rumble = fftfilt(white(N(1.3), r), 35, 180, 2) * bell(N(1.3), 0.35)
    place(x, unit(rumble), N(0.2), 0.25)
    place(x, metal_hit(0.35, 95, PLATE, r, 0.14, 0.9, 1.0, 0.5), N(1.45), 0.35)  # stop bump
    return softclip(reverb(x, 1.3, 0.3, 4200, tail=0.75), 1.4)


@snd("door_metal_close")
def _(r):
    n = N(1.1)
    x = np.zeros(n)
    place(x, creak_src(0.55, r, 48, 20, HINGE), 0, 0.3)
    at = N(0.55)
    place(x, metal_hit(0.55, 58, PLATE, r, 0.3, 0.6, 0.75, 1.0), at, 1.0)      # slam
    place(x, thump(0.3, 75, 32, 0.07), at, 1.0)
    burst = fftfilt(white(N(0.12), r) * np.exp(-T(N(0.12)) / 0.025), 200, 6000, 2)
    place(x, unit(burst), at, 0.6)
    for k in range(4):                                                         # frame rattle
        place(x, unit(modal(0.12, r.uniform(500, 900), BAR, r, 0.04)), at + N(0.05 + 0.045 * k * r.uniform(0.8, 1.2)),
              0.18 * 0.6 ** k)
    place(x, metal_hit(0.2, 210, BAR, r, 0.06), at + N(0.16), 0.3)             # latch catch
    return softclip(reverb(x, 1.6, 0.38, 3800, tail=1.2), 1.8)


@snd("door_locked")
def _(r):
    n = N(0.62)
    x = np.zeros(n)
    for at, g in ((0.0, 0.9), (0.13, 1.0), (0.24, 0.7), (0.4, 0.35)):
        at = N(at + r.uniform(0, 0.012))
        place(x, metal_hit(0.2, r.uniform(170, 230), PLATE, r, 0.05, 1.0, 0.9, 0.8), at, g)
        place(x, unit(modal(0.1, r.uniform(1300, 1900), BAR, r, 0.02)), at + N(0.012), 0.25 * g)  # bolt tick
    return reverb(x, 0.6, 0.18, 4500, tail=0.3)


@snd("pickup", 0.6)
def _(r):
    n = N(0.32)
    rustle = fftfilt(white(n, r) * grain_env(n, 16, r, (0.004, 0.02), bell(n, 0.3) + 0.01), 900, 6500, 2, tilt=0.3)
    x = 0.6 * unit(rustle)
    place(x, unit(modal(0.2, r.uniform(1500, 1800), BAR, r, 0.05, 0.3, 0.8)), N(0.09), 0.3)
    place(x, thump(0.08, 180, 90, 0.015), N(0.085), 0.45)
    return x


@snd("fuse_insert")
def _(r):
    n = N(0.55)
    x = np.zeros(n)
    m = N(0.16)
    scrape = fftfilt(white(m, r) * (0.5 + 0.5 * grain_env(m, 30, r)), 1800, 6500, 2, peaks=((3300, 4, 3),)) * bell(m, 0.7)
    place(x, unit(scrape), 0, 0.4)
    at = N(0.17)
    place(x, metal_hit(0.25, 330, BAR, r, 0.05, 0.4, 0.8, 1.0), at, 0.9)
    place(x, thump(0.1, 150, 70, 0.02), at, 0.7)
    m = N(0.3)
    buzz = softclip(np.sin(TAU * 100 * T(m)) * 3, 2) * np.exp(-T(m) / 0.09)
    place(x, fftfilt(buzz, 80, 1800, 2), at + N(0.015), 0.3)
    place(x, unit(crackle(m, 500, r)) * np.exp(-T(m) / 0.06), at + N(0.01), 0.5)
    return reverb(x, 0.4, 0.12, 5000, tail=0.2)


@snd("switch_heavy")
def _(r):
    n = N(0.5)
    x = np.zeros(n)
    place(x, unit(modal(0.1, 1250, BAR, r, 0.02)), 0, 0.25)                    # spring tension
    place(x, unit(creak_src(0.09, r, 60, 140, ((900, 200, 1), (2100, 300, 0.6)))), N(0.01), 0.15)
    at = N(0.1)
    place(x, metal_hit(0.38, 118, PLATE, r, 0.12, 0.8, 0.8, 1.0), at, 1.0)     # throw
    place(x, thump(0.2, 95, 45, 0.04), at, 0.9)
    m = N(0.3)
    hum = softclip(np.sin(TAU * 50 * T(m)) * 4, 2) * np.minimum(1, T(m) / 0.01) * np.exp(-T(m) / 0.12)
    place(x, fftfilt(hum, 60, 1200, 2), at + N(0.02), 0.22)                    # contactor buzz
    return softclip(reverb(x, 0.7, 0.2, 4200, tail=0.4), 1.5)


def engine(n, rate_curve, r):
    """Combustion pulses: noise bursts gated by firing phase + low harmonics."""
    fr = phase(rate_curve) % 1.0
    fire = np.exp(-fr * 7.0)
    body = fftfilt(white(n, r) * fire, 30, 520, 2, peaks=((82, 3, 3), (165, 4, 2), (310, 4, 1)))
    saw = fftfilt(2 * fr - 1, 20, 380, 2)
    half = np.exp(-((phase(rate_curve * 0.5) % 1.0)) * 5.0)                    # every other stroke uneven
    rattle = fftfilt(white(n, r) * half, 1400, 5200, 2, peaks=((2400, 5, 2),))
    return unit(body) * 0.9 + unit(saw) * 0.45 + unit(rattle) * 0.14


@snd("generator_start", 0.8)
def _(r):
    n = N(2.5)
    t = T(n)
    # starter motor whine, then cough, catch, settle to the loop's 27 Hz firing rate
    st = N(1.1)
    stf = sweep(st, 60, 210, 0.6) * (1 + 0.03 * np.sin(TAU * 9 * T(st)))
    starter = fftfilt(softclip(np.sin(TAU * phase(stf)) + 0.4 * np.sin(TAU * phase(stf * 2.01)), 2), 100, 2400, 2)
    starter *= bell(st, 0.5, 0.6) * (0.75 + 0.25 * np.sin(TAU * 13 * T(st)))
    rate = np.interp(t, [0, 0.5, 0.95, 1.25, 1.7, 2.5], [3, 6, 9, 31, 25, 27])
    eng = engine(n, rate, r) * np.interp(t, [0, 0.35, 0.9, 1.2, 1.6, 2.5], [0, 0.25, 0.5, 1.0, 0.85, 0.8])
    x = eng.copy()
    place(x, starter, 0, 0.4)
    for at in (0.42, 0.7, 0.93):                                               # misfire coughs
        place(x, thump(0.15, 90, 40, 0.04), N(at), 0.6)
        place(x, unit(click(r, 30, 200, 2500, 8)), N(at), 0.3)
    return softclip(reverb(x, 0.6, 0.12, 3500, tail=0.0)[:n], 1.6)


@snd("generator_loop")
def _(r):
    dur = 8.0
    n = N(dur)
    rate = 27.0 * (1 + 0.012 * slow_rand(n, 0.7, r, -1, 1))
    rate += (27.0 - rate.mean())                                               # integer cycles overall
    x = engine(n, rate, r)
    x += 0.12 * np.sin(TAU * 100 * T(n)) + 0.06 * np.sin(TAU * 50 * T(n))
    x *= 0.85 + 0.15 * slow_rand(n, 0.9, r)
    return softclip(reverb(x, 0.6, 0.12, 3500), 1.5)


@snd("elevator_loop")
def _(r):
    dur = 8.0
    n = N(dur)
    t = T(n)
    hum = sum(a * np.sin(TAU * f * t + r.uniform(0, TAU)) for f, a in
              ((50, 1.0), (100, 0.6), (150.25, 0.35), (200, 0.2), (299.75, 0.12)))
    whine_f = cyc(612, dur) * (1 + 0.004 * np.sin(TAU * cyc(0.75, dur) * t))
    whine = np.sin(TAU * phase(whine_f)) * (0.6 + 0.4 * slow_rand(n, 0.8, r))
    rumble = fftfilt(white(n, r), 25, 240, 2, peaks=((70, 3, 2),)) * (0.6 + 0.4 * slow_rand(n, 1.2, r))
    cable = fftfilt(white(n, r) * (0.3 + grain_env(n, 60, r, (0.01, 0.05))), 500, 2600, 2, peaks=((1100, 6, 3),))
    x = 0.35 * unit(hum) + 0.05 * whine + 0.6 * unit(rumble) + 0.1 * unit(cable)
    for k in range(4):                                                         # guide-rail joints passing
        at = N(k * 2.0 + 0.3)
        place(x, metal_hit(0.3, 190, PLATE, r, 0.07, 0.9, 0.9, 0.6), at, 0.3)
        place(x, metal_hit(0.3, 230, PLATE, r, 0.06, 0.9, 0.9, 0.6), at + N(0.11), 0.2)
    return reverb(x, 0.8, 0.15, 3500)


def impact_metal(i, r):
    if i == 1:    # pipe on concrete
        x = metal_hit(1.1, 410, BAR, r, 0.5, 0.35, 0.5, 0.7)
        place(x, metal_hit(0.6, 432, BAR, r, 0.3, 0.4, 0.6, 0.4), N(0.13), 0.4, wrap=False)  # bounce
        place(x, metal_hit(0.4, 425, BAR, r, 0.2, 0.4, 0.6, 0.3), N(0.21), 0.2, wrap=False)
        return reverb(x, 1.2, 0.28, 6000, tail=0.6)
    if i == 2:    # sheet / locker panel
        x = metal_hit(0.9, 118, SHEET, r, 0.35, 0.35, 0.45, 0.8)
        x += 0.25 * unit(fftfilt(white(len(x), r) * np.exp(-T(len(x)) / 0.05), 300, 5000, 2))
        return softclip(reverb(x, 1.4, 0.32, 4500, tail=0.8), 1.5)
    x = metal_hit(1.3, 74, PLATE, r, 0.6, 0.4, 0.6, 1.0)                       # empty drum / tank
    x += 0.5 * thump(1.3, 110, 52, 0.09)
    return softclip(reverb(x, 1.8, 0.35, 3500, tail=1.0), 1.6)


for _i in range(1, 4):
    reg(f"impact_metal_{_i}", (lambda r, i=_i: impact_metal(i, r)))


@snd("throw_whoosh", 0.6)
def _(r):
    n = N(0.45)
    src = white(n, r)
    w = np.linspace(0, 1, n)
    lo = fftfilt(src, 250, 700, 2)
    mid = fftfilt(src, 700, 1800, 2)
    hi = fftfilt(src, 1500, 4200, 2)
    x = unit(lo) * (1 - w) ** 2 + unit(mid) * np.sin(np.pi * w) ** 2 * 1.2 + unit(hi) * np.sin(np.pi * w ** 0.7) ** 6 * 0.6
    x *= bell(n, 0.45, 1.6) * (1 + 0.25 * np.sin(TAU * 31 * T(n)))             # tumbling flutter
    return x


@snd("decoy_beep_loop", 0.6)
def _(r):
    dur = 6.0
    n = N(dur)
    x = 0.03 * unit(fftfilt(white(n, r), 800, 5000, 2))                        # cheap speaker hiss
    x += 0.04 * softclip(np.sin(TAU * 100 * T(n)) * 3, 2)
    m = N(0.16)
    t = T(m)
    for k in range(6):
        at = N(k * 1.0 + 0.05)
        f = 2140 * (1 + r.uniform(-0.004, 0.004))
        tone = np.sign(np.sin(TAU * f * t)) * 0.6 + np.sin(TAU * f * 1.34 * t)
        tone *= (0.7 + 0.3 * np.sign(np.sin(TAU * 38 * t)))                    # warble
        tone *= np.minimum(1, t / 0.003) * np.minimum(1, (t[-1] - t) / 0.01)
        tone = softclip(fftfilt(tone, 900, 4200, 3, peaks=((2700, 5, 3),), wrap=False), 3)  # tiny piezo speaker
        place(x, tone, at, 0.8)
        place(x, unit(click(r, 4, 1000, 6000, 0.6)), at - N(0.012), 0.25)      # relay tick
    return reverb(x, 0.35, 0.1, 5000)


def spark(i, r):
    n = N(0.32 if i == 1 else 0.6)
    t = T(n)
    dens = np.exp(-t / (0.06 if i == 1 else 0.16))
    c = crackle(n, 2600, r, 1800, 12000) * dens
    arc = softclip(np.sin(TAU * 100 * t) * 6, 3) * (r.random(n) < 0.6) * dens
    arc = fftfilt(arc, 300, 7000, 2)
    hiss = fftfilt(white(n, r), 3000, 11000, 2) * dens ** 2
    x = unit(c) + 0.45 * unit(arc) + 0.35 * unit(hiss)
    place(x, unit(click(r, 10, 300, 9000, 2)), 0, 1.0, wrap=False)
    if i == 2:                                                                 # second re-strike
        place(x, unit(click(r, 10, 300, 9000, 2)), N(0.21), 0.7, wrap=False)
        place(x, unit(crackle(N(0.15), 3000, r)) * np.exp(-T(N(0.15)) / 0.04), N(0.21), 0.7, wrap=False)
    return softclip(x, 2.0)


for _i in (1, 2):
    reg(f"spark_{_i}", (lambda r, i=_i: spark(i, r)), 0.7)


@snd("dial_click", 0.55)
def _(r):
    n = N(0.15)
    x = np.zeros(n)
    place(x, unit(modal(0.12, 2250, BAR, r, 0.012, 0.2, 0.8)), 0, 0.6)
    place(x, thump(0.06, 320, 150, 0.008), 0, 0.8)
    place(x, unit(click(r, 3, 1500, 9000, 0.4)), 0, 0.5)
    place(x, unit(click(r, 3, 1000, 6000, 0.5)), N(0.028), 0.2)                # detent settle
    return x


@snd("puzzle_ok")
def _(r):
    n = N(1.0)
    x = np.zeros(n)
    for at, f in ((0.0, 150), (0.09, 185)):                                    # relays pulling in
        place(x, metal_hit(0.15, f, PLATE, r, 0.04, 1.0, 0.9, 1.0), N(at), 0.6)
    # warm struck-bar chime (open fifth) instead of a beep
    for at, f, g in ((0.16, 392.0, 0.7), (0.3, 587.3, 0.6)):
        place(x, unit(modal(0.8, f, (1, 2.0, 3.01, 4.2, 5.4), r, 0.45, 0.8, 1.3, 0.002)), N(at), g)
    hum = np.sin(TAU * 100 * T(n)) * bell(n, 0.5) * 0.12
    return reverb(x + hum, 1.2, 0.3, 5000, tail=0.6)


@snd("puzzle_fail")
def _(r):
    n = N(0.6)
    t = T(n)
    m = N(0.38)
    tb = T(m)
    buz = softclip((2 * ((92 * tb) % 1) - 1) + (2 * ((97.3 * tb) % 1) - 1) + 0.6 * np.sin(TAU * 46 * tb), 3)
    buz = fftfilt(buz, 70, 2600, 2, peaks=((480, 3, 2), (1250, 4, 1.5)), wrap=False)
    buz *= np.minimum(1, tb / 0.004) * np.minimum(1, (tb[-1] - tb) / 0.012)
    x = np.zeros(n)
    place(x, unit(buz), N(0.02), 0.8)
    place(x, metal_hit(0.2, 130, PLATE, r, 0.05, 1.0, 0.9, 1.0), N(0.41), 0.7)  # relay drops out
    place(x, unit(click(r, 5, 800, 6000, 1)), 0, 0.4)
    return softclip(reverb(x, 0.6, 0.18, 4000, tail=0.35), 1.4)


@snd("panel_arm")
def _(r):
    n = N(1.5)
    x = np.zeros(n)
    place(x, metal_hit(0.2, 160, PLATE, r, 0.05, 1.0, 0.9, 1.0), 0, 0.6)
    m = N(1.05)
    f = sweep(m, 240, 2600, 0.55)
    whine = np.sin(TAU * phase(f)) + 0.35 * np.sin(TAU * phase(f * 2.003)) + 0.15 * np.sin(TAU * phase(f * 3.01))
    whine *= np.linspace(0.15, 1, m) ** 1.5 * np.minimum(1, (T(m)[-1] - T(m)) / 0.02) * (0.85 + 0.15 * np.sin(TAU * 50 * T(m)))
    place(x, fftfilt(whine, 200, 5000, 2), N(0.08), 0.16)                      # capacitor charge
    servo = fftfilt(softclip(np.sin(TAU * phase(sweep(N(0.3), 180, 260))) * 3, 2) * (0.6 + 0.4 * white(N(0.3), r)), 150, 2500, 2)
    place(x, servo * bell(N(0.3), 0.5, 0.5), N(0.45), 0.2)
    at = N(1.15)
    place(x, metal_hit(0.35, 84, PLATE, r, 0.14, 0.7, 0.8, 1.0), at, 1.0)      # interlock slams home
    place(x, thump(0.25, 80, 38, 0.05), at, 0.9)
    hum = softclip(np.sin(TAU * 50 * T(n)) * 3, 2) * np.clip((T(n) - 1.15) / 0.02, 0, 1) * 0.12
    return softclip(reverb(x + fftfilt(hum, 40, 900, 2), 0.9, 0.22, 4500, tail=0.5), 1.4)


def gate_bits(n, rate, r, p=0.5, smooth=300.0):
    k = max(1, round(n / SR * rate))
    bits = (r.random(k) < p).astype(float)
    g = bits[(np.arange(n) * k) // n]
    return np.clip(fftfilt(g, 0, smooth, 1, wrap=True), 0, 1)


@snd("transmitter_loop")
def _(r):
    dur = 8.0
    n = N(dur)
    t = T(n)
    hum = sum(a * np.sin(TAU * f * t + r.uniform(0, TAU)) for f, a in ((60, 0.6), (120, 1.0), (180, 0.4), (240, 0.3), (360, 0.15)))
    throb = 0.7 + 0.3 * np.sin(TAU * cyc(0.5, dur) * t)
    data = np.sin(TAU * 1000 * t) * gate_bits(n, 22, r, 0.5) + 0.6 * np.sin(TAU * 1250 * t) * gate_bits(n, 22, r, 0.35)
    data = fftfilt(data, 600, 2200, 2) * (0.5 + 0.5 * gate_bits(n, 0.75, r, 0.6, 20))
    hiss = fftfilt(white(n, r), 700, 6000, 2, tilt=0.2) * (0.7 + 0.3 * slow_rand(n, 2, r))
    coil = fftfilt(softclip(np.sin(TAU * 120 * t) * 5, 3), 1500, 7000, 2) * throb
    x = 0.5 * unit(hum) * throb + 0.09 * unit(data) + 0.1 * unit(hiss) + 0.07 * unit(coil)
    return reverb(x, 0.7, 0.12, 4000)


@snd("array_destroy", 0.85)
def _(r):
    n = N(2.3)
    t = T(n)
    x = 1.2 * thump(2.3, 95, 26, 0.45, curve=0.35)
    blast = white(n, r)
    w = np.clip(t / 0.5, 0, 1)
    b = unit(fftfilt(blast, 200, 9000, 2)) * (1 - w) * np.exp(-t / 0.12) + unit(fftfilt(blast, 40, 900, 2)) * np.exp(-t / 0.5) * 0.9
    x += b
    for _k in range(9):                                                        # structure tearing apart
        at = N(r.uniform(0.08, 1.5))
        kind = (PLATE, SHEET, BAR)[r.integers(3)]
        place(x, metal_hit(0.8, r.uniform(70, 420), kind, r, r.uniform(0.15, 0.5), 0.4, 0.6, 0.8), at, r.uniform(0.15, 0.45))
    place(x, creak_src(1.2, r, 55, 9, ((140, 60, 1), (330, 90, 0.8), (720, 150, 0.5))), N(0.5), 0.4)  # groan
    el = crackle(n, 1500, r) * np.exp(-t / 0.7) * (0.3 + 0.7 * gate_bits(n, 14, r, 0.4))
    x += 0.35 * unit(el)
    return softclip(reverb(softclip(x, 1.6), 2.2, 0.4, 3800, tail=0.2), 1.8)


# --------------------------------------------------------------------------
# The Listener
# --------------------------------------------------------------------------


def listener_step(i, r):
    n = N(r.uniform(0.55, 0.8))
    x = np.zeros(n)
    place(x, thump(0.4, r.uniform(58, 72), 30, r.uniform(0.07, 0.11), curve=0.4), 0, 1.0)   # dead weight
    place(x, unit(fftfilt(white(N(0.1), r) * np.exp(-T(N(0.1)) / 0.03), 60, 420, 2)), 0, 0.6)
    # wet squelch: bubbling, formant-swept noise landing slightly after the weight
    at = N(r.uniform(0.02, 0.09))
    m = N(r.uniform(0.18, 0.3))
    bub = white(m, r) * (0.25 + grain_env(m, int(r.integers(14, 26)), r, (0.004, 0.02), bell(m, 0.25) + 0.02))
    w = np.linspace(0, 1, m)
    sq = formant(bub, ((520, 220, 1), (1350, 300, 0.6)), wrap=False) * (1 - w) + \
        formant(bub, ((300, 160, 1), (820, 240, 0.5)), wrap=False) * w
    place(x, unit(sq) * bell(m, 0.2, 0.8), at, 0.75)
    # slow drag / peel as the limb lifts
    at2 = at + m - N(0.05) + N(r.uniform(0, 0.08))
    m2 = max(N(0.1), n - at2 - N(0.02))
    drag = fftfilt(white(m2, r) * (0.3 + grain_env(m2, 22, r, (0.006, 0.03))), 180, 1500, 2, tilt=0.4, wrap=False)
    place(x, unit(drag) * bell(m2, r.uniform(0.3, 0.7), 1.2), at2, r.uniform(0.18, 0.3))
    return softclip(reverb(fftfilt(x, 25, 5000, 2), 0.9, 0.22, 2800, tail=0.4), 1.5)


for _i in range(1, 5):
    reg(f"listener_step_{_i}", (lambda r, i=_i: listener_step(i, r)), 0.8)


def fry(n, rate_curve, r, sharp=9.0):
    """Vocal-fry / rattle pulse envelope with irregular period."""
    fr = phase(rate_curve * (1 + 0.25 * slow_rand(n, 18, r, -1, 1))) % 1.0
    return np.exp(-fr * sharp)


@snd("listener_breath_loop", 0.55)
def _(r):
    dur = 8.0
    n = N(dur)
    x = np.zeros(n)
    # two irregular cycles: (start, inhale, hold, exhale)
    for st, inh, hold, exh in ((0.15, 1.15, 0.22, 2.1), (4.05, 0.85, 0.4, 2.35)):
        m = N(inh)
        src = white(m, r)
        a = formant(src, ((780, 260, 1), (1900, 380, 0.7), (2950, 300, 0.35)), wrap=False)
        whistle = formant(src, ((2620, 45, 1.0),), wrap=False) * slow_rand(m, 6, r) ** 2    # strained wheeze
        ih = (unit(a) * (0.55 + 0.45 * fry(m, np.full(m, 34.0), r, 4)) + 0.5 * unit(whistle)) * bell(m, 0.6, 0.9)
        place(x, ih, N(st), 0.5, wrap=True)
        m = N(exh)
        src = white(m, r)
        w = np.linspace(0, 1, m)
        b = formant(src, ((520, 200, 1), (1250, 300, 0.7), (2300, 400, 0.25)), wrap=False) * (1 - w) + \
            formant(src, ((360, 160, 1), (900, 260, 0.6)), wrap=False) * w
        rattle = fry(m, sweep(m, 27, 15), r, 7)
        sub = formant(glottal(sweep(m, 46, 36), r, 0.08), ((140, 120, 1), (420, 200, 0.6), (900, 300, 0.2)), wrap=False)
        ex = (unit(b) * (0.25 + 0.75 * rattle) + 0.55 * unit(sub) * rattle) * bell(m, 0.18, 0.8)
        place(x, ex, N(st + inh + hold), 0.85, wrap=True)
        ck = N(st + inh + hold * 0.5)                                         # glottal catch
        place(x, unit(click(r, 6, 300, 3000, 1.5)), ck, 0.2, wrap=True)
    x = fftfilt(x, 70, 6500, 2)
    return softclip(reverb(x, 1.1, 0.2, 3500), 1.6)


def listener_vocal(i, r):
    dur = (1.3, 1.9, 1.1, 2.3)[i - 1]
    f0 = (74, 62, 96, 68)[i - 1]
    v = garble(dur, f0, r, scale=(0.72, 0.66, 0.8, 0.7)[i - 1], breath=0.5, rate=(2.6, 2.0, 3.4, 1.8)[i - 1], bw=1.6, f0_range=0.3)
    n = len(v)
    t = T(n)
    v = unit(v)
    sub = fftfilt(np.abs(v), 30, 260, 2, wrap=False)                           # rectified sub-octave growl
    ring = v * np.sin(TAU * (f0 * 0.5 + 9 * slow_rand(n, 3, r, -1, 1)) * t)    # broken, doubled voice
    x = v * 0.7 + 1.1 * unit(sub) + 0.6 * ring
    x *= 0.55 + 0.45 * fry(n, np.full(n, r.uniform(19, 28)), r, 5)
    x = softclip(x * 2.2, 2.5)
    # tape-like downward pitch sag over the fragment (resample)
    warp = np.cumsum(np.linspace(1.06, 0.86 if i != 3 else 1.1, n))
    warp = warp / warp[-1] * (n - 1)
    x = np.interp(warp, np.arange(n), x)
    x = fftfilt(x, 60, 4200, 2, peaks=((1100, 3, 1.5),), wrap=False) * fade(np.ones(n), 0.03, 0.12)
    return softclip(reverb(x, 1.6, 0.35, 3200, tail=0.9), 1.4)


for _i in range(1, 5):
    reg(f"listener_vocal_{_i}", (lambda r, i=_i: listener_vocal(i, r)), 0.8)


def lclick(r, f=None):
    f = f or r.uniform(1700, 3100)
    c = unit(modal(0.03, f, (1, 1.47, 2.2), r, 0.004, 0.2, 0.5))
    place(c, thump(0.025, 420, 180, 0.005), 0, 0.7, wrap=False)
    return c


@snd("listener_alert", 0.85)
def _(r):
    n = N(0.95)
    x = np.zeros(n)
    for k in range(5):                                                         # rapid click burst
        place(x, lclick(r, 2600 + 150 * k), N(0.0 + 0.019 * k), 0.8 - 0.08 * k)
    m = N(0.6)
    f0 = np.interp(np.linspace(0, 1, m), [0, 0.12, 0.5, 1], [210, 520, 610, 340])
    src = glottal(f0, r, 0.09) + 0.5 * glottal(f0 * 0.502, r, 0.12)
    scr = formant(src, ((980, 260, 1), (1750, 320, 0.9), (3100, 500, 0.6)), wrap=False)
    scr = softclip(unit(scr) * 4, 3) * bell(m, 0.12, 0.7)
    scr *= 0.6 + 0.4 * fry(m, np.full(m, 47.0), r, 3)
    hiss = fftfilt(white(m, r), 2500, 9000, 2, wrap=False) * bell(m, 0.08, 1.2)
    place(x, scr, N(0.09), 0.9)
    place(x, unit(hiss), N(0.08), 0.35)
    place(x, thump(0.2, 110, 45, 0.04), N(0.085), 0.6)
    return softclip(reverb(x, 1.3, 0.3, 5000, tail=0.6), 1.7)


@snd("listener_hunt_loop", 0.6)
def _(r):
    dur = 6.0
    n = N(dur)
    x = np.zeros(n)
    # echolocation clicking: rate wanders 9..17 Hz with stuttering bursts
    pos = 0.0
    rate_curve = slow_rand(n, 0.8, r, 9, 17)
    while pos < dur - 0.03:
        i = int(pos * SR)
        if r.random() < 0.08:                                                  # double-click stutter
            place(x, lclick(r), i + N(0.022), 0.5)
        place(x, lclick(r), i, r.uniform(0.55, 1.0))
        pos += (1.0 / rate_curve[i]) * r.uniform(0.75, 1.3)
    # fast rasping breath, 3 pants per 2 s
    t = T(n)
    pant = np.abs(np.sin(TAU * cyc(0.75, dur) * t)) ** 1.5
    rasp = formant(white(n, r), ((650, 260, 1), (1500, 380, 0.8), (2700, 500, 0.4)))
    rasp = unit(rasp) * pant * (0.3 + 0.7 * fry(n, np.full(n, cyc(31, dur)), r, 5))
    growl = formant(glottal(np.full(n, cyc(52, dur)), r, 0.06), ((160, 120, 1), (480, 220, 0.5))) * pant
    x = 0.75 * x + 0.5 * rasp + 0.35 * unit(growl)
    return softclip(reverb(x, 0.9, 0.2, 5000), 1.6)


@snd("listener_attack", 0.9)
def _(r):
    n = N(1.25)
    m = n
    f0 = np.interp(np.linspace(0, 1, m), [0, 0.15, 0.45, 1], [85, 170, 135, 52])
    src = glottal(f0, r, 0.1) + 0.7 * glottal(f0 * 0.5, r, 0.15) + 0.2 * white(m, r)
    w = np.linspace(0, 1, m)
    roar = formant(src, ((820, 320, 1), (1350, 380, 0.9), (2700, 600, 0.5)), wrap=False) * (1 - w) + \
        formant(src, ((480, 260, 1), (950, 320, 0.7), (2200, 500, 0.3)), wrap=False) * w
    roar = softclip(unit(roar) * 5, 3) * bell(m, 0.14, 0.7) * (0.6 + 0.4 * fry(m, sweep(m, 44, 22), r, 3))
    scream = fftfilt(white(m, r), 1800, 8000, 2, peaks=((3300, 3, 2),), wrap=False) * bell(m, 0.2, 2.0)
    x = roar + 0.3 * unit(scream)
    at = N(0.26)
    place(x, thump(0.4, 120, 34, 0.08), at, 1.1)                               # the hit
    place(x, unit(fftfilt(white(N(0.1), r) * np.exp(-T(N(0.1)) / 0.02), 150, 5000, 2)), at, 0.7)
    tm = N(0.3)
    tear = fftfilt(white(tm, r) * (0.2 + grain_env(tm, 40, r, (0.003, 0.015))), 500, 5000, 2, wrap=False) * bell(tm, 0.3)
    place(x, unit(tear), at + N(0.05), 0.45)                                   # wet tear
    for k in range(4):
        place(x, lclick(r), N(0.01 + 0.02 * k), 0.5)
    return softclip(reverb(softclip(x, 1.5), 1.2, 0.25, 4500, tail=0.5), 2.0)


@snd("listener_presence_loop", 0.6)
def _(r):
    dur = 8.0
    n = N(dur)
    t = T(n)
    throb = 0.55 + 0.45 * np.sin(TAU * cyc(0.5, dur) * t - 1.0) ** 2
    x = np.sin(TAU * 38 * t) + 0.8 * np.sin(TAU * 41 * t + 1.3) + 0.5 * np.sin(TAU * 33.5 * t + 0.4)
    x = softclip(x * throb * 0.6, 1.8)                                         # adds 70-120 Hz so small speakers still feel it
    x += 0.25 * unit(fftfilt(white(n, r), 22, 62, 3)) * (0.5 + 0.5 * slow_rand(n, 0.6, r))
    return fftfilt(x, 24, 160, 3)


def listener_joint(i, r):
    """Dry cartilage / knuckle crack: a few sharp ticks with a hollow bony body."""
    n = N(0.32)
    x = np.zeros(n)
    k = (1, 2, 3, 2)[i - 1]
    at = 0
    for q in range(k):
        f = r.uniform(900, 1700) * (1 + 0.25 * i * 0.3)
        c = unit(click(r, 5, 700, 6500, 1.3))
        place(x, c, at, 1.0 - 0.15 * q)
        place(x, unit(modal(0.06, f, (1, 2.3, 3.7), r, 0.012, 0.6, 0.6)), at, 0.5)
        place(x, thump(0.05, 240 - 25 * i, 110, 0.012), at, 0.35)
        at += N(r.uniform(0.018, 0.07))
    return softclip(reverb(fftfilt(x, 120, 7000, 2), 0.7, 0.15, 3500), 1.3)


for _i in range(1, 5):
    reg(f"listener_joint_{_i}", (lambda r, i=_i: listener_joint(i, r)), 0.6)


@snd("listener_search_loop", 0.45)
def _(r):
    dur = 6.0
    n = N(dur)
    x = np.zeros(n)
    # low wet clicks (tongue against palate) in irregular little groups
    pos = 0.3
    while pos < dur - 0.4:
        for _k in range(int(r.integers(2, 5))):
            i = int(pos * SR)
            f = r.uniform(380, 900)
            c = unit(modal(0.05, f, (1, 1.8, 2.9), r, 0.01, 0.6, 0.5)) * 0.8
            place(x, c, i, r.uniform(0.5, 0.9), wrap=True)
            bub = unit(fftfilt(white(N(0.04), r) * np.exp(-T(N(0.04)) / 0.012), 300, 1800, 2, wrap=False))
            place(x, bub, i + N(0.006), 0.4, wrap=True)
            pos += r.uniform(0.09, 0.2)
        # sniff-like intake: short filtered noise swell
        m = N(r.uniform(0.18, 0.3))
        sn = formant(white(m, r), ((900, 300, 1), (2200, 500, 0.6)), wrap=False)
        sn *= bell(m, 0.35, 1.5) * (0.5 + 0.5 * grain_env(m, 10, r, (0.004, 0.015)))
        place(x, unit(sn), int(pos * SR), 0.45, wrap=True)
        pos += r.uniform(0.7, 1.4)
    x = fftfilt(x, 150, 5500, 2)
    return softclip(reverb(x, 0.9, 0.2, 3500), 1.4)


def listener_scrape(i, r):
    """Hard nail dragged over metal: stick-slip tick train through ringing modes."""
    dur = (0.9, 0.65)[i - 1]
    n = N(dur)
    t = T(n)
    f0 = (2100, 2700)[i - 1]
    src = crackle(n, r.uniform(110, 170), r, 1500, 9000) * (0.3 + 0.7 * slow_rand(n, 9, r))
    x = formant(src, ((f0, 260, 1), (f0 * 1.52, 340, 0.7), (f0 * 2.31, 420, 0.4)), wrap=False)
    x = unit(x) * bell(n, 0.35, 1.2)
    # sparse metallic pings along the drag
    for _k in range(int(r.integers(3, 6))):
        place(x, unit(modal(0.2, r.uniform(1400, 2600), BAR, r, 0.1, 0.7, 0.8)), int(r.uniform(0.05, 0.7) * n), r.uniform(0.15, 0.35), wrap=False)
    x = fftfilt(x, 900, 9500, 2, wrap=False) * fade(np.ones(n), 0.01, 0.1)
    return softclip(reverb(x, 0.8, 0.18, 6000), 1.3)


for _i in range(1, 3):
    reg(f"listener_scrape_{_i}", (lambda r, i=_i: listener_scrape(i, r)), 0.55)


# --------------------------------------------------------------------------
# Ambience loops
# --------------------------------------------------------------------------


def looped_noise(dur, xf, builder):
    """Build dur+xf seconds non-periodically, then crossfade the loop point."""
    n = N(dur)
    return xfade_loop(builder(n + N(xf)), n)


@snd("amb_wind_loop")
def _(r):
    def build(m):
        src = white(m, r)
        gust = slow_rand(m, 0.18, r, 0.25, 1.0) ** 1.6
        low = unit(fftfilt(src, 30, 220, 2, tilt=0.5)) * (0.5 + 0.5 * slow_rand(m, 0.3, r))
        mid = unit(fftfilt(src, 180, 900, 2, tilt=0.4)) * gust
        hi = unit(fftfilt(white(m, r), 700, 3200, 2, tilt=0.5)) * gust ** 2 * slow_rand(m, 0.5, r, 0.3, 1.0)
        # whistling through gaps: narrow resonances whose strength follows the gusts
        wh = unit(formant(white(m, r), ((640, 30, 1.0), (910, 36, 0.7)))) * (gust ** 3) * slow_rand(m, 0.4, r)
        wh2 = unit(formant(white(m, r), ((1420, 50, 1.0),))) * (slow_rand(m, 0.25, r) ** 4)
        buffet = unit(fftfilt(white(m, r), 20, 90, 2)) * slow_rand(m, 1.5, r) ** 2 * gust
        return 0.55 * low + 0.6 * mid + 0.28 * hi + 0.2 * wh + 0.08 * wh2 + 0.5 * buffet
    return looped_noise(12.0, 1.5, build)


@snd("amb_rain_loop")
def _(r):
    def build(m):
        swell = slow_rand(m, 0.2, r, 0.7, 1.0)
        hiss = unit(fftfilt(white(m, r), 2200, 12000, 2, tilt=0.35))
        imp = (r.random(m) < 900.0 / SR) * r.exponential(1.0, m)               # drops on sheet metal roof
        patter = unit(fftfilt(imp, 900, 6500, 2, peaks=((2100, 3, 2), (3900, 4, 1.5))))
        imp2 = (r.random(m) < 14.0 / SR) * r.exponential(1.0, m)               # fat drips from gutters
        plock = unit(fftfilt(imp2, 250, 1400, 2, peaks=((520, 5, 4),)))
        wash = unit(fftfilt(white(m, r), 200, 1500, 2, tilt=0.5))
        return (0.45 * hiss + 0.55 * patter + 0.2 * wash) * swell + 0.3 * plock
    return looped_noise(10.0, 1.0, build)


@snd("amb_hum_loop")
def _(r):
    dur = 8.0
    n = N(dur)
    t = T(n)
    x = np.zeros(n)
    for f, a in ((50, 1.0), (100, 0.8), (150, 0.45), (200, 0.2), (250, 0.25), (350, 0.12), (450, 0.06), (100.25, 0.5)):
        x += a * np.sin(TAU * f * t + r.uniform(0, TAU)) * slow_rand(n, 0.4, r, 0.55, 1.0)
    buzz = fftfilt(softclip(np.sin(TAU * 100 * t) * 6, 3), 900, 5200, 2) * slow_rand(n, 0.7, r, 0.4, 1.0)
    flick = crackle(n, 5, r, 2000, 8000) * 0.5                                 # failing fluorescent starter
    room = fftfilt(white(n, r), 100, 2500, 2, tilt=0.5)
    y = 0.6 * unit(x) + 0.07 * unit(buzz) + 0.06 * unit(flick) + 0.05 * unit(room)
    return reverb(y, 0.8, 0.15, 3500)


@snd("amb_vent_loop")
def _(r):
    def build(m):
        air = fftfilt(white(m, r), 110, 2400, 2, tilt=0.5, peaks=((185, 5, 2.5), (372, 6, 2), (548, 6, 1.2), (1120, 5, 0.8)))
        air = unit(air) * slow_rand(m, 0.35, r, 0.75, 1.0)
        rumble = unit(fftfilt(white(m, r), 30, 120, 2)) * slow_rand(m, 0.5, r, 0.5, 1.0)
        return 0.7 * air + 0.4 * rumble
    dur = 10.0
    x = looped_noise(dur, 1.0, build)
    n = len(x)
    t = T(n)
    x *= 1 + 0.07 * np.sin(TAU * cyc(11.5, dur) * t) + 0.03 * np.sin(TAU * cyc(23, dur) * t)   # fan blades
    x += 0.05 * np.sin(TAU * cyc(92, dur) * t) * slow_rand(n, 0.4, r, 0.4, 1.0)                 # motor tone
    for at in (3.1, 7.6):                                                      # duct flexing
        place(x, unit(modal(0.4, r.uniform(210, 300), SHEET, r, 0.12, 0.6, 0.9)), N(at), 0.06, wrap=True)
    return x


@snd("amb_deep_loop")
def _(r):
    def build(m):
        rum = unit(fftfilt(white(m, r), 18, 95, 2, tilt=0.6)) * slow_rand(m, 0.15, r, 0.45, 1.0)
        groan = unit(formant(white(m, r), ((112, 14, 1.0), (167, 18, 0.7), (228, 26, 0.4)))) * slow_rand(m, 0.12, r) ** 3
        earth = unit(fftfilt(white(m, r) * grain_env(m, 14, r, (0.2, 0.9)), 30, 200, 2))        # distant settling
        return 0.8 * rum + 0.3 * groan + 0.25 * earth
    dur = 12.0
    x = looped_noise(dur, 2.0, build)
    n = len(x)
    t = T(n)
    x += 0.3 * np.sin(TAU * 31 * t) * slow_rand(n, 0.2, r, 0.3, 1.0) + 0.22 * np.sin(TAU * cyc(47.25, dur) * t + 1.0) * slow_rand(n, 0.2, r, 0.2, 1.0)
    return x


@snd("amb_chamber_loop")
def _(r):
    dur = 12.0
    n = N(dur)
    x = np.zeros(n)
    # standing waves of a huge room: narrow noise bands that slowly breathe independently
    for f, a in ((55, 1.0), (82.4, 0.8), (110.6, 0.7), (146.2, 0.5), (196.5, 0.4), (262, 0.28), (349, 0.16), (523, 0.08)):
        band = formant(white(n, r), ((f, f * 0.012 + 0.6, 1.0),))
        x += a * unit(band) * slow_rand(n, 0.14, r, 0.05, 1.0) ** 1.5
    air = unit(fftfilt(white(n, r), 1500, 7000, 2, tilt=0.6)) * slow_rand(n, 0.2, r, 0.4, 1.0)
    x = unit(x) + 0.05 * air
    for at, f in ((2.7, 1500), (8.9, 1250)):                                   # far drip echoing
        d = np.sin(TAU * phase(sweep(N(0.05), f, f * 1.8))) * np.exp(-T(N(0.05)) / 0.012)
        place(x, d, N(at), 0.2)
    return reverb(x, 3.2, 0.7, 3000)


def static_bed(m, r):
    hiss = unit(fftfilt(white(m, r), 450, 7500, 2, tilt=0.15))
    flutter = slow_rand(m, 7.0, r, 0.55, 1.0) * slow_rand(m, 0.6, r, 0.6, 1.0)
    pops = unit(crackle(m, 28, r, 600, 7000))
    sizzle = unit(fftfilt(white(m, r) * (r.random(m) < 0.25), 3000, 10000, 2)) * slow_rand(m, 3.0, r) ** 3
    return hiss * flutter + 0.45 * pops + 0.25 * sizzle


@snd("static_loop")
def _(r):
    def build(m):
        x = static_bed(m, r)
        drop = 1.0 - 0.85 * (slow_rand(m, 1.2, r) > 0.9)                        # brief signal dropouts
        return x * fftfilt(drop, 0, 60, 1, wrap=True)
    return looped_noise(6.0, 0.6, build)


@snd("static_tuned_loop")
def _(r):
    dur = 8.0
    x = looped_noise(dur, 0.8, lambda m: static_bed(m, r))
    n = len(x)
    t = T(n)
    wob = 1000.0 + 6.0 * slow_rand(n, 0.5, r, -1, 1)
    wob += 1000.0 - wob.mean()
    carrier = np.sin(TAU * phase(wob)) * slow_rand(n, 0.5, r, 0.35, 1.0)
    het_f = cyc(2350, dur) + 400 * np.sin(TAU * cyc(0.125, dur) * t)           # heterodyne whistle drifting past
    het = np.sin(TAU * phase(het_f)) * slow_rand(n, 0.3, r) ** 3
    hum = np.sin(TAU * 50 * t) + 0.5 * np.sin(TAU * 100 * t)
    y = 0.8 * x + 0.11 * carrier + 0.04 * het + 0.05 * hum
    return fftfilt(softclip(y, 1.3), 80, 6500, 2)


# --------------------------------------------------------------------------
# Ambience one-shots
# --------------------------------------------------------------------------


def drip(i, r):
    n = N(0.25)
    x = np.zeros(n)
    f = (1050, 1400, 820, 1750)[i - 1] * r.uniform(0.95, 1.05)
    m = N(0.06)
    b = np.sin(TAU * phase(sweep(m, f, f * r.uniform(1.6, 2.1), 0.7))) * np.exp(-T(m) / 0.014) * np.minimum(1, T(m) / 0.001)
    place(x, b, 0, 1.0)
    place(x, unit(click(r, 6, 2000, 9000, 1.2)), 0, 0.15)
    if i in (2, 4):                                                            # secondary droplet
        place(x, b[::1] * 0.5, N(r.uniform(0.07, 0.12)), 0.6)
    if i == 3:                                                                 # drop into a puddle: lower plunk
        place(x, thump(0.08, 420, 260, 0.02), N(0.004), 0.5)
    return reverb(x, (1.4, 1.0, 1.8, 1.2)[i - 1], 0.45, 5500, tail=(0.6, 0.45, 0.65, 0.5)[i - 1])


def creak(i, r):
    dur = (1.3, 1.9, 2.3)[i - 1]
    res = (((190, 40, 1), (410, 70, 0.9), (830, 110, 0.5), (1400, 200, 0.2)),
           ((120, 30, 1), (275, 50, 0.9), (610, 90, 0.5)),
           ((240, 50, 1), (530, 80, 0.8), (990, 140, 0.6), (1750, 220, 0.25)))[i - 1]
    lo, hi = ((9, 26), (6, 15), (22, 8))[i - 1]
    x = creak_src(dur, r, lo, hi, res) * bell(N(dur), 0.4, 0.8)
    if i == 2:
        place(x, metal_hit(0.5, 96, PLATE, r, 0.2, 0.7, 0.9, 0.5), N(1.4), 0.35, wrap=False)   # something gives
    x = fftfilt(x, 60, 3000, 2)
    return reverb(x, 1.8, 0.5, 2800, tail=0.6)[:N(2.5)]


def distant_metal(i, r):
    x = np.zeros(N(1.0))
    if i == 1:
        place(x, metal_hit(0.9, 160, PLATE, r, 0.4, 0.5, 0.7, 0.8), 0, 1.0)
    elif i == 2:
        place(x, metal_hit(0.8, 260, BAR, r, 0.35, 0.4, 0.6, 0.6), 0, 1.0)
        place(x, metal_hit(0.6, 275, BAR, r, 0.3, 0.4, 0.6, 0.5), N(0.28), 0.55)
        place(x, metal_hit(0.4, 268, BAR, r, 0.2, 0.4, 0.6, 0.4), N(0.44), 0.3)
    else:
        place(x, metal_hit(1.0, 66, SHEET, r, 0.6, 0.4, 0.7, 1.0), 0, 1.0)
        place(x, thump(0.5, 70, 35, 0.12), 0, 0.8)
    x = fftfilt(x, 50, 1500, 2)                                                # air and walls eat the highs
    y = reverb(x, 2.6, 1.6, 2200, tail=1.4)
    return y[:N(2.5)] * fade(np.ones(min(len(y), N(2.5))), 0.001, 0.4)


def distant_steps(i, r):
    n = N(2.0)
    x = np.zeros(n)
    at = 0.05
    gaps = (0.5, 0.46, 0.55, 0.62) if i == 1 else (0.3, 0.33, 0.29, 0.42, 0.5)
    for k, g in enumerate(gaps):
        s = thump(0.15, r.uniform(80, 105), 45, 0.03) + 0.5 * unit(fftfilt(white(N(0.15), r) * np.exp(-T(N(0.15)) / 0.02), 200, 1800, 2))
        place(x, s, N(at), r.uniform(0.6, 1.0) * (0.92 ** k if i == 1 else 1.0))
        at += g * r.uniform(0.94, 1.06)
    x = fftfilt(x, 40, 750, 2)
    y = reverb(x, 2.0, 1.3, 1800, tail=0.5)
    return y[:N(2.5)] * fade(np.ones(min(len(y), N(2.5))), 0.001, 0.3)


def whisper(i, r):
    dur = (1.4, 1.9, 1.6)[i - 1]
    v = garble(dur, 150, r, scale=(1.05, 0.95, 1.15)[i - 1], voiced=0.0, rate=(5.5, 4.2, 6.2)[i - 1], bw=2.2)
    v = fftfilt(v, 700, 7500, 2, tilt=-0.15, wrap=False)
    sib = fftfilt(white(len(v), r), 4500, 9500, 2, wrap=False) * grain_env(len(v), int(dur * 4), r, (0.04, 0.11))
    x = unit(v) + 0.35 * unit(sib)
    x *= fade(np.ones(len(x)), 0.08, 0.25)
    return reverb(x, 1.5, 0.4, 6000, tail=0.6)[:N(2.5)]


for _i in range(1, 5):
    reg(f"drip_{_i}", (lambda r, i=_i: drip(i, r)), 0.6)
for _i in range(1, 4):
    reg(f"creak_{_i}", (lambda r, i=_i: creak(i, r)), 0.6)
    reg(f"distant_metal_{_i}", (lambda r, i=_i: distant_metal(i, r)), 0.55)
    reg(f"whisper_{_i}", (lambda r, i=_i: whisper(i, r)), 0.5)
for _i in (1, 2):
    reg(f"distant_steps_{_i}", (lambda r, i=_i: distant_steps(i, r)), 0.5)

# --------------------------------------------------------------------------
# Player / co-op
# --------------------------------------------------------------------------


@snd("downed_hit", 0.85)
def _(r):
    n = N(1.3)
    t = T(n)
    x = np.zeros(n)
    place(x, thump(0.4, 105, 36, 0.09), 0, 1.0)                                # body impact
    place(x, unit(fftfilt(white(N(0.12), r) * np.exp(-T(N(0.12)) / 0.03), 80, 1800, 2)), 0, 0.7)
    place(x, unit(click(r, 12, 900, 3500, 2.5)), N(0.012), 0.5)                # crack
    gm = N(0.45)
    gasp = formant(white(gm, r), ((650, 220, 1), (1500, 300, 0.6), (2500, 400, 0.3)), wrap=False) * bell(gm, 0.12, 1.0)
    place(x, unit(gasp), N(0.1), 0.25)                                         # air knocked out
    ring = (np.sin(TAU * 3180 * t) + 0.7 * np.sin(TAU * 3243 * t)) * np.clip(t / 0.15, 0, 1) * np.exp(-t / 0.45)
    x += 0.07 * ring                                                           # tinnitus
    return softclip(reverb(fftfilt(x, 25, 6000, 2), 0.8, 0.2, 2500, tail=0.2), 1.6)


@snd("heartbeat_loop", 0.7)
def _(r):
    dur = 6.0
    n = N(dur)
    x = np.zeros(n)
    beats = 9
    for k in range(beats):
        at = k * dur / beats + 0.04
        lub = thump(0.2, 62, 36, 0.055) + 0.35 * unit(fftfilt(white(N(0.2), r) * np.exp(-T(N(0.2)) / 0.03), 30, 140, 2, wrap=False))
        dub = thump(0.16, 74, 44, 0.04) + 0.25 * unit(fftfilt(white(N(0.16), r) * np.exp(-T(N(0.16)) / 0.02), 40, 180, 2, wrap=False))
        g = r.uniform(0.9, 1.0)
        place(x, lub, N(at), g)
        place(x, dub, N(at + 0.21), 0.62 * g)
    return fftfilt(softclip(x, 1.5), 22, 220, 2)


@snd("revive_loop")
def _(r):
    dur = 6.0
    n = N(dur)
    t = T(n)
    x = np.zeros(n)
    for k in range(8):                                                         # steady working rhythm: compressions + cloth
        at = N(k * 0.75 + 0.05)
        place(x, thump(0.2, 88, 48, 0.04), at, 0.7)
        m = N(0.3)
        cloth = fftfilt(white(m, r) * (0.3 + grain_env(m, 12, r, (0.005, 0.03))), 600, 5000, 2, tilt=0.3, wrap=False) * bell(m, 0.25)
        place(x, unit(cloth), at - N(0.04), 0.3)
    swell = 0.5 + 0.5 * np.sin(TAU * cyc(1 / 1.5, dur) * t - 1.2)
    breath = unit(formant(white(n, r), ((600, 250, 1), (1400, 350, 0.5)))) * swell ** 2
    pad = sum(a * np.sin(TAU * cyc(f, dur) * t + r.uniform(0, TAU)) for f, a in ((146.8, 1.0), (220.3, 0.6), (293.2, 0.35), (147.4, 0.7)))
    x += 0.2 * breath + 0.1 * unit(pad) * (0.6 + 0.4 * swell)
    return reverb(x, 0.9, 0.2, 4000)


@snd("revive_done")
def _(r):
    n = N(1.2)
    x = np.zeros(n)
    m = N(0.42)
    src = white(m, r) + 0.4 * glottal(sweep(m, 140, 230), r, 0.08)
    w = np.linspace(0, 1, m)
    gasp = formant(src, ((500, 200, 1), (1300, 300, 0.7), (2500, 400, 0.4)), wrap=False) * (1 - w) + \
        formant(src, ((850, 260, 1), (2000, 350, 0.8), (3100, 450, 0.5)), wrap=False) * w
    place(x, unit(gasp) * bell(m, 0.7, 1.0) * np.linspace(0.3, 1, m), 0, 0.8)   # sharp inhale
    for f, g in ((196.0, 0.5), (293.7, 0.4), (392.0, 0.3)):                    # warm resolution
        place(x, unit(modal(0.8, f, (1, 2.0, 3.0, 4.02), r, 0.5, 0.8, 1.4, 0.002)), N(0.36), g)
    place(x, thump(0.2, 70, 40, 0.05), N(0.36), 0.5)
    return reverb(x, 1.4, 0.35, 5000, tail=0.7)


@snd("ping", 0.6)
def _(r):
    x = np.zeros(N(0.3))
    place(x, unit(modal(0.3, 1318.5, (1, 1.5, 2.76, 4.1), r, 0.09, 0.6, 1.0, 0.001)), 0, 1.0)
    place(x, unit(modal(0.2, 659.3, (1, 2.0), r, 0.06, 0.5, 1.2, 0.001)), 0, 0.4)
    place(x, unit(click(r, 3, 1500, 7000, 0.5)), 0, 0.2)
    return reverb(x, 1.0, 0.35, 6000, tail=0.4)


@snd("death_sting", 0.9)
def _(r):
    n = N(1.7)
    t = T(n)
    x = np.zeros(n)
    rm = N(0.3)
    rev = fftfilt(white(rm, r), 300, 5000, 2, wrap=False) * np.linspace(0, 1, rm) ** 3     # reverse suck-in
    place(x, unit(rev), 0, 0.5)
    at = N(0.3)
    for f in (49.0, 51.9, 73.4, 98.0, 103.8, 155.6):                           # dissonant low cluster
        place(x, unit(modal(1.4, f, (1, 2.0, 3.01, 4.03, 5.05, 6.1, 7.2), r, 0.9, 0.5, 0.9, 0.003)), at, 0.4)
    place(x, thump(1.2, 80, 27, 0.35, curve=0.3), at, 1.0)
    fall = fftfilt(white(n - at, r), 100, 3000, 2, wrap=False) * np.exp(-T(n - at) / 0.25)
    place(x, unit(fall), at, 0.5)
    hi = np.sin(TAU * phase(sweep(n - at, 1870, 1810))) * np.exp(-T(n - at) / 0.6) * 0.05   # flatline whine
    place(x, hi, at, 1.0)
    return softclip(reverb(softclip(x, 1.4), 2.2, 0.4, 3500, tail=0.8), 1.6)


@snd("flashlight_click", 0.55)
def _(r):
    n = N(0.15)
    x = np.zeros(n)
    for at, g, f in ((0.0, 1.0, 1900), (0.062, 0.6, 2300)):
        place(x, unit(modal(0.05, f, (1, 1.62, 2.4), r, 0.006, 0.2, 0.7)), N(at), 0.6 * g)
        place(x, unit(click(r, 2.5, 2000, 10000, 0.3)), N(at), 0.7 * g)
        place(x, thump(0.03, 500, 250, 0.004), N(at), 0.5 * g)
    return x


# --------------------------------------------------------------------------
# UI
# --------------------------------------------------------------------------


@snd("ui_click", 0.5)
def _(r):
    x = np.zeros(N(0.15))
    place(x, thump(0.08, 260, 110, 0.012), 0, 1.0)
    place(x, unit(click(r, 4, 700, 4500, 0.8)), 0, 0.5)
    place(x, unit(modal(0.1, 880, BAR, r, 0.02, 0.3, 1.0)), 0, 0.2)
    return x


@snd("ui_hover", 0.3)
def _(r):
    n = N(0.15)
    x = 0.4 * unit(fftfilt(white(n, r), 2500, 8000, 2)) * np.exp(-T(n) / 0.02)   # tiny static puff
    place(x, unit(click(r, 2, 1800, 7000, 0.4)), 0, 0.6)
    place(x, unit(modal(0.08, 1650, (1, 1.5), r, 0.012, 0.3, 1.0)), 0, 0.25)
    return x


@snd("ui_back", 0.5)
def _(r):
    x = np.zeros(N(0.2))
    place(x, thump(0.08, 300, 150, 0.01), 0, 0.7)
    place(x, unit(click(r, 3, 900, 5000, 0.6)), 0, 0.4)
    place(x, thump(0.1, 170, 70, 0.018), N(0.06), 1.0)
    place(x, unit(click(r, 5, 400, 3000, 1.0)), N(0.06), 0.4)
    return x


@snd("autosave_tick", 0.4)
def _(r):
    n = N(0.4)
    x = np.zeros(n)
    for at in (0.0, 0.09):
        place(x, unit(click(r, 4, 900, 5000, 0.8)), N(at), 0.6)
        place(x, thump(0.05, 240, 120, 0.008), N(at), 0.6)
    m = N(0.22)
    tape = fftfilt(white(m, r), 500, 3500, 2, wrap=False) * bell(m, 0.5) * (0.6 + 0.4 * np.sin(TAU * 43 * T(m)))
    place(x, unit(tape), N(0.12), 0.25)                                        # tape head writing
    chirp = np.sin(TAU * 1480 * T(m)) * gate_bits(m, 60, r, 0.5) * bell(m, 0.5)
    place(x, chirp, N(0.12), 0.08)
    return x


@snd("countdown_tick", 0.6)
def _(r):
    x = np.zeros(N(0.2))
    place(x, unit(modal(0.15, 1150, BAR, r, 0.02, 0.2, 0.8)), 0, 0.5)
    place(x, thump(0.1, 190, 80, 0.02), 0, 1.0)
    place(x, unit(click(r, 3, 1200, 8000, 0.5)), 0, 0.4)
    return reverb(x, 0.4, 0.15, 5000, tail=0.1)


@snd("countdown_go", 0.85)
def _(r):
    n = N(1.0)
    x = np.zeros(n)
    place(x, metal_hit(0.8, 62, PLATE, r, 0.4, 0.5, 0.7, 1.0), 0, 0.9)
    place(x, thump(0.8, 90, 30, 0.2, curve=0.3), 0, 1.0)
    m = N(0.7)
    w = np.linspace(0, 1, m)
    whoosh = fftfilt(white(m, r), 400, 3000, 2, wrap=False) * (1 - w) + fftfilt(white(m, r), 2000, 9000, 2, wrap=False) * w
    place(x, unit(whoosh) * np.exp(-T(m) / 0.2), N(0.01), 0.4)
    place(x, unit(crackle(m, 400, r)) * np.exp(-T(m) / 0.15), 0, 0.3)
    return softclip(reverb(x, 1.4, 0.3, 4500, tail=0.5), 1.6)


# --------------------------------------------------------------------------
# Music
# --------------------------------------------------------------------------


def drone_voice(n, dur, f, r, detune=0.004, voices=3):
    t = T(n)
    x = np.zeros(n)
    for _k in range(voices):
        ff = cyc(f * (1 + r.uniform(-detune, detune)), dur)
        fr = (ff * t + r.random()) % 1.0
        x += 2 * fr - 1
    return x


def bowed(n, f, r, bw=1.2):
    """Bowed-metal partial: very narrow noise band (shimmers, never static)."""
    return unit(formant(white(n, r), ((f, bw, 1.0), (f * 2.003, bw * 2, 0.3), (f * 3.01, bw * 3, 0.12))))


@snd("music_menu_loop", 0.5)
def _(r):
    dur = 24.0
    n = N(dur)
    t = T(n)
    saw = drone_voice(n, dur, 36.71, r) + 0.7 * drone_voice(n, dur, 73.42, r) + 0.25 * drone_voice(n, dur, 110.0, r, voices=2)
    breathe = slow_rand(n, 0.06, r)
    dark = unit(fftfilt(saw, 25, 170, 2))
    open_ = unit(fftfilt(saw, 25, 620, 2))
    x = dark * (1 - 0.6 * breathe) + open_ * 0.5 * breathe
    x *= 0.7 + 0.3 * np.sin(TAU * cyc(1 / 12.0, dur) * t)
    # sparse bowed-metal tones drifting in and out (D minor with a flat second)
    for f, g, ph in ((293.7, 0.2, 0.0), (311.1, 0.1, 0.37), (440.0, 0.14, 0.6), (587.3, 0.07, 0.8), (155.6, 0.16, 0.2)):
        gate = np.clip(np.sin(TAU * (t / dur - ph)) * 1.6 - 0.75, 0, 1) ** 1.5 * slow_rand(n, 0.3, r, 0.5, 1.0)
        x += g * bowed(n, f, r) * gate
    for at, f in ((7.4, 73.42), (16.9, 69.3)):                                 # lonely low piano-like strikes
        place(x, unit(modal(6.0, f, (1, 2.0, 3.0, 4.02, 5.04, 6.07, 7.1, 8.2), r, 2.4, 0.35, 1.0, 0.002)), N(at), 0.32)
    x += 0.05 * unit(fftfilt(white(n, r), 1500, 6000, 2, tilt=0.5)) * slow_rand(n, 0.1, r) ** 2   # air
    return softclip(reverb(x, 3.5, 0.55, 3200), 1.3)


@snd("music_tension_loop", 0.5)
def _(r):
    dur = 16.0
    n = N(dur)
    t = T(n)
    x = np.zeros(n)
    for k in range(24):                                                        # 90 bpm sub pulse, every 4th accented
        acc = 1.0 if k % 4 == 0 else 0.55
        place(x, thump(0.35, 58, 34, 0.09), N(k * dur / 24), 0.55 * acc)
    rise = (t / dur) ** 1.5
    arc = np.sin(np.pi * t / dur) ** 2                                         # swells mid-loop, returns to start level
    for f, g in ((1244.5, 1.0), (1318.5, 0.9), (1396.9, 0.8), (622.3, 0.7), (659.3, 0.6)):   # minor-second string cluster
        trem = 0.75 + 0.25 * np.sin(TAU * cyc(r.uniform(5, 8), dur) * t + r.uniform(0, TAU))
        x += 0.085 * g * bowed(n, f, r, 2.5) * trem * (0.25 + 0.75 * arc)
    low = unit(fftfilt(drone_voice(n, dur, 41.2, r) + drone_voice(n, dur, 43.65, r, voices=2), 25, 260, 2))
    x += 0.4 * low * (0.6 + 0.4 * np.sin(TAU * cyc(0.375, dur) * t))
    for at in (5.2, 11.6, 13.9):                                               # metal scrapes
        sc = creak_src(1.4, r, 30, 90, ((700, 120, 1), (1650, 200, 0.8), (2900, 320, 0.5))) * bell(N(1.4), 0.6)
        place(x, sc, N(at), 0.09)
    tick = unit(crackle(n, 6, r, 2000, 9000))
    x += 0.04 * tick * (0.3 + 0.7 * arc)
    del rise
    return softclip(reverb(x, 2.4, 0.4, 4500), 1.4)


def radio_fx(v, r, static=0.25, lo=380, hi=2900):
    """Degraded narrow-band radio channel: band-limit, overdrive, fades, static."""
    n = len(v)
    x = fftfilt(unit(v), lo, hi, 4, peaks=((1250, 2, 1.2), (2300, 3, 0.8)), wrap=False)
    x = softclip(unit(x) * 3.0, 2.5)
    k = 5                                                                      # crude sample-rate crush (~8.8 kHz)
    x = np.repeat(x[::k], k)[:n]
    if len(x) < n:
        x = np.pad(x, (0, n - len(x)))
    x = fftfilt(x, lo, hi + 600, 3, wrap=False)
    fadeenv = slow_rand(n, 1.3, r, 0.35, 1.0) * (1.0 - 0.8 * fftfilt((slow_rand(n, 2.5, r) > 0.93).astype(float), 0, 40, 1, wrap=True))
    st = static_bed(n, r)
    st = fftfilt(st, 300, 5000, 2, wrap=False)
    return unit(x) * fadeenv + static * unit(st) * (1.25 - fadeenv)


def voice_radio(i, r):
    dur = (2.4, 3.2, 4.0, 5.2, 2.8, 3.6, 4.6, 5.8)[i - 1]
    f0 = (105, 190, 120, 212, 92, 176, 132, 228)[i - 1]
    scale = 1.0 if f0 < 150 else 1.16                                          # shorter vocal tract for higher voices
    rate = (4.8, 5.2, 4.2, 5.0, 3.8, 5.6, 4.5, 4.9)[i - 1]
    pre, post = 0.14, 0.2
    v = garble(dur - pre - post, f0, r, scale=scale, rate=rate, breath=0.15)
    n = N(dur)
    body = np.zeros(n)
    place(body, v, N(pre), 1.0, wrap=False)
    x = radio_fx(body, r, static=(0.22, 0.3, 0.2, 0.35, 0.25, 0.3, 0.4, 0.28)[i - 1])
    x *= fade(np.ones(n), 0.004, 0.03)
    place(x, unit(click(r, 14, 500, 4000, 3)), 0, 0.6, wrap=False)              # squelch open
    place(x, unit(click(r, 25, 400, 3500, 6)), n - N(0.06), 0.5, wrap=False)    # squelch tail
    return x


for _i in range(1, 9):
    reg(f"voice_radio_{_i}", (lambda r, i=_i: voice_radio(i, r)), 0.7)


@snd("ending_broadcast", 0.8)
def _(r):
    dur = 20.0
    n = N(dur)
    t = T(n)
    st = static_bed(n, r)
    lock = np.clip(t / 11.0, 0, 1) ** 2                                        # signal slowly locks in
    wob = 1000.0 + (1 - lock) * 55 * slow_rand(n, 1.2, r, -1, 1) + (1 - lock) * 130 * np.exp(-t / 2.0)
    carrier = np.sin(TAU * phase(wob)) + 0.3 * np.sin(TAU * phase(wob * 2)) * lock
    carrier *= (0.12 + 0.88 * lock) * (0.8 + 0.2 * slow_rand(n, 2.0, r))
    data = np.sin(TAU * 1500 * t) * gate_bits(n, 30, r, 0.5) * np.clip((t - 6) / 2, 0, 1) * np.clip((13.2 - t) / 0.5, 0, 1)
    hum = (np.sin(TAU * 60 * t) + 0.6 * np.sin(TAU * 120 * t) + 0.3 * np.sin(TAU * 180 * t)) * np.clip(t / 8, 0, 1)
    x = st * (0.75 - 0.5 * lock) * np.clip(t / 1.5, 0, 1) + 0.33 * carrier + 0.1 * data + 0.18 * hum
    duck = 1.0 - 0.75 * np.clip((t - 12.6) / 0.6, 0, 1)
    x *= duck                                                                  # carrier yields to... something
    # the "voice": slow, layered, wrong. Two detuned garbles + a choir-like sustained formant
    vd = 5.6
    v1 = garble(vd, 86, r, scale=0.8, rate=2.1, bw=1.3, breath=0.2, f0_range=0.1)
    v2 = garble(vd, 129.5, r, scale=0.92, rate=2.1, bw=1.3, breath=0.2, f0_range=0.1)
    m = N(vd)
    choir = formant(glottal(np.full(m, 64.5) * (1 + 0.01 * np.sin(TAU * 4.6 * T(m))), r, 0.04),
                    ((430, 90, 1), (760, 110, 0.8), (2500, 200, 0.3)), wrap=False) * bell(m, 0.6, 0.7)
    voice = unit(v1) + 0.7 * unit(v2[:m]) + 0.8 * unit(choir)
    voice = radio_fx(voice, r, static=0.12, lo=250, hi=3400) * bell(m, 0.3, 0.6)
    voice = reverb(voice, 2.5, 0.5, 3500, tail=0.0)[:m]
    place(x, voice, N(13.0), 0.85, wrap=False)
    cut = N(18.75)                                                             # transmission cuts dead
    x[cut:] = 0
    place(x, unit(click(r, 30, 200, 5000, 6)), cut, 0.8, wrap=False)
    tail = static_bed(n - cut, r) * np.exp(-T(n - cut) / 0.35) * 0.3
    x[cut:] += tail
    return softclip(x, 1.4) * fade(np.ones(n), 0.5, 0.2)


@snd("ending_silence", 0.7)
def _(r):
    dur = 20.0
    n = N(dur)
    t = T(n)
    # everything is one machine spinning down
    spin = np.clip(1 - t / 10.5, 0, 1) ** 1.6
    rate = 2.0 + 25.0 * spin
    eng = engine(n, rate, r) * (0.05 + 0.95 * spin) * np.clip((11.5 - t) / 1.0, 0, 1)
    turb = np.sin(TAU * phase(90 + 520 * spin ** 1.2)) * spin ** 2 * 0.12       # turbine whine falling
    hum = np.zeros(n)
    for f, a, off in ((50, 1.0, 9.5), (100, 0.8, 8.2), (150, 0.5, 6.0), (250, 0.3, 4.4), (350, 0.2, 2.8)):
        hum += a * np.sin(TAU * f * t + r.uniform(0, TAU)) * np.clip((off - t) / 0.08, 0, 1)   # breakers dropping one by one
    air = unit(fftfilt(white(n, r), 110, 2200, 2, tilt=0.5, peaks=((185, 5, 2), (372, 6, 2)), wrap=False)) * np.clip(1 - t / 7.5, 0, 1) ** 2
    x = 0.8 * eng + turb + 0.22 * unit(hum) + 0.35 * air
    for off in (9.5, 8.2, 6.0, 4.4, 2.8):
        place(x, metal_hit(0.3, r.uniform(110, 170), PLATE, r, 0.08, 0.9, 0.9, 1.0), N(off), 0.35, wrap=False)
    place(x, creak_src(1.6, r, 14, 4, ((150, 40, 1), (340, 70, 0.8), (780, 120, 0.4))), N(10.6), 0.1, wrap=False)
    for at, g in ((11.9, 0.12), (12.6, 0.07), (13.9, 0.045), (15.8, 0.025)):   # cooling metal ticks, further apart
        place(x, unit(modal(0.3, r.uniform(900, 1700), BAR, r, 0.05, 0.3, 0.8)), N(at), g, wrap=False)
    x = reverb(softclip(x, 1.3), 1.8, 0.3, 3500, tail=0.0)[:n]
    room = unit(fftfilt(white(n, r), 40, 600, 2, tilt=0.6, wrap=False)) * 0.004  # bare room tone (~-48 dB)
    d = np.sin(TAU * phase(sweep(N(0.05), 1300, 2300))) * np.exp(-T(N(0.05)) / 0.012)
    dr = np.zeros(n)
    place(dr, d, N(17.6), 0.03, wrap=False)
    x = x / (np.max(np.abs(x)) + 1e-9) + room + reverb(dr, 1.4, 0.5, 5000, tail=0.0)[:n]
    return x * fade(np.ones(n), 0.3, 1.5)


# --------------------------------------------------------------------------
# Scares (scripts/client/scare_fx.gd). Peaks are kept at or below -3.7 dBFS (0.65)
# and every scare plays at volume_db <= 0, well under the Master limiter.
# --------------------------------------------------------------------------

SCARE_PEAK = 0.65


@snd("scare_sting_1", SCARE_PEAK)
def _(r):
    """Reverse-swell into a dissonant string cluster: the 'you turned around' sting."""
    n = N(2.2)
    t = T(n)
    x = np.zeros(n)
    sw = N(0.55)
    swell = fftfilt(white(sw, r), 500, 7000, 2, wrap=False) * np.linspace(0, 1, sw) ** 3
    place(x, unit(swell), 0, 0.55)
    at = sw
    m = n - at
    env = np.minimum(1, T(m) / 0.01) * np.exp(-T(m) / 0.7)
    cl = sum(bowed(m, f, r, 6.0) * g for f, g in ((1244.5, 1.0), (1318.5, 0.9), (1864.7, 0.6), (622.3, 0.7)))
    place(x, unit(cl) * env, at, 0.8)
    place(x, thump(0.5, 70, 32, 0.12, curve=0.4), at, 0.7)
    return softclip(reverb(x, 1.8, 0.35, 5000, tail=0.6), 1.2)[:n]


@snd("scare_sting_2", SCARE_PEAK)
def _(r):
    """Metal stab: struck plate + screech partials + sub hit."""
    n = N(1.8)
    x = np.zeros(n)
    place(x, metal_hit(1.6, 92, PLATE, r, 0.6, 0.45, 0.6, 1.0), 0, 0.9)
    m = N(1.0)
    scr = np.sin(TAU * phase(sweep(m, 2350, 2120))) + 0.7 * np.sin(TAU * phase(sweep(m, 2490, 2210)))
    place(x, scr * np.exp(-T(m) / 0.25) * np.minimum(1, T(m) / 0.004), 0, 0.12)
    place(x, thump(0.6, 95, 30, 0.15, curve=0.3), 0, 1.0)
    return softclip(reverb(fftfilt(x, 30, 9000, 2), 1.6, 0.3, 4000, tail=0.5), 1.3)[:n]


@snd("scare_sting_3", SCARE_PEAK)
def _(r):
    """Low cluster swell with a sub drop - no transient (the 'something is there' sting)."""
    n = N(2.6)
    t = T(n)
    env = np.clip(t / 0.9, 0, 1) ** 2 * np.exp(-np.clip(t - 1.0, 0, None) / 0.6)
    low = drone_voice(n, 2.6, 55.0, r) + drone_voice(n, 2.6, 58.27, r, voices=2) + 0.6 * drone_voice(n, 2.6, 82.4, r, voices=2)
    x = unit(fftfilt(low, 30, 700, 2, wrap=False)) * env
    x += 0.35 * bowed(n, 932.3, r, 3.0) * env
    drop = np.sin(TAU * phase(sweep(n, 70, 28))) * env
    x += 0.5 * drop
    return softclip(reverb(x, 2.2, 0.3, 3000, tail=0.4), 1.3)[:n]


def scare_impact_far(i, r):
    x = np.zeros(N(1.2))
    if i == 1:
        place(x, metal_hit(1.1, 74, SHEET, r, 0.7, 0.4, 0.7, 1.0), 0, 1.0)
        place(x, thump(0.6, 80, 30, 0.15), 0, 0.9)
    else:
        for at, g, f in ((0.0, 1.0, 120), (0.21, 0.6, 128), (0.47, 0.35, 118)):   # something heavy tips over
            place(x, metal_hit(0.7, f, PLATE, r, 0.35, 0.5, 0.7, 0.8), N(at), g)
            place(x, thump(0.3, 90, 40, 0.06), N(at), 0.6 * g)
    x = fftfilt(x, 40, 2200, 2)
    y = reverb(x, 2.4, 1.2, 2400, tail=1.2)
    return y[:N(3.0)] * fade(np.ones(min(len(y), N(3.0))), 0.001, 0.5)


for _i in (1, 2):
    reg(f"scare_impact_far_{_i}", (lambda r, i=_i: scare_impact_far(i, r)), SCARE_PEAK)


@snd("scare_door_slam", SCARE_PEAK)
def _(r):
    n = N(2.0)
    x = np.zeros(n)
    place(x, thump(0.5, 110, 34, 0.1, curve=0.4), 0, 1.0)
    place(x, metal_hit(1.2, 64, SHEET, r, 0.5, 0.5, 0.7, 1.0), 0, 0.8)
    for _k in range(5):                                                        # frame rattle
        place(x, unit(modal(0.12, r.uniform(400, 900), BAR, r, 0.04, 0.4, 0.6)), N(r.uniform(0.03, 0.3)), r.uniform(0.1, 0.25))
    return softclip(reverb(fftfilt(x, 30, 5000, 2), 1.6, 0.45, 3000, tail=0.5), 1.2)[:n]


@snd("scare_chair_scrape", SCARE_PEAK)
def _(r):
    dur = 1.3
    res = ((260, 60, 1), (540, 90, 0.8), (1150, 160, 0.5), (2300, 260, 0.2))
    x = creak_src(dur, r, 45, 70, res, wobble=0.5) * bell(N(dur), 0.45, 0.7)
    grit = fftfilt(white(N(dur), r), 1500, 6000, 2, wrap=False) * bell(N(dur), 0.45, 0.7)
    x = unit(x) + 0.25 * unit(grit)
    place(x, thump(0.12, 120, 60, 0.03), N(dur - 0.15), 0.4)                   # leg settles
    return reverb(fftfilt(x, 80, 5000, 2), 1.2, 0.35, 4000, tail=0.4)


@snd("scare_steam", SCARE_PEAK)
def _(r):
    n = N(2.6)
    t = T(n)
    env = np.minimum(1, t / 0.03) * np.exp(-t / 0.9) * (0.85 + 0.15 * slow_rand(n, 9.0, r))
    hiss = fftfilt(white(n, r), 1800, 11000, 2, tilt=0.2, wrap=False) * env
    place(hiss, thump(0.15, 160, 70, 0.03), 0, 0.5)                            # valve pop
    return reverb(hiss, 0.9, 0.25, 7000, tail=0.3)[:n]


def scare_whisper_close(i, r):
    dur = (1.6, 2.2)[i - 1]
    v = garble(dur, 140, r, scale=(1.0, 0.92)[i - 1], voiced=0.0, rate=(4.0, 3.2)[i - 1], bw=2.4)
    v = fftfilt(v, 500, 8000, 2, tilt=-0.1, wrap=False)
    breath = fftfilt(white(len(v), r), 300, 2500, 2, wrap=False) * bell(len(v), 0.75 if i == 2 else 0.3, 1.2)
    x = unit(v) + (0.6 if i == 2 else 0.2) * unit(breath)
    x *= fade(np.ones(len(x)), 0.12, 0.3)
    return reverb(x, 0.4, 0.08, 7000, tail=0.15)                               # dry: it is right here


for _i in (1, 2):
    reg(f"scare_whisper_close_{_i}", (lambda r, i=_i: scare_whisper_close(i, r)), 0.5)


def scare_radio_burst(i, r):
    dur = (2.6, 3.2, 3.8)[i - 1]
    f0 = (118, 196, 102)[i - 1]
    v = garble(dur - 0.4, f0, r, scale=1.0 if f0 < 150 else 1.15, rate=(5.4, 4.6, 3.9)[i - 1], breath=0.2)
    n = N(dur)
    body = np.zeros(n)
    place(body, v, N(0.2), 1.0, wrap=False)
    x = radio_fx(body, r, static=(0.45, 0.55, 0.5)[i - 1])
    burst = static_bed(N(0.2), r)
    place(x, unit(burst), 0, 0.8, wrap=False)                                  # the burst that makes you jump
    x *= fade(np.ones(n), 0.002, 0.05)
    return x


for _i in (1, 2, 3):
    reg(f"scare_radio_burst_{_i}", (lambda r, i=_i: scare_radio_burst(i, r)), SCARE_PEAK)


@snd("scare_tile_drop", SCARE_PEAK)
def _(r):
    n = N(1.6)
    x = np.zeros(n)
    place(x, unit(modal(0.4, 1350, (1, 1.48, 2.3, 3.1, 4.4), r, 0.06, 0.6, 0.9)), 0, 0.8)
    place(x, thump(0.12, 180, 90, 0.02), 0, 0.6)
    shards = fftfilt(white(N(0.6), r) * grain_env(N(0.6), 26, r, (0.002, 0.01)), 2500, 10000, 2, wrap=False)
    place(x, unit(shards) * np.exp(-T(N(0.6)) / 0.18), N(0.01), 0.6)
    for at, g in ((0.32, 0.3), (0.55, 0.15)):                                  # fragments skitter
        place(x, unit(modal(0.15, r.uniform(1800, 2600), (1, 1.6, 2.4), r, 0.03, 0.5, 1.0)), N(at), g)
    return reverb(x, 1.3, 0.4, 6000, tail=0.5)[:n]


@snd("scare_lamp_creak", SCARE_PEAK)
def _(r):
    n = N(3.4)
    x = np.zeros(n)
    res = ((330, 50, 1), (720, 90, 0.8), (1500, 160, 0.4))
    for k, at in enumerate((0.0, 1.15, 2.25)):                                  # one creak per swing, dying
        m = N(0.7)
        c = creak_src(0.7, r, 18, 30, res, wobble=0.4) * bell(m, 0.5, 1.0)
        place(x, unit(c), N(at), 0.9 * (0.75 ** k))
        place(x, unit(modal(0.3, 2100, BAR, r, 0.05, 0.3, 0.8)), N(at + 0.35), 0.08 * (0.75 ** k))   # chain link
    return reverb(fftfilt(x, 100, 4500, 2), 1.4, 0.4, 4000, tail=0.4)[:n]


# --------------------------------------------------------------------------
# Driver
# --------------------------------------------------------------------------


def expected_ids():
    return [name for name, _f, _p, _l in REG]


def build(name, fn, peak, loop):
    global _WRAP
    r = np.random.default_rng([SEED, zlib.crc32(name.encode("utf-8"))])
    _WRAP = loop
    try:
        x = np.asarray(fn(r), dtype=np.float64)
    finally:
        _WRAP = False
    x = x - np.mean(x)
    if not loop:
        x = fade(x, 0.001, 0.012)
    x = x / (np.max(np.abs(x)) + 1e-12) * peak
    return np.round(x * 32767.0).astype("<i2")


def write_wav(path: Path, pcm: np.ndarray):
    with wave.open(str(path), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm.tobytes())


def read_wav(path: Path):
    with wave.open(str(path), "rb") as w:
        assert w.getnchannels() == 1 and w.getsampwidth() == 2 and w.getframerate() == SR, f"bad format: {path.name}"
        return np.frombuffer(w.readframes(w.getnframes()), dtype="<i2")


def analyse(name, pcm, loop):
    """Returns (row_text, list_of_problems)."""
    x = pcm.astype(np.float64) / 32768.0
    peak = float(np.max(np.abs(x))) if len(x) else 0.0
    rm = rms(x) if len(x) else 0.0
    dur = len(x) / SR
    pk_db = 20 * np.log10(peak + 1e-12)
    rms_db = 20 * np.log10(rm + 1e-12)
    clipped = int(np.sum(np.abs(pcm.astype(np.int32)) >= 32767))
    problems = []
    if peak < 0.05 or rms_db < -50.0:
        problems.append("SILENT")
    if clipped > 0 or peak > 0.97:
        problems.append(f"CLIPPED({clipped})")
    seam = ""
    if loop:
        d = np.abs(np.diff(x))
        jump = abs(x[0] - x[-1])
        ratio = jump / (np.max(d) + 1e-12)
        seam = f"{ratio:5.2f}"
        if ratio > 1.5:
            problems.append("LOOP_SEAM")
        if not 5.9 <= dur <= 30.1:
            problems.append("LOOP_LEN")
    elif dur > 25.1 or dur < 0.14:
        problems.append("LENGTH")
    row = f"{name:<26}{dur:7.2f}s {pk_db:7.1f} {rms_db:7.1f} {seam:>6}  {'OK' if not problems else ','.join(problems)}"
    return row, problems


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--only", default="", help="only (re)generate ids starting with this prefix")
    ap.add_argument("--check", action="store_true", help="do not generate, only verify the files on disk")
    ap.add_argument("--out", default=str(OUT_DIR), help="output directory (default: assets/sounds)")
    args = ap.parse_args(argv)
    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)

    if not args.check:
        for name, fn, peak, loop in REG:
            if args.only and not name.startswith(args.only):
                continue
            write_wav(out / f"{name}.wav", build(name, fn, peak, loop))

    print(f"{'id':<26}{'length':>8} {'peak dB':>7} {'rms dB':>7} {'seam':>6}  status")
    print("-" * 66)
    bad = []
    total = 0.0
    size = 0
    for name, _fn, _peak, loop in REG:
        p = out / f"{name}.wav"
        if not p.exists():
            print(f"{name:<26}{'':>31}MISSING")
            bad.append((name, ["MISSING"]))
            continue
        pcm = read_wav(p)
        row, problems = analyse(name, pcm, loop)
        print(row)
        total += len(pcm) / SR
        size += p.stat().st_size
        if problems:
            bad.append((name, problems))
    stray = sorted(q.stem for q in out.glob("*.wav") if q.stem not in set(expected_ids()))
    print("-" * 66)
    print(f"{len(REG)} sounds expected, {len(REG) - len([b for b in bad if 'MISSING' in b[1]])} present, "
          f"{total:.1f} s total, {size / 1e6:.1f} MB")
    if stray:
        print("note: unexpected extra wav files:", ", ".join(stray))
    if bad:
        print("FAILED:", "; ".join(f"{n} [{','.join(p)}]" for n, p in bad))
        return 1
    print("ALL OK (none missing, none silent, none clipped, all loop seams continuous)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
