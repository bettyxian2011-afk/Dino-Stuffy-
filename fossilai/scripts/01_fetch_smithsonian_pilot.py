#!/usr/bin/env python3
"""Fetch ~100 rights-checked Smithsonian fossil images into data/raw/smithsonian."""

from __future__ import annotations

import argparse
import os
import sys
from pathlib import Path

from dotenv import load_dotenv

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

from fossilai.acquire.smithsonian import SmithsonianClient, acquire_smithsonian_pilot
from fossilai.dataset.manifest import write_manifest_csv


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--target", type=int, default=100, help="Target specimen count")
    parser.add_argument(
        "--out-dir",
        type=Path,
        default=ROOT / "data" / "raw" / "smithsonian",
        help="Download directory",
    )
    parser.add_argument(
        "--manifest",
        type=Path,
        default=ROOT / "data" / "manifests" / "smithsonian_pilot.csv",
        help="Output raw manifest CSV",
    )
    args = parser.parse_args()

    load_dotenv(ROOT / ".env")
    api_key = os.getenv("SMITHSONIAN_API_KEY", "").strip()
    if not api_key:
        print(
            "Missing SMITHSONIAN_API_KEY. Copy .env.example → .env and paste your "
            "api.data.gov key (https://api.data.gov/signup/).",
            file=sys.stderr,
        )
        return 1

    client = SmithsonianClient(api_key)
    print(
        f"Fetching up to {args.target} Smithsonian specimens → {args.out_dir}",
        flush=True,
    )
    result = acquire_smithsonian_pilot(
        client,
        out_dir=args.out_dir,
        target_records=args.target,
    )
    write_manifest_csv(result["rows"], args.manifest)
    print(
        f"Downloaded {result['downloaded']} images; "
        f"skipped {result['skipped']} (see {result['skips_path']})",
        flush=True,
    )
    print(f"Manifest: {args.manifest}", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
