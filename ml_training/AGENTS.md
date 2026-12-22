# ml_training/: rune CNN (Python / PyTorch)

Pipeline: record strokes in the game -> `pull_samples.sh` -> `train.py` -> `export_weights.py` writes `assets/models/rune_cnn.json` and the held-out
test split used by `tests/test_recorded_strokes.gd`. See `README.md` and `DATASET_GUIDE.md`. Needs its own venv (`requirements.txt`, torch);
the verification harness only lints this folder (ruff), it does not train.
- Never change the input encoding (32 points, box-centred, channels x y dx dy pen-up) without re-exporting the model AND updating
  `scripts/recognizer/cnn_recognizer.gd` and `tests/test_cnn_parity.gd`.
- Synthetic shapes are train-only; the test split must stay real finger strokes.
