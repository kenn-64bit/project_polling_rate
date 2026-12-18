"""Shared definitions for the rune CNN: classes, sample loading, and THE input
preprocessing. scripts/recognizer/cnn_recognizer.gd mirrors preprocess()
exactly (tests/test_cnn_parity.gd checks it), so change both together.

Input: a glyph = list of strokes, each a list of (x, y) screen points.
Output: float32 array [CHANNELS, N] = x, y, dx, dy, pen_up, radius per
resampled point. radius = distance from the box centre x RADIUS_SCALE: it lets
the small net tell a hollow O (one radius) from a spiral (points near the middle).
"""
from __future__ import annotations

import json
import math
from pathlib import Path

import numpy as np

# Rune ids (RuneTemplates) + noise (StrokeRecorder.NOISE). Order = model output.
CLASSES = ["fire", "water", "lightning", "earth", "aegis", "noise"]
NOISE = "noise"
N = 32
import os
CHANNELS = int(os.environ.get("RUNE_CHANNELS", "5"))
DELTA_SCALE = 8.0
RADIUS_SCALE = 2.0

DATA_DIR = Path(__file__).parent / "data"


def path_length(stroke) -> float:
    return sum(math.dist(stroke[i - 1], stroke[i]) for i in range(1, len(stroke)))


def resample_with_pen(strokes, n: int = N):
    """n points evenly spaced along all strokes together (the gaps between
    strokes are not part of the path), and a pen-up flag on the point nearest
    each stroke's end. Returns (points [n][2], pen [n]) or None if no length."""
    strokes = [s for s in strokes if len(s) > 0]
    total = sum(path_length(s) for s in strokes)
    if not strokes or total <= 0.0:
        return None
    interval = total / (n - 1)
    # Segments in drawing order with their start arc length.
    segs = []  # (start_len, a, b, seg_len)
    acc = 0.0
    stroke_ends = []
    for s in strokes:
        for i in range(1, len(s)):
            d = math.dist(s[i - 1], s[i])
            if d > 0.0:
                segs.append((acc, s[i - 1], s[i], d))
                acc += d
        stroke_ends.append(acc)
    points = []
    k = 0
    for j in range(n):
        target = min(j * interval, total)
        while k < len(segs) - 1 and segs[k][0] + segs[k][3] < target:
            k += 1
        start, a, b, d = segs[k]
        t = min(max((target - start) / d, 0.0), 1.0)
        points.append((a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t))
    pen = [0.0] * n
    for end in stroke_ends:
        pen[min(n - 1, int(math.floor(end / interval + 0.5)))] = 1.0
    return points, pen


def preprocess(strokes) -> np.ndarray | None:
    r = resample_with_pen(strokes, N)
    if r is None:
        return None
    points, pen = r
    xs = [p[0] for p in points]
    ys = [p[1] for p in points]
    cx = (min(xs) + max(xs)) * 0.5
    cy = (min(ys) + max(ys)) * 0.5
    scale = max(max(xs) - min(xs), max(ys) - min(ys))
    if scale <= 0.0:
        scale = 1.0
    out = np.zeros((CHANNELS, N), dtype=np.float32)
    for i in range(N):
        x = (xs[i] - cx) / scale
        y = (ys[i] - cy) / scale
        out[0, i] = x
        out[1, i] = y
        if i > 0:
            out[2, i] = (x - out[0, i - 1]) * DELTA_SCALE
            out[3, i] = (y - out[1, i - 1]) * DELTA_SCALE
        out[4, i] = pen[i]
        if CHANNELS > 5:
            out[5, i] = math.hypot(x, y) * RADIUS_SCALE
    return out


def load_samples(root: Path = DATA_DIR):
    """Every StrokeRecorder JSON under root/<label>/*.json:
    [{label, strokes, draw_ms, path}], labels outside CLASSES skipped."""
    samples = []
    for f in sorted(root.glob("*/*.json")):
        try:
            d = json.loads(f.read_text())
        except (OSError, json.JSONDecodeError):
            print(f"skip unreadable {f}")
            continue
        label = str(d.get("rune", f.parent.name))
        if label not in CLASSES:
            continue
        flat = d.get("strokes") or ([d["points"]] if "points" in d else [])
        strokes = [[(s[i], s[i + 1]) for i in range(0, len(s) - 1, 2)] for s in flat if isinstance(s, list)]
        strokes = [s for s in strokes if s]
        if not strokes:
            continue
        samples.append({"label": label, "strokes": strokes, "draw_ms": float(d.get("draw_ms", 0.0)), "path": str(f)})
    return samples
