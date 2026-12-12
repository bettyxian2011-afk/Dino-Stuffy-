#!/usr/bin/env python3
"""Accept expert-reviewed rows into data/verified/ + verified manifest.

Only verification=expert (default) is accepted. Validates label enums and
copies images. Prints coverage gates (groups + non-fossil/uncertain controls).
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

from fossilai.dataset.manifest import write_manifest_csv
from fossilai.dataset.review import apply_verified_reviews, coverage_report
import pandas as pd


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--review",
        type=Path,
        default=ROOT / "data" / "manifests" / "review_queue.csv",
        help="Filled review CSV",
    )
    parser.add_argument(
        "--out-manifest",
        type=Path,
        default=ROOT / "data" / "manifests" / "verified.csv",
    )
    parser.add_argument(
        "--verified-dir",
        type=Path,
        default=ROOT / "data" / "verified",
    )
    parser.add_argument(
        "--accept",
        default="expert",
        help="Comma-separated verification values to accept (default: expert)",
    )
    parser.add_argument(
        "--coverage-json",
        type=Path,
        default=ROOT / "reports" / "coverage_gate.json",
    )
    args = parser.parse_args()

    if not args.review.exists():
        print(f"Review CSV not found: {args.review}", file=sys.stderr)
        return 1

    review = pd.read_csv(args.review, dtype=str).fillna("")
    accept = {v.strip().lower() for v in args.accept.split(",") if v.strip()}
    result = apply_verified_reviews(
        review,
        verified_root=args.verified_dir,
        accept=accept,
    )
    write_manifest_csv(result["accepted"], args.out_manifest)

    accepted_frame = pd.DataFrame(result["accepted"])
    if accepted_frame.empty:
        accepted_frame = pd.DataFrame(columns=["status", "group"])
    report = coverage_report(accepted_frame)
    args.coverage_json.parent.mkdir(parents=True, exist_ok=True)
    args.coverage_json.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")

    print(f"Accepted {len(result['accepted'])} → {args.out_manifest}", flush=True)
    print(f"Rejected {len(result['rejected'])}", flush=True)
    if result["rejected"][:5]:
        for item in result["rejected"][:5]:
            print(f"  reject {item.get('image_id')}: {item.get('reason')} ({item.get('detail')})", flush=True)
        if len(result["rejected"]) > 5:
            print(f"  … {len(result['rejected']) - 5} more", flush=True)
    print(
        f"Coverage: n={report['n']} groups_ok={report['groups_ok']} "
        f"control_ok={report['control_ok']} "
        f"control_fraction={report['control_fraction']:.2%} "
        f"ready={report['ready_for_training_gate']}",
        flush=True,
    )
    if report["missing_groups"]:
        print(f"  missing groups: {', '.join(report['missing_groups'])}", flush=True)
    print(f"Coverage JSON: {args.coverage_json}", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
