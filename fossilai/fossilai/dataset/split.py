"""Specimen-level train/val/test splits (no image leakage across specimens)."""

from __future__ import annotations

import pandas as pd


def assign_specimen_splits(
    frame: pd.DataFrame,
    *,
    train: float = 0.70,
    val: float = 0.15,
    test: float = 0.15,
    seed: int = 42,
) -> pd.DataFrame:
    if abs(train + val + test - 1.0) > 1e-6:
        raise ValueError("train + val + test must sum to 1")
    out = frame.copy()
    specimens = sorted(out["specimen_id"].astype(str).unique())
    rng_order = pd.Series(specimens).sample(frac=1.0, random_state=seed).tolist()
    n = len(rng_order)
    n_train = int(n * train)
    n_val = int(n * val)
    split_map: dict[str, str] = {}
    for i, specimen_id in enumerate(rng_order):
        if i < n_train:
            split_map[specimen_id] = "train"
        elif i < n_train + n_val:
            split_map[specimen_id] = "val"
        else:
            split_map[specimen_id] = "test"
    out["split"] = out["specimen_id"].astype(str).map(split_map)
    return out


def assert_no_specimen_leakage(frame: pd.DataFrame) -> None:
    grouped = frame.groupby("specimen_id")["split"].nunique()
    leaks = grouped[grouped > 1]
    if len(leaks):
        raise AssertionError(f"specimen split leakage: {leaks.head().to_dict()}")
