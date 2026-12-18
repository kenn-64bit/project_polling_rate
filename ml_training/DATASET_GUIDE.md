# 1D CNN Rune Dataset Collection Guide

Recommended sample counts and speed/neatness breakdown for renewing the `ml_training/data/` dataset for `RuneCNN` (`model.py`, ~4.2k parameters, 32 resampled points).

## Recommended Totals

| Target Level | `fire` `^` | `lightning` `Z` | `earth` `∞` | `water` `@` | `aegis` `O` | `noise` | Total |
|---|---:|---:|---:|---:|---:|---:|---:|
| **Standard** | 100 | 100 | 100 | 100 | 100 | 150 | **650** |
| **Stronger** (extra margin on `water`/`aegis`) | 100 | 100 | 100 | 120 | 120 | 180 | **720** |

With `train.py`'s 70% / 15% / 15% stratified split, 100 samples per rune yields ~70 train, 15 validation, and 15 test samples per class.

> **Why `noise` matters:** `train.py` tops up `noise` to `--min-noise 150` using synthetic strokes when real recordings are missing. Recording at least **150 real `noise` samples** replaces synthetic noise completely, reduces false casts, and helps keep `min_confidence` from hitting its `0.85` cap.

---

## Per-Rune Breakdown (4-Tier Speed & Neatness Ranking)

Split each rune across four tiers, from **Accurate → Less Accurate → Quick Write → Quick Super Write**:

| Tier | Share | Per Rune (100) | For `water` / `aegis` (120) | What to Draw |
|---|---:|---:|---:|---|
| **1. Accurate** (clean / careful) | **20%** | 20 | 24 | Textbook shapes, clear corners/loops, comfortable size. |
| **2. Less Accurate** (casual / sloppy) | **30%** | 30 | 36 | Tilted, wide/tall/squashed, uneven loops, slightly open `O`, small & big, both thumbs. |
| **3. Quick Write** (real duel speed) | **35%** | 35 | 42 | **Most important tier.** Fast match-speed strokes, rounded corners, slight overshoots, both directions. |
| **4. Quick Super Write** (panic speed) | **15%** | 15 | 18 | Very fast, rushed strokes that you *still* expect to cast cleanly. |

### Why This Weighting Works
- **Tier 1 is smaller (20%):** `train.py` already adds 60 synthetic clean runes per class (`--synthetic-runes 60`), and `augment.py` applies rotation (±15°), stretch (0.7–1.3×), shear (±0.2), and jitter.
- **Tier 3 is largest (35%):** `augment.py` only approximates speed via point dropping (`drop_points`) and corner cutting (`chaikin`). Real finger inertia and natural corner rounding must come from real recordings.
- **Cap Tier 4 at ~15%:** Over-representing frantic scribbles blurs class boundaries (e.g., a rushed `@` collapsing into an `O`, or a rushed `^` flattening into an arc) and pushes `pick_gate()` toward the `0.85` confidence cap. Discard any stroke that is *too* mangled, or record it under `noise`.

---

## `noise` Breakdown (150–180 Samples)

| Noise Type | Suggested Count | Examples |
|---|---:|---|
| **Partial / aborted runes** | 60 | One leg of `^`, one or two bars of `Z`, half an `O`, half an `∞` |
| **Failed "super-quick" scribbles** | 50 | Frantic or mangled draws that should *not* cast |
| **Lines, arcs, ticks, taps** | 40 | Accidental swipes, straight lines, checkmarks, short flicks |
| **Non-rune shapes** | 30 | `V`, `U`, `S`, `X`, triangles, squares, random loops |

---

## Recording Checklist

- [ ] **Cover both directions & starting points:**
  - `water` (`@`): inside-out and outside-in, 1.5–2.5 turns, clockwise and counter-clockwise, tight and loose.
  - `aegis` (`O`): clockwise and counter-clockwise, starting from top/bottom/sides, circles and tilted ovals, slightly open or overlapping.
  - `earth` (`∞`): left loop first and right loop first, wide/narrow and uneven lobes.
  - `fire` (`^`): left-to-right and right-to-left, wide/tall/slanted.
  - `lightning` (`Z`): sharp and rounded corners, fast and tilted.
- [ ] **Vary hand & size:** Mix both thumbs, small quick flicks, and full-pad strokes.
- [ ] **Keep classes balanced:** Aim for similar sample counts across all 5 runes so validation and test metrics stay comparable.
- [ ] **Re-train & export after pulling:**
  ```bash
  cd ml_training
  ./pull_samples.sh
  .venv/bin/python train.py
  .venv/bin/python export_weights.py
  ```
