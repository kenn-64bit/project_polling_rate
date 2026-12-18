"""Train the rune CNN on recorded strokes (ml_training/data/<label>/*.json).

  .venv/bin/python train.py [--epochs 80] [--seed 7]

Splits by sample file (stratified): 70% train / 15% validation / 15% test.
Training samples are augmented on the fly (augment.py); validation and test
are never augmented. Fits a softmax temperature on validation, picks the
confidence gate for <= 1% false accepts, prints per-class, fast/clean and
confusion results on the test split, and saves runs/<stamp>/model.pt +
split.json for export_weights.py.
"""
from __future__ import annotations

import argparse
import json
import random
import time
from collections import Counter, defaultdict
from pathlib import Path

import numpy as np
import torch
from torch import nn

from augment import augment, fragment, synthetic_noise, synthetic_runes
from common import CLASSES, NOISE, load_samples, preprocess
from model import RuneCNN

MIN_PER_CLASS = 8
MARGIN = 0.15
TARGET_FALSE_ACCEPT = 0.01
TEMPERATURE_RANGE = (0.5, 5.0)
GATE_RANGE = (0.5, 0.85)


def split(samples, rng: random.Random):
    by_label = defaultdict(list)
    for s in samples:
        by_label[s["label"]].append(s)
    train, val, test = [], [], []
    for label, items in by_label.items():
        rng.shuffle(items)
        n = len(items)
        n_test = max(1, round(n * 0.15))
        n_val = max(1, round(n * 0.15))
        test += items[:n_test]
        val += items[n_test:n_test + n_val]
        train += items[n_test + n_val:]
    return train, val, test


def tensorize(samples):
    xs, ys, keep = [], [], []
    for s in samples:
        x = preprocess(s["strokes"])
        if x is None:
            continue
        xs.append(x)
        ys.append(CLASSES.index(s["label"]))
        keep.append(s)
    return torch.tensor(np.stack(xs)), torch.tensor(ys), keep


def augmented_epoch(train, rng: random.Random, copies: int):
    xs, ys = [], []
    for s in train:
        for _ in range(copies):
            x = preprocess(augment(s["strokes"], rng))
            if x is not None:
                xs.append(x)
                ys.append(CLASSES.index(s["label"]))
        if s["label"] != NOISE and rng.random() < 0.5:
            frag = fragment(s, rng)
            x = preprocess(augment(frag, rng)) if frag else None
            if x is not None:
                xs.append(x)
                ys.append(CLASSES.index(NOISE))
    return torch.tensor(np.stack(xs)), torch.tensor(ys)


def fit_temperature(model, x, y) -> float:
    with torch.no_grad():
        logits = model(x)
    log_t = torch.zeros(1, requires_grad=True)
    opt = torch.optim.LBFGS([log_t], lr=0.1, max_iter=100)
    nll = nn.CrossEntropyLoss()

    def closure():
        opt.zero_grad()
        loss = nll(logits / log_t.exp(), y)
        loss.backward()
        return loss

    opt.step(closure)
    # Clamp: on (nearly) separable validation data the fit runs off towards 0,
    # which would make every softmax output 1.0 and the gates meaningless.
    return float(min(max(log_t.exp().item(), TEMPERATURE_RANGE[0]), TEMPERATURE_RANGE[1]))


def decide(probs: np.ndarray, min_conf: float, margin: float) -> int:
    """Index of the cast rune, or -1 (rejected), with the game's gates."""
    order = np.argsort(-probs)
    top, second = order[0], order[1]
    if CLASSES[top] == NOISE or probs[top] < min_conf or probs[top] - probs[second] < margin:
        return -1
    return int(top)


def evaluate(probs: np.ndarray, y: np.ndarray, min_conf: float, margin: float):
    """Correct = the right rune cast, or a noise sample rejected."""
    correct = false_accept = 0
    for p, label in zip(probs, y):
        d = decide(p, min_conf, margin)
        if CLASSES[label] == NOISE:
            correct += d == -1
            false_accept += d != -1
        else:
            correct += d == label
            false_accept += d not in (-1, label)
    n = max(len(y), 1)
    return correct / n, false_accept / n


