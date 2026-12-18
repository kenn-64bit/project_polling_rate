"""Export a trained rune CNN for Godot, plus the parity fixture.

  .venv/bin/python export_weights.py            # latest runs/<stamp>/
  .venv/bin/python export_weights.py --run runs/20261216-120000
  .venv/bin/python export_weights.py --random-init   # engine test only

Writes:
  assets/models/rune_cnn.json        (trained)  or
  tests/fixtures/cnn_random_model.json (--random-init: never shipped)
  tests/fixtures/cnn_parity.json     strokes -> expected input + probabilities,
                                     for tests/test_cnn_parity.gd
  tests/fixtures/gesture_samples/    the run's held-out test split (trained only)

Weights are written rounded to 7 significant digits; the expected parity
outputs are computed from those rounded weights (numpy, float64), and the
export is checked against PyTorch before writing.
"""
from __future__ import annotations

import argparse
import json
import math
import random
import shutil
from pathlib import Path

import numpy as np
import torch

from common import CHANNELS, CLASSES, DELTA_SCALE, N, preprocess
from model import CONVS, RuneCNN, numpy_forward

ROOT = Path(__file__).resolve().parent.parent
MODEL_OUT = ROOT / "assets" / "models" / "rune_cnn.json"
RANDOM_OUT = ROOT / "tests" / "fixtures" / "cnn_random_model.json"
PARITY_OUT = ROOT / "tests" / "fixtures" / "cnn_parity.json"
FIXTURE_SAMPLES = ROOT / "tests" / "fixtures" / "gesture_samples"
EARLY_CONFIDENCE = 0.85
EARLY_MARGIN = 0.3


def r7(values) -> list[float]:
    return [float(f"{v:.7g}") for v in np.asarray(values, dtype=np.float64).ravel()]


def layers_of(model: RuneCNN) -> list[dict]:
    layers = []
    for conv, (cin, cout, k, s, p) in zip(model.convs, CONVS):
        layers.append({"type": "conv", "in": cin, "out": cout, "k": k, "stride": s, "pad": p,
                       "w": r7(conv.weight.detach().numpy()), "b": r7(conv.bias.detach().numpy())})
    layers.append({"type": "pool_avg_max"})
    layers.append({"type": "dense", "in": model.head.in_features, "out": model.head.out_features,
                   "w": r7(model.head.weight.detach().numpy()), "b": r7(model.head.bias.detach().numpy())})
    return layers


