#!/usr/bin/env python3
"""Cut, trim and normalize the custom spell / shield SFX (SFX_INTEGRATION_PLAN.md).

    python3 tools/process_sfx.py [--src raw_audio/SFX] [--out assets/audio]

Needs ffmpeg (on PATH, or FFMPEG=/path/to/ffmpeg) and numpy. Decodes every source
(including the audio track of the .mp4) to mono 22050 Hz, picks the best window,
trims leading silence (-40 dBFS), cuts to the target length, fades in 8 ms / out
per table, peak-normalizes (-2 dBFS; channel cues -5 dBFS, 3 dB softer) and writes
16-bit PCM WAVs. Prints an audit table. Re-run whenever a source changes.
"""
import argparse
import os
import shutil
import subprocess
import sys
import wave

import numpy as np

SR = 22050
HOP = int(SR * 0.01)  # 10 ms analysis hop

# key: (source, duration s, fade-out ms, mode)
#   mode "punch": window with the sharpest onset (casts / hits)
#   mode "body":  loudest sustained window (channels / gathers)
#   mode "rise":  window whose level grows the most (water gather)
#   mode "at:<s>": fixed start in seconds (hand-picked cue, e.g. the thunder clap)
#   mode "on" / "off": first / second cue of a two-cue clip, split at the silence gap
JOBS = {
    "fire_channel": ("FIRE SPELL PT1.mp3", 0.55, 60, "body"),
    "fire_cast": ("FIRE SPELL PT2.mp3", 0.45, 60, "punch"),
    "fire_hit": ("FIRE SPELL PT3.mp3", 0.60, 80, "punch"),
    "earth_channel": ("ROCK SPELL PT1.mp4", 0.75, 60, "body"),
    "earth_cast": ("ROCK SPELL PT2.mp3", 0.50, 60, "punch"),
    "earth_hit": ("ROCK SPELL PT3.mp3", 0.65, 80, "punch"),
    "lightning_channel": ("ELECTRIC SPELL PT3.mp3", 1.25, 120, "at:217.15"),  # thunder clap + rolling storm rumble
    "lightning_cast": ("ELECTRIC SPELL PT2.mp3", 0.45, 60, "punch"),
    "lightning_hit": ("ELECTRIC SPELL PT3.mp3", 0.70, 100, "punch"),
    "water_channel": ("WATER SPELL PT1.mp3", 0.60, 60, "rise"),
    "water_cast": ("WATER SPELL PT2.mp3", 0.50, 60, "punch"),
    "water_hit": ("WATER SPELL PT3.mp3", 0.60, 80, "punch"),
    "shield_on": ("Forcefield SFX ON-OFF.mp3", 0.35, 40, "on"),
    "shield_off": ("Forcefield SFX ON-OFF.mp3", 0.35, 50, "off"),
    "shield_hit": ("Forcefield Impact Sound Effect.mp3", 0.45, 60, "punch"),
    "shield_break": ("FORCE FIELD BREAK.mp3", 0.65, 80, "punch"),
}
CHANNEL_PEAK_DB = -5.0
PEAK_DB = -2.0
SILENCE_DB = -40.0


def ffmpeg_exe() -> str:
    exe = os.environ.get("FFMPEG") or shutil.which("ffmpeg")
    if not exe:
        sys.exit("ffmpeg not found: install it or set FFMPEG=/path/to/ffmpeg")
    return exe


def decode(path: str) -> np.ndarray:
    out = subprocess.run([ffmpeg_exe(), "-v", "error", "-i", path, "-vn", "-ac", "1", "-ar", str(SR),
                          "-f", "s16le", "-"], check=True, capture_output=True).stdout
    return np.frombuffer(out, dtype=np.int16).astype(np.float32) / 32768.0


def frame_db(x: np.ndarray) -> np.ndarray:
    n = len(x) // HOP
    rms = np.sqrt(np.mean(x[: n * HOP].reshape(n, HOP) ** 2, axis=1) + 1e-12)
    return 20.0 * np.log10(rms)


