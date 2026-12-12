#!/usr/bin/env python3
"""Merge Smithsonian + GBIF pilot manifests with media-URL dedupe."""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

from fossilai.dataset.manifest import dedupe_by_media_url, read_manifest_csv, write_manifest_csv


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--inputs",
        nargs="+",
        type=Path,
        default=[
            ROOT / "data" / "manifests" / "smithsonian_pilot.csv",
            ROOT / "data" / "manifests" / "gbif_pilot.csv",
        ],
    )
    parser.add_argument(
        "--out",
        type=Path,
        default=ROOT / "data" / "manifests" / "raw_unified.csv",
    )
    args = parser.parse_args()

    rows: list[dict] = []
    for path in args.inputs:
        if not path.exists():
            print(f"skip missing: {path}")
            continue
        frame = read_manifest_csv(path)
        rows.extend(frame.to_dict(orient="records"))

    before = len(rows)
    rows = dedupe_by_media_url(rows)
    write_manifest_csv(rows, args.out)
    print(f"Merged {before} → {len(rows)} after media URL dedupe")
    print(f"Wrote {args.out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
