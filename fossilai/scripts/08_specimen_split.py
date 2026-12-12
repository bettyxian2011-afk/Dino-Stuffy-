#!/usr/bin/env python3
"""Assign specimen-level train/val/test splits on a verified manifest."""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

from fossilai.dataset.manifest import read_manifest_csv, write_manifest_csv
from fossilai.dataset.split import assert_no_specimen_leakage, assign_specimen_splits


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--manifest",
        type=Path,
        default=ROOT / "data" / "manifests" / "verified.csv",
    )
    parser.add_argument(
        "--out",
        type=Path,
        default=ROOT / "data" / "splits" / "verified_split.csv",
    )
    parser.add_argument("--train", type=float, default=0.70)
    parser.add_argument("--val", type=float, default=0.15)
    parser.add_argument("--test", type=float, default=0.15)
    parser.add_argument("--seed", type=int, default=42)
    args = parser.parse_args()

    if not args.manifest.exists():
        print(f"Manifest not found: {args.manifest}", file=sys.stderr)
        return 1

    frame = read_manifest_csv(args.manifest)
    if frame.empty:
        print("Manifest is empty — nothing to split.", file=sys.stderr)
        return 1

    split = assign_specimen_splits(
        frame,
        train=args.train,
        val=args.val,
        test=args.test,
        seed=args.seed,
    )
    assert_no_specimen_leakage(split)
    write_manifest_csv(split.to_dict(orient="records"), args.out)
    counts = split["split"].value_counts().to_dict()
    print(f"Wrote {args.out} ({len(split)} rows) splits={counts}", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