def pick(x: np.ndarray, dur: float, mode: str, avoid: tuple = None) -> int:
    """Start sample of the chosen window."""
    db = frame_db(x)
    w = max(1, int(dur * SR / HOP))
    if len(db) <= w:
        return 0
    lin = 10.0 ** (db / 20.0)
    csum = np.concatenate([[0.0], np.cumsum(lin)])
    mean = (csum[w:] - csum[:-w]) / w           # mean level of each window start
    if mode == "body":
        score = mean
    elif mode == "rise":
        half = w // 2
        first = (csum[half:len(csum) - w + half] - csum[:len(csum) - w]) / half
        score = mean - first                     # second half louder than the first
    else:                                        # punch: big jump into a loud window
        prev = np.concatenate([np.full(5, lin[0]), lin])[: len(lin)]
        jump = np.maximum(lin - prev, 0.0)
        score = jump[: len(mean)] * 3.0 + mean
    if avoid:
        a0, a1 = avoid
        for i in range(len(score)):
            s, e = i * HOP, (i + w) * HOP
            if s < a1 and e > a0:
                score[i] = -1.0
    best = int(np.argmax(score))
    return max(0, best * HOP - int(0.02 * SR))   # 20 ms of pre-roll before the onset


def split_cues(x: np.ndarray):
    """(start, end) samples of the first and second cue, split at the longest quiet gap."""
    db = frame_db(x)
    loud = db > -35.0
    idx = np.where(loud)[0]
    best_gap, cut = 0, len(db) // 2
    run_start = None
    for i in range(idx[0], idx[-1] + 1):
        if not loud[i]:
            run_start = i if run_start is None else run_start
        elif run_start is not None:
            if i - run_start > best_gap:
                best_gap, cut = i - run_start, (run_start + i) // 2
            run_start = None
    return (0, cut * HOP), (cut * HOP, len(x))


def trim_lead(x: np.ndarray) -> np.ndarray:
    thr = 10.0 ** (SILENCE_DB / 20.0)
    nz = np.where(np.abs(x) > thr)[0]
    return x[nz[0]:] if len(nz) else x


def finish(x: np.ndarray, dur: float, fade_ms: int, peak_db: float) -> np.ndarray:
    x = trim_lead(x)[: int(dur * SR)].copy()
    fi = min(len(x), int(0.008 * SR))
    x[:fi] *= np.linspace(0.0, 1.0, fi)
    fo = min(len(x), int(fade_ms / 1000.0 * SR))
    x[len(x) - fo:] *= np.linspace(1.0, 0.0, fo) ** 2
    peak = np.max(np.abs(x)) or 1.0
    return x * (10.0 ** (peak_db / 20.0) / peak)


def write_wav(path: str, x: np.ndarray) -> None:
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes((np.clip(x, -1.0, 1.0) * 32767.0).astype("<i2").tobytes())


def main() -> None:
    ap = argparse.ArgumentParser()
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    ap.add_argument("--src", default=os.path.join(root, "raw_audio", "SFX"))
    ap.add_argument("--out", default=os.path.join(root, "assets", "audio"))
    a = ap.parse_args()
    cache = {}
    picked = {}
    rows = []
    for key, (src, dur, fade, mode) in JOBS.items():
        if src not in cache:
            cache[src] = decode(os.path.join(a.src, src))
        x = cache[src]
        if mode in ("on", "off"):
            s, e = split_cues(x)[0 if mode == "on" else 1]
            seg = x[s:e]
        elif mode.startswith("at:"):
            s = int(float(mode[3:]) * SR)
            e = min(len(x), s + int(dur * SR))
            seg = x[s:e]
        else:
            avoid = picked.get(src) if key == "water_cast" else None
            s = pick(x, dur, mode, avoid)
            e = min(len(x), s + int(dur * SR) + int(0.3 * SR))  # room for the lead trim
            seg = x[s:e]
            picked[src] = (s, s + int(dur * SR))
        peak = CHANNEL_PEAK_DB if key.endswith("_channel") else PEAK_DB
        y = finish(seg, dur, fade, peak)
        out = os.path.join(a.out, key + ".wav")
        write_wav(out, y)
        rms = 20.0 * np.log10(np.sqrt(np.mean(y ** 2)) + 1e-12)
        pk = 20.0 * np.log10(np.max(np.abs(y)) + 1e-12)
        rows.append((key, src, s / SR, e / SR, len(y) / SR, pk, rms, os.path.getsize(out) / 1024.0))
    print(f"{'key':18} {'source':36} {'from':>8} {'to':>8} {'dur':>5} {'peak':>6} {'rms':>6} {'KB':>6}")
    total = 0.0
    for r in rows:
        total += r[7]
        print(f"{r[0]:18} {r[1]:36} {r[2]:8.2f} {r[3]:8.2f} {r[4]:5.2f} {r[5]:6.1f} {r[6]:6.1f} {r[7]:6.1f}")
    print(f"total {total:.1f} KB in {len(rows)} files")


if __name__ == "__main__":
    main()
