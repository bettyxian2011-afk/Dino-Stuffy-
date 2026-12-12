#!/usr/bin/env python3
"""Export a spreadsheet-friendly review CSV from a raw manifest.

Suggested labels are copied from acquisition metadata; verified columns are blank.
Fill status/group/morphology/verification/completeness, then run 07_apply_verified.py.
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

from fossilai.dataset.manifest import read_manifest_csv
from fossilai.dataset.review import write_review_csv


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--manifest",
        type=Path,
        default=ROOT / "data" / "manifests" / "raw_unified.csv",
    )
    parser.add_argument(
        "--out",
        type=Path,
        default=ROOT / "data" / "manifests" / "review_queue.csv",
    )
    parser.add_argument(
        "--prefill",
        action="store_true",
        help="Copy suggested_* into status/group/morphology (verification still blank)",
    )
    parser.add_argument(
        "--relative-paths",
        action="store_true",
        help="Write repo-relative local_path instead of absolute (default: absolute + Excel links)",
    )
    args = parser.parse_args()

    if not args.manifest.exists():
        print(f"Manifest not found: {args.manifest}", file=sys.stderr)
        return 1

    frame = read_manifest_csv(args.manifest)
    from fossilai.dataset.review import build_review_frame

    absolute_paths = not args.relative_paths
    review = build_review_frame(
        frame, root=ROOT, prefill=args.prefill, absolute_paths=absolute_paths
    )
    write_review_csv(
        frame,
        args.out,
        root=ROOT,
        prefill=args.prefill,
        absolute_paths=absolute_paths,
    )
    missing = int((review["file_exists"] == "no").sum())
    empty_suggestions = int((review["suggested_group"].astype(str).str.strip() == "").sum())
    print(f"Review export: {args.out} ({len(review)} rows)", flush=True)
    print(
        f"  prefill={args.prefill} absolute_paths={absolute_paths} missing_files={missing}",
        flush=True,
    )
    print(f"  empty suggested_group (mostly GBIF): {empty_suggestions}", flush=True)
    if absolute_paths:
        print(
            "  Tip: in Excel, click open_image (enable links if prompted), "
            "or paste local_path into Explorer.",
            flush=True,
        )
    print(
        "Next: confirm labels, set verification=expert, then "
        "python scripts/07_apply_verified.py",
        flush=True,
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