def pick_gate(probs, y) -> float:
    """Most accurate confidence gate with <= TARGET_FALSE_ACCEPT false accepts;
    on a tie the highest one (safer), never above GATE_RANGE[1]."""
    best = 0.75
    best_acc = -1.0
    for c in np.arange(GATE_RANGE[0], GATE_RANGE[1] + 1e-9, 0.01):
        acc, fa = evaluate(probs, y, float(c), MARGIN)
        if fa <= TARGET_FALSE_ACCEPT and acc >= best_acc:
            best, best_acc = float(c), acc
    return round(best, 2)


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--epochs", type=int, default=80)
    ap.add_argument("--copies", type=int, default=6, help="augmented copies per sample per epoch")
    ap.add_argument("--seed", type=int, default=7)
    ap.add_argument("--synthetic-runes", type=int, default=60, help="synthetic one-stroke shapes per rune added to TRAINING")
    ap.add_argument("--min-noise", type=int, default=150, help="top up the noise class with synthetic noise to this many")
    ap.add_argument("--data", type=Path, default=None, help="samples root (default: ml_training/data)")
    ap.add_argument("--runs", type=Path, default=Path(__file__).parent / "runs", help="where to save the run")
    args = ap.parse_args()
    rng = random.Random(args.seed)
    torch.manual_seed(args.seed)

    samples = load_samples(args.data) if args.data else load_samples()
    n_noise = sum(1 for s in samples if s["label"] == NOISE)
    if n_noise < args.min_noise:
        extra = synthetic_noise([s for s in samples if s["label"] != NOISE], rng, args.min_noise - n_noise)
        print(f"recorded noise: {n_noise}; adding {len(extra)} synthetic noise samples")
        samples += extra
    counts = Counter(s["label"] for s in samples)
    print("samples:", dict(counts))
    missing = [c for c in CLASSES if counts.get(c, 0) < MIN_PER_CLASS]
    if missing:
        raise SystemExit(f"Need at least {MIN_PER_CLASS} samples for: {missing}. Record more (see README.md).")
    train, val, test = split(samples, rng)
    if args.synthetic_runes > 0:
        # Training only: validation and test stay real strokes.
        train += synthetic_runes(random.Random(args.seed + 1000), args.synthetic_runes)
        print(f"added {args.synthetic_runes} synthetic one-stroke shapes per rune to training")
    x_val, y_val, _ = tensorize(val)
    x_test, y_test, test_kept = tensorize(test)
    print(f"split: train {len(train)}  val {len(val)}  test {len(test)}")

    model = RuneCNN()
    print("params:", model.param_count())
    opt = torch.optim.AdamW(model.parameters(), lr=3e-3, weight_decay=1e-3)
    sched = torch.optim.lr_scheduler.CosineAnnealingLR(opt, args.epochs)
    loss_fn = nn.CrossEntropyLoss(label_smoothing=0.05)
    for epoch in range(args.epochs):
        x, y = augmented_epoch(train, rng, args.copies)
        # Balance classes: weight each sample by 1 / its class frequency.
        freq = torch.bincount(y, minlength=len(CLASSES)).float().clamp(min=1)
        weights = (1.0 / freq)[y]
        idx = torch.multinomial(weights, len(y), replacement=True)
        model.train()
        for b in range(0, len(idx), 64):
            batch = idx[b:b + 64]
            opt.zero_grad()
            loss = loss_fn(model(x[batch]), y[batch])
            loss.backward()
            opt.step()
        sched.step()
        if epoch % 10 == 9 or epoch == args.epochs - 1:
            model.eval()
            with torch.no_grad():
                acc = (model(x_val).argmax(1) == y_val).float().mean().item()
            print(f"epoch {epoch + 1:3d}  loss {loss.item():.3f}  val argmax acc {acc:.3f}")

    model.eval()
    temperature = fit_temperature(model, x_val, y_val)
    with torch.no_grad():
        p_val = torch.softmax(model(x_val) / temperature, 1).numpy()
        p_test = torch.softmax(model(x_test) / temperature, 1).numpy()
    gate = pick_gate(p_val, y_val.numpy())
    print(f"temperature {temperature:.3f}  min_confidence {gate}  margin {MARGIN}")

    acc, fa = evaluate(p_test, y_test.numpy(), gate, MARGIN)
    print(f"TEST: correct {acc:.3f}  false accepts {fa:.3f}  (n={len(y_test)})")
    wa = sum(1 for p, l in zip(p_test, y_test.numpy()) if CLASSES[l] in ("water", "aegis") and decide(p, gate, MARGIN) not in (-1, l))
    print(f"  water<->aegis confusions: {wa}")
    # Clean vs fast (draw time under the per-class median).
    medians = {c: np.median([s["draw_ms"] for s in test_kept if s["label"] == c] or [0]) for c in CLASSES}
    for name, pick in [("clean", lambda s: s["draw_ms"] >= medians[s["label"]]), ("fast", lambda s: s["draw_ms"] < medians[s["label"]])]:
        sel = [i for i, s in enumerate(test_kept) if pick(s)]
        if sel:
            a, f = evaluate(p_test[sel], y_test.numpy()[sel], gate, MARGIN)
            print(f"  {name:5s}: correct {a:.3f}  false accepts {f:.3f}  (n={len(sel)})")
    confusion = np.zeros((len(CLASSES), len(CLASSES) + 1), dtype=int)  # last column = rejected
    for p, label in zip(p_test, y_test.numpy()):
        d = decide(p, gate, MARGIN)
        confusion[label, d if d >= 0 else len(CLASSES)] += 1
    print("confusion (rows = truth, last column = rejected):")
    print("            " + " ".join(f"{c[:6]:>6s}" for c in CLASSES) + "  reject")
    for i, c in enumerate(CLASSES):
        print(f"  {c:9s} " + " ".join(f"{v:6d}" for v in confusion[i]))

    out = args.runs / time.strftime("%Y%m%d-%H%M%S")
    out.mkdir(parents=True, exist_ok=True)
    torch.save(model.state_dict(), out / "model.pt")
    (out / "split.json").write_text(json.dumps({
        "temperature": temperature, "min_confidence": gate, "margin": MARGIN,
        "test": [s["path"] for s in test], "val": [s["path"] for s in val],
        "test_correct": acc, "test_false_accept": fa,
    }, indent=1))
    print("saved", out)


if __name__ == "__main__":
    main()
