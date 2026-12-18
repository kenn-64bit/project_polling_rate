"""Training-time augmentation on raw strokes (before preprocess).

A sequence model sees stroke order and direction (the old point-cloud
recognizer did not), so every sample is also shown with its strokes reversed
and reordered. Partial strokes of real runes become extra NOISE samples, so a
single bar of a Z or half an O is not cast on finger-up.
"""
from __future__ import annotations

import math
import random

from common import NOISE

# Runes whose single-stroke fragments are safe noise. Not water/aegis: a piece
# of a spiral is a loop, a piece of an O is an arc that may still be "an O".
FRAGMENT_RUNES = {"fire", "lightning", "earth"}


def _bbox(strokes):
    xs = [p[0] for s in strokes for p in s]
    ys = [p[1] for s in strokes for p in s]
    return min(xs), min(ys), max(xs), max(ys)


def affine(strokes, rng: random.Random, max_rot_deg: float = 15.0):
    x0, y0, x1, y1 = _bbox(strokes)
    cx, cy = (x0 + x1) * 0.5, (y0 + y1) * 0.5
    a = math.radians(rng.uniform(-max_rot_deg, max_rot_deg))
    sx, sy = rng.uniform(0.7, 1.3), rng.uniform(0.7, 1.3)
    sh = rng.uniform(-0.2, 0.2)
    ca, sa = math.cos(a), math.sin(a)
    out = []
    for s in strokes:
        pts = []
        for x, y in s:
            x, y = (x - cx) * sx, (y - cy) * sy
            x = x + sh * y
            pts.append((x * ca - y * sa, x * sa + y * ca))
        out.append(pts)
    return out


def jitter(strokes, rng: random.Random, share: float = 0.012):
    x0, y0, x1, y1 = _bbox(strokes)
    sigma = max(x1 - x0, y1 - y0, 1e-6) * share
    return [[(x + rng.gauss(0, sigma), y + rng.gauss(0, sigma)) for x, y in s] for s in strokes]


def drop_points(strokes, rng: random.Random):
    """A faster stroke: fewer raw samples (endpoints kept)."""
    keep = rng.uniform(0.3, 1.0)
    out = []
    for s in strokes:
        if len(s) <= 3:
            out.append(s)
            continue
        mid = [p for p in s[1:-1] if rng.random() < keep]
        out.append([s[0]] + mid + [s[-1]])
    return out


def chaikin(strokes):
    """One round of corner cutting (rounded, hasty corners)."""
    out = []
    for s in strokes:
        if len(s) < 3:
            out.append(s)
            continue
        pts = [s[0]]
        for i in range(len(s) - 1):
            (ax, ay), (bx, by) = s[i], s[i + 1]
            pts.append((0.75 * ax + 0.25 * bx, 0.75 * ay + 0.25 * by))
            pts.append((0.25 * ax + 0.75 * bx, 0.25 * ay + 0.75 * by))
        pts.append(s[-1])
        out.append(pts)
    return out


def order_and_direction(strokes, rng: random.Random):
    out = [list(reversed(s)) if rng.random() < 0.5 else list(s) for s in strokes]
    if len(out) > 1 and rng.random() < 0.5:
        rng.shuffle(out)
    return out


def augment(strokes, rng: random.Random):
    s = order_and_direction(strokes, rng)
    if rng.random() < 0.3:
        s = chaikin(s)
    if rng.random() < 0.5:
        s = drop_points(s, rng)
    s = affine(s, rng)
    if rng.random() < 0.7:
        s = jitter(s, rng)
    return s


def fragment(sample: dict, rng: random.Random):
    """A NOISE glyph from part of a real rune, or None."""
    strokes = sample["strokes"]
    if sample["label"] == "water":
        return None  # half a spiral is a full loop: it may really be an O
    if len(strokes) > 1:
        # Only a clearly partial stroke: a circle traced in 3 strokes has whole
        # circles as strokes, which must not become noise.
        lengths = [_length(s) for s in strokes]
        total = sum(lengths)
        parts = [s for s, n in zip(strokes, lengths) if total > 0 and n <= 0.6 * total]
        return [list(rng.choice(parts))] if parts else None
    if sample["label"] not in FRAGMENT_RUNES:
        return None
    s = strokes[0]
    if len(s) < 6:
        return None
    n = len(s)
    length = max(3, int(n * rng.uniform(0.2, 0.35)))
    start = rng.randrange(0, n - length)
    return [s[start:start + length]]


def noise_label() -> str:
    return NOISE