def synthetic_cases(rng: random.Random) -> list[list[list[tuple[float, float]]]]:
    """Strokes for the parity fixture (any shapes: parity only checks maths)."""
    def circle(cx, cy, r, turns=1.0, n=48):
        return [(cx + r * math.cos(-turns * 2 * math.pi * i / n), cy + r * math.sin(-turns * 2 * math.pi * i / n)) for i in range(n + 1)]
    cases = [
        [circle(200, 200, 90)],
        [[(100, 100), (300, 100), (100, 260), (300, 260)]],
        [[(100, 260), (200, 80), (300, 260)]],
        [[(100, 100), (300, 300)], [(300, 100), (100, 300)]],
        [[(200 + (10 + 80 * i / 80) * math.cos(-i / 80 * 2.2 * 2 * math.pi), 200 + (10 + 80 * i / 80) * math.sin(-i / 80 * 2.2 * 2 * math.pi)) for i in range(81)]],
        [[(100, 100), (300, 100)], [(300, 100), (100, 260)], [(100, 260), (300, 260)]],
        [[(150, 150), (152, 151)]],
        [[(rng.uniform(0, 300), rng.uniform(0, 300)) for _ in range(30)]],
        [circle(200, 200, 90, 0.5), [(110, 200), (200, 290), (290, 200)]],
        [[(50, 50), (350, 60)]],
    ]
    return cases


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--run", type=Path, default=None)
    ap.add_argument("--random-init", action="store_true")
    ap.add_argument("--runs", type=Path, default=Path(__file__).parent / "runs")
    ap.add_argument("--out-dir", type=Path, default=None,
                    help="write everything under this folder instead of the repo (dry run)")
    args = ap.parse_args()
    global MODEL_OUT, RANDOM_OUT, PARITY_OUT, FIXTURE_SAMPLES
    if args.out_dir:
        MODEL_OUT = args.out_dir / "rune_cnn.json"
        RANDOM_OUT = args.out_dir / "cnn_random_model.json"
        PARITY_OUT = args.out_dir / "cnn_parity.json"
        FIXTURE_SAMPLES = args.out_dir / "gesture_samples"
    torch.manual_seed(1234)
    model = RuneCNN()
    meta = {"temperature": 1.0, "min_confidence": 0.75, "margin": 0.15}
    test_paths: list[str] = []
    if not args.random_init:
        run = args.run or max(args.runs.glob("*"), default=None)
        if run is None:
            raise SystemExit("No trained run found: run train.py first (or use --random-init).")
        model.load_state_dict(torch.load(run / "model.pt"))
        meta = json.loads((run / "split.json").read_text())
        test_paths = meta["test"]
        print("exporting", run)
    model.eval()
    layers = layers_of(model)
    temperature = float(meta["temperature"])
    doc = {
        "version": 1, "classes": CLASSES, "n": N, "channels": CHANNELS, "delta_scale": DELTA_SCALE,
        "temperature": round(temperature, 6),
        "gates": {"min_confidence": meta["min_confidence"], "margin": meta["margin"],
                  "early_confidence": EARLY_CONFIDENCE, "early_margin": EARLY_MARGIN},
        "layers": layers,
    }
    out = RANDOM_OUT if args.random_init else MODEL_OUT
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(doc, separators=(",", ":")))
    print(f"wrote {out} ({out.stat().st_size / 1024:.1f} KB), params {model.param_count()}")

    # Parity cases: synthetic shapes + (trained) up to 12 real test samples.
    rng = random.Random(5)
    stroke_sets = synthetic_cases(rng)
    real_tests = [p for p in test_paths if not p.startswith("synthetic-")]
    for p in real_tests[:12]:
        d = json.loads(Path(p).read_text())
        stroke_sets.append([[(s[i], s[i + 1]) for i in range(0, len(s) - 1, 2)] for s in d["strokes"]])
    cases = []
    worst = 0.0
    for strokes in stroke_sets:
        x = preprocess(strokes)
        if x is None:
            continue
        probs = numpy_forward(layers, x, temperature)
        with torch.no_grad():
            ref = torch.softmax(model(torch.tensor(x)[None]) / temperature, 1)[0].numpy()
        worst = max(worst, float(np.abs(probs - ref).max()))
        cases.append({"strokes": [[c for p in s for c in p] for s in strokes],
                      "input": r7(x), "probs": r7(probs)})
    print(f"numpy export vs torch: max prob diff {worst:.2e}")
    if worst > 1e-4:
        raise SystemExit("Export does not match PyTorch")
    model_res = "res://" + str(out.relative_to(ROOT)).replace("\\", "/") if out.is_relative_to(ROOT) else str(out)
    PARITY_OUT.write_text(json.dumps({"model": model_res, "cases": cases}, separators=(",", ":")))
    print(f"wrote {PARITY_OUT} ({len(cases)} cases, model {model_res})")

    if not args.random_init:
        if FIXTURE_SAMPLES.exists():
            shutil.rmtree(FIXTURE_SAMPLES)
        for p in real_tests:
            src = Path(p)
            dst = FIXTURE_SAMPLES / src.parent.name / src.name
            dst.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(src, dst)
        print(f"copied {len(real_tests)} held-out recorded test samples to {FIXTURE_SAMPLES}")


if __name__ == "__main__":
    main()
