#!/usr/bin/env python3
"""Add section, subtype and attribution to a review CSV made before sections.

Sections come from the existing labels. Shark teeth are matched by taxon and
lose their verification mark, because a person has to confirm each is a loose
tooth and not a jaw. The input file is never changed.
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

import pandas as pd

from fossilai.dataset.review import REVIEW_COLUMNS
from fossilai.labels import derive_section, load_labels


def add_sections(review: pd.DataFrame, manifest: pd.DataFrame) -> pd.DataFrame:
    labels = load_labels()
    out = review.copy()
    out["status"] = out["status"].str.strip().str.replace("-", "_")
    derived = [
        derive_section(r["status"], r["group"], r["morphology"], r["taxon"], labels)
        for r in out.to_dict(orient="records")
    ]
    out["section"] = [section for section, _ in derived]
    out["subtype"] = [subtype for _, subtype in derived]
    credit = dict(zip(manifest["image_id"], manifest["attribution"]))
    out["attribution"] = out["image_id"].map(credit).fillna("")

    sharks = out["section"] == "shark_tooth"
    out.loc[sharks, "verification"] = ""
    out.loc[sharks, "reviewer_notes"] = (
        "confirm: loose shark tooth, not a jaw; " + out.loc[sharks, "reviewer_notes"]
    )
    return out.reindex(columns=REVIEW_COLUMNS, fill_value="")


def main() -> int:
    manifests = ROOT / "data" / "manifests"
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--in", dest="infile", type=Path, default=manifests / "review_queue_assisted.csv"
    )
    parser.add_argument(
        "--manifest", type=Path, default=manifests / "raw_unified.csv"
    )
    parser.add_argument(
        "--out", type=Path, default=manifests / "review_queue_sections.csv"
    )
    args = parser.parse_args()
    if args.out.exists():
        print(f"{args.out} already exists; move it first.", file=sys.stderr)
        return 1

    review = pd.read_csv(args.infile, dtype=str, encoding="utf-8-sig").fillna("")
    manifest = pd.read_csv(args.manifest, dtype=str).fillna("")
    out = add_sections(review, manifest)
    out.to_csv(args.out, index=False, na_rep="")
    counts = out["section"].replace("", "(none)").value_counts().to_dict()
    print(f"Wrote {args.out} ({len(out)} rows): {counts}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
