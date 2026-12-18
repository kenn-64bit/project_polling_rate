# Rune CNN training

This folder trains the small 1D CNN that recognizes runes in the game. It holds the Python pipeline, the recording guide, and the steps
for getting the model into the game.

Godot ignores this folder (`.gdignore`). The venv (`.venv/`), the recorded data
(`data/`) and the training runs (`runs/`) are local only.

## Setup (once)

```bash
cd ml_training
python3 -m venv .venv
.venv/bin/pip install -r requirements.txt   # PyTorch CPU + numpy
```

## 1. Record samples on the phone

Install a **debug** build on the phone; only debug builds can record.

1. Open the **Grimoire**.
2. Turn on **Record samples**, in the practice card above the pad.
3. **Tap a spell card** to pin it as the label. Every glyph you then draw on the
   practice pad is saved with that label. The card shows how many samples are
   saved.
4. Drew a bad one? Tap **Discard last**.
5. Pin the **Noise** card, the last one in the list, to record things that must
   never cast.

Every rune is **one stroke**. How much to record (more is better):

| Label | At least | Cover these variants |
|---|---|---|
| Fire `^` | 40 | wide, tall, slanted |
| Water `@` | 40 | spirals of 1.5–2.5 turns, both ways round, drawn inside-out and outside-in, loose and tight |
| Lightning `Z` | 40 | sharp and rounded corners; fast |
| Earth `∞` | 40 | wide and narrow, uneven loops, both directions |
| Aegis `O` | 40 | circles and ovals (wide, tall, tilted); slightly open or overlapping |
| Noise | 80 | scribbles, straight lines, taps, ticks, **partial runes**: one bar of a Z, one line of an X, half an O, a single arc |

Tips:
- Draw the way you would in a fight: fast ones, sloppy ones, small and big
  ones, and with both thumbs.
- The test split is held out per sample, so more variety gives an honest score.

## 2. Pull them to this computer

```bash
./pull_samples.sh        # phone on USB, debug build installed
```

The samples land in `data/<label>/*.json`. Running it again adds only new
samples.

## 3. Train

```bash
.venv/bin/python train.py            # --epochs 80 --copies 6 --seed 7
```

What it does:
- splits the samples by file: 70% train, 15% validation, 15% test;
- augments only the training samples (rotation, stretch, shear, jitter, faster
  strokes, rounded corners, stroke order and direction, partial strokes as
  noise);
- calibrates a softmax temperature on validation;
- picks the confidence gate for at most 1% wrong casts;
- prints the test results: overall, clean vs fast, and a confusion matrix.

Targets on the test split:
- at least 98% clean and at least 92% fast;
- at most 1% wrong casts;
- noise rejected at least 95%.

## 4. Export to the game

```bash
.venv/bin/python export_weights.py   # latest run
```

It writes three things:
- `assets/models/rune_cnn.json`: the weights, classes, temperature and gates;
- `tests/fixtures/cnn_parity.json`: so `tests/test_cnn_parity.gd` can check
  that the GDScript engine matches PyTorch;
- `tests/fixtures/gesture_samples/`: the held-out test split, which
  `tests/test_recorded_strokes.gd` uses.

`--random-init` exports an untrained model to `tests/fixtures/` only. It is
used to test the engine before there is data.

## Files

| File | What it is |
|---|---|
| `common.py` | Classes, sample loading and **the** preprocessing, mirrored by `scripts/recognizer/cnn_recognizer.gd` |
| `augment.py` | Training-time augmentation |
| `model.py` | The CNN (about 4.2k params) and a numpy reference forward pass |
| `train.py` | Training, calibration, gates, test report |
| `export_weights.py` | JSON export, parity fixture, test-split copy |
| `pull_samples.sh` | Copies recordings from the phone over adb |
