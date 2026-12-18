"""The rune CNN: tiny on purpose, so its forward pass stays inside ~2 ms in
GDScript (about 4.2k parameters, about 25k multiply-adds per glyph).

  Conv1d(5->16, k3, p1) ReLU      32 steps
  Conv1d(16->24, k3, s2, p1) ReLU 16 steps
  Conv1d(24->32, k3, s2, p1) ReLU  8 steps
  concat(global avg, global max)  64
  Linear(64 -> classes)

numpy_forward() is the reference the exported JSON is checked against; the
GDScript forward pass (cnn_recognizer.gd) does exactly the same maths.
"""
from __future__ import annotations

import numpy as np
import torch
from torch import nn

from common import CHANNELS, CLASSES

CONVS = [  # (in, out, kernel, stride, pad)
    (CHANNELS, 16, 3, 1, 1),
    (16, 24, 3, 2, 1),
    (24, 32, 3, 2, 1),
]


class RuneCNN(nn.Module):
    def __init__(self, n_classes: int = len(CLASSES)):
        super().__init__()
        self.convs = nn.ModuleList(nn.Conv1d(i, o, k, stride=s, padding=p) for i, o, k, s, p in CONVS)
        self.head = nn.Linear(CONVS[-1][1] * 2, n_classes)

    def forward(self, x: torch.Tensor) -> torch.Tensor:  # x: [B, C, N] -> logits [B, classes]
        for conv in self.convs:
            x = torch.relu(conv(x))
        pooled = torch.cat([x.mean(dim=2), x.amax(dim=2)], dim=1)
        return self.head(pooled)

    def param_count(self) -> int:
        return sum(p.numel() for p in self.parameters())


def numpy_forward(layers: list[dict], x: np.ndarray, temperature: float) -> np.ndarray:
    """Probabilities for one input [C, N] from exported layer dicts (float64)."""
    h = x.astype(np.float64)
    for layer in layers:
        if layer["type"] == "conv":
            cin, cout, k, s, p = layer["in"], layer["out"], layer["k"], layer["stride"], layer["pad"]
            w = np.array(layer["w"], dtype=np.float64).reshape(cout, cin, k)
            b = np.array(layer["b"], dtype=np.float64)
            length = h.shape[1]
            out_len = (length + 2 * p - k) // s + 1
            padded = np.zeros((cin, length + 2 * p))
            padded[:, p:p + length] = h
            out = np.empty((cout, out_len))
            for t in range(out_len):
                window = padded[:, t * s:t * s + k]  # [cin, k]
                out[:, t] = np.tensordot(w, window, axes=([1, 2], [0, 1])) + b
            h = np.maximum(out, 0.0)
        elif layer["type"] == "pool_avg_max":
            h = np.concatenate([h.mean(axis=1), h.max(axis=1)])
        elif layer["type"] == "dense":
            w = np.array(layer["w"], dtype=np.float64).reshape(layer["out"], layer["in"])
            h = w @ h + np.array(layer["b"], dtype=np.float64)
    z = h / temperature
    z = np.exp(z - z.max())
    return z / z.sum()
