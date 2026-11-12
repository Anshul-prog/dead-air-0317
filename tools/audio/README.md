# tools/audio - procedural sound generator

`generate_audio.py` synthesizes **every** sound in DEAD AIR: 03:17 from scratch
(103 files, 16-bit mono 44.1 kHz WAV) into `assets/sounds/`. No samples, no
downloads, no third-party audio: the output is original, project-owned work.

## Run

From the project root (Python 3.10+, the only dependency is numpy):

    python tools/audio/generate_audio.py

If numpy is not installed globally, use a local venv (ignored by git):

    python -m venv tools/audio/.venv
    tools\audio\.venv\Scripts\python -m pip install -r tools/audio/requirements.txt
    tools\audio\.venv\Scripts\python tools/audio/generate_audio.py

Takes about 35 s. Options:

| flag | effect |
|------|--------|
| `--only <prefix>` | regenerate only ids starting with the prefix, e.g. `--only listener_` |
| `--check` | generate nothing, just verify the files already on disk |
| `--out <dir>` | write somewhere other than `assets/sounds` |

After each run a table (length, peak dBFS, RMS dBFS, loop-seam ratio) is printed
and the script exits non-zero if any file is missing, silent (peak below -26 dBFS
or RMS below -50 dBFS), clipped (any full-scale sample, or peak above -0.3 dBFS),
the wrong length, or - for `*_loop` files - discontinuous at the loop point.

## Determinism

Each file's random generator is seeded from `SEED` (317) plus the CRC32 of its
own id, so output does not depend on generation order and `--only` reproduces
exactly the same audio as a full run. Change `SEED` to get a different take of
everything. (Bit-exactness holds across runs on the same numpy build; a
different numpy/FFT version may differ in the last bit.)

## How the sounds are made

A small numpy DSP toolkit at the top of the script:

- `fftfilt` - zero-phase band filter with resonant peaks and spectral tilt
- `formant` - parallel resonator bank (vowels, hinge and body resonances)
- `modal` / `metal_hit` - inharmonic decaying partials for struck metal
- `glottal` + `garble` - pulse-train voice source and syllable-rhythm babble
- `creak_src` - stick-slip friction pulses through resonances
- `reverb` - impulse response of a bank of feedback (comb) delays plus a
  diffuse tail, applied by FFT convolution
- `softclip`, `slow_rand` (smooth periodic modulation), `grain_env`, `crackle`

Loops are seamless: while a loop is built every FFT operation is circular and
tonal parts use an integer number of cycles; the noise-based ambiences are built
longer than needed and the overhang is equal-power crossfaded into the head
(`xfade_loop`).

To add a sound: write a function that takes the rng and returns a float array,
register it with `@snd("id")` (ids ending in `_loop` are treated as loops), run
the generator, and list the id in `docs/AUDIO.md`.
