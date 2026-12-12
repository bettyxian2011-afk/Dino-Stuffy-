#!/usr/bin/env python3
"""Assisted review: Gemini vision + museum page + cheat-sheet rules.

High-confidence rows get verification=expert (school-project policy B).
Conflicts / uncertain / low confidence go to review_audit.csv for human eyes.
Preserves existing verification=expert rows unless --force.
"""

from __future__ import annotations

import argparse
import os
import sys
from pathlib import Path

from dotenv import load_dotenv

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

import pandas as pd

from fossilai.review.assisted import run_assisted_review, write_jsonl
from fossilai.review.gemini_labeler import DEFAULT_MODEL, GeminiLabeler


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--in",
        dest="infile",
        type=Path,
        default=ROOT / "data" / "manifests" / "review_queue_abs.csv",
    )
    parser.add_argument(
        "--out",
        type=Path,
        default=ROOT / "data" / "manifests" / "review_queue_assisted.csv",
        help="Output CSV (separate from Excel-locked review_queue_abs.csv by default)",
    )
    parser.add_argument(
        "--audit",
        type=Path,
        default=ROOT / "data" / "manifests" / "review_audit.csv",
    )
    parser.add_argument(
        "--log",
        type=Path,
        default=ROOT / "reports" / "assisted_review_log.jsonl",
    )
    parser.add_argument("--force", action="store_true", help="Re-label expert rows too")
    parser.add_argument("--limit", type=int, default=None, help="Max rows to process")
    parser.add_argument("--pause", type=float, default=0.35)
    args = parser.parse_args()

    load_dotenv(ROOT / ".env")
    # Also allow key living in sibling dino_app/.env for convenience
    if not os.getenv("GEMINI_API_KEY"):
        load_dotenv(ROOT.parent / "dino_app" / ".env")

    api_key = os.getenv("GEMINI_API_KEY", "").strip()
    if not api_key:
        print(
            "Missing GEMINI_API_KEY. Add it to fossilai/.env (see .env.example).",
            file=sys.stderr,
        )
        return 1

    if not args.infile.exists():
        print(f"Input not found: {args.infile}", file=sys.stderr)
        return 1

    model = os.getenv("GEMINI_MODEL", "").strip() or DEFAULT_MODEL
    frame = pd.read_csv(args.infile, dtype=str).fillna("")
    already = int((frame["verification"].str.lower() == "expert").sum()) if "verification" in frame.columns else 0
    print(
        f"Loaded {len(frame)} rows from {args.infile} "
        f"(existing expert={already}, model={model})",
        flush=True,
    )

    labeler = GeminiLabeler(api_key, model=model)
    out, audit, logs = run_assisted_review(
        frame,
        labeler=labeler,
        root=ROOT,
        force=args.force,
        limit=args.limit,
        pause_seconds=args.pause,
        checkpoint_every=10,
        checkpoint_path=args.out,
    )
    args.out.parent.mkdir(parents=True, exist_ok=True)

    def _safe_to_csv(frame: pd.DataFrame, path: Path) -> Path:
        try:
            frame.to_csv(path, index=False, na_rep="")
            return path
        except PermissionError:
            alt = path.with_name(path.stem + "_write.csv")
            frame.to_csv(alt, index=False, na_rep="")
            print(
                f"Permission denied writing {path}; wrote {alt} instead "
                "(close Excel if it has the file open).",
                flush=True,
            )
            return alt

    out_path = _safe_to_csv(out, args.out)
    audit_path = _safe_to_csv(audit, args.audit)
    write_jsonl(logs, args.log)

    expert = int((out["verification"].str.lower() == "expert").sum())
    print(f"Wrote {out_path}", flush=True)
    print(f"Expert rows: {expert}/{len(out)}", flush=True)
    print(f"Audit rows: {len(audit)} → {audit_path}", flush=True)
    print(f"Log: {args.log}", flush=True)
    print(
        "Next: review audit CSV, fix those rows, then "
        f"python scripts/07_apply_verified.py --review {out_path}",
        flush=True,
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