def synthetic_noise(samples: list[dict], rng: random.Random, count: int) -> list[dict]:
    """NOISE samples when few were recorded: straight and curved lines, ticks,
    random scribbles, and fragments of the recorded runes (partial strokes that
    must not cast). Sizes follow the recorded glyphs."""
    sizes = []
    for s in samples:
        x0, y0, x1, y1 = _bbox(s["strokes"])
        sizes.append(max(x1 - x0, y1 - y0, 40.0))
    out = []
    while len(out) < count:
        size = rng.choice(sizes) if sizes else 250.0
        kind = rng.random()
        if kind < 0.2:  # straight line, any angle
            a = rng.uniform(0, math.tau)
            length = size * rng.uniform(0.4, 1.0)
            n = rng.randint(8, 30)
            strokes = [[(200 + math.cos(a) * length * t / n, 200 + math.sin(a) * length * t / n) for t in range(n + 1)]]
        elif kind < 0.35:  # gentle arc (well under a loop)
            a0 = rng.uniform(0, math.tau)
            sweep = rng.uniform(0.4, 2.2) * (1 if rng.random() < 0.5 else -1)
            r = size * rng.uniform(0.3, 0.6)
            strokes = [[(200 + r * math.cos(a0 + sweep * t / 24), 200 + r * math.sin(a0 + sweep * t / 24)) for t in range(25)]]
        elif kind < 0.45:  # tick / check mark
            p = (200.0, 200.0)
            q = (p[0] + size * rng.uniform(0.1, 0.3), p[1] + size * rng.uniform(0.1, 0.3))
            r_ = (q[0] + size * rng.uniform(0.3, 0.7), q[1] - size * rng.uniform(0.4, 0.8))
            strokes = [[p, q, r_]]
        elif kind < 0.7:  # random scribble (random walk with sharp turns)
            pts = [(200.0, 200.0)]
            heading = rng.uniform(0, math.tau)
            for _ in range(rng.randint(15, 45)):
                heading += rng.uniform(-2.2, 2.2)
                step = size * rng.uniform(0.04, 0.12)
                pts.append((pts[-1][0] + math.cos(heading) * step, pts[-1][1] + math.sin(heading) * step))
            strokes = [pts]
        else:  # fragment of a recorded rune
            src = rng.choice(samples) if samples else None
            frag = fragment(src, rng) if src else None
            if not frag:
                continue
            strokes = frag
        if sum(len(s) for s in strokes) < 2:
            continue
        out.append({"label": NOISE, "strokes": strokes, "draw_ms": rng.uniform(150, 600), "path": f"synthetic-noise-{len(out)}"})
    return out


def _length(stroke) -> float:
    return sum(math.dist(stroke[i - 1], stroke[i]) for i in range(1, len(stroke)))


def synthetic_runes(rng: random.Random, per_class: int) -> list[dict]:
    """Clean-to-moderate one-stroke runes for TRAINING ONLY, covering shapes the
    recordings lack: flat / tall / tilted ovals, tidy circles, spirals of
    1.5-2.6 turns (tight and loose, either way, drawn in or out), plus plain
    ^, Z and infinity. Real samples remain the validation and test data."""
    def place(points, size):
        return [(300 + x * size, 300 + y * size) for x, y in points]

    def dense(points, step=6.0):
        out = [points[0]]
        for a, b in zip(points, points[1:]):
            n = max(1, int(math.dist(a, b) / step))
            out += [(a[0] + (b[0] - a[0]) * k / n, a[1] + (b[1] - a[1]) * k / n) for k in range(1, n + 1)]
        return out

    out = []
    for _ in range(per_class):
        size = rng.uniform(120, 260)
        # Aegis: ellipse, aspect 0.4-2.5, tilt +-30 deg, slightly open or overlapping.
        aspect = math.exp(rng.uniform(math.log(0.4), math.log(2.5)))
        tilt = math.radians(rng.uniform(-30, 30))
        start = rng.uniform(0, math.tau)
        sweep = math.tau * rng.uniform(0.92, 1.12) * (1 if rng.random() < 0.5 else -1)
        pts = []
        for i in range(61):
            a = start + sweep * i / 60
            x, y = math.cos(a) * aspect, math.sin(a)
            pts.append((x * math.cos(tilt) - y * math.sin(tilt), x * math.sin(tilt) + y * math.cos(tilt)))
        out.append({"label": "aegis", "strokes": [place(pts, size * 0.5)]})
        # Water: spiral, 1.5-2.6 turns, inner radius 0.05-0.3, aspect 0.7-1.4.
        turns = rng.uniform(1.5, 2.6)
        inner = rng.uniform(0.05, 0.3)
        sp_aspect = rng.uniform(0.7, 1.4)
        direction = 1 if rng.random() < 0.5 else -1
        phase = rng.uniform(0, math.tau)
        pts = []
        for i in range(97):
            t = i / 96
            a = phase + direction * t * turns * math.tau
            r = inner + (1 - inner) * t
            pts.append((math.cos(a) * r * sp_aspect, math.sin(a) * r))
        if rng.random() < 0.5:
            pts.reverse()
        out.append({"label": "water", "strokes": [place(pts, size * 0.5)]})
        # Fire: caret.
        peak = rng.uniform(0.35, 0.65)
        out.append({"label": "fire", "strokes": [dense(place([(0, 1), (peak, rng.uniform(-0.05, 0.1)), (1, rng.uniform(0.8, 1.0))], size))]})
        # Lightning: Z.
        z = [(0, rng.uniform(-0.05, 0.05)), (1, rng.uniform(-0.05, 0.05)), (rng.uniform(-0.05, 0.1), 1), (1, rng.uniform(0.95, 1.05))]
        out.append({"label": "lightning", "strokes": [dense(place(z, size))]})
        # Earth: infinity lying down, uneven lobes, height 0.5-1.4.
        lobe = rng.uniform(0.8, 1.2)
        height = rng.uniform(0.5, 1.4)
        pts = []
        for i in range(81):
            a = math.tau * i / 80
            d = 1 + math.sin(a) ** 2
            x = math.cos(a) / d
            pts.append((x * (lobe if x > 0 else 1), math.sin(a) * math.cos(a) / d * height))
        out.append({"label": "earth", "strokes": [place(pts, size * 0.5)]})
    for s in out:
        s["draw_ms"] = 0.0
        s["path"] = "synthetic-rune"
    return out
