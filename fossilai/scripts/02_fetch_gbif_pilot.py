#!/usr/bin/env python3
"""Fetch GBIF FOSSIL_SPECIMEN StillImage records (rights-filtered) — Phase 1 second source."""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

from fossilai.acquire.download import download_file, write_sidecar_json
from fossilai.acquire.gbif import GbifClient, extract_media_hits
from fossilai.acquire.rights import format_attribution, is_reusable_license, load_rights_config
from fossilai.dataset.manifest import write_manifest_csv


def _safe(value: str) -> str:
    return "".join(ch if ch.isalnum() or ch in "-_" else "_" for ch in value)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--target", type=int, default=100)
    parser.add_argument(
        "--out-dir",
        type=Path,
        default=ROOT / "data" / "raw" / "gbif",
    )
    parser.add_argument(
        "--manifest",
        type=Path,
        default=ROOT / "data" / "manifests" / "gbif_pilot.csv",
    )
    args = parser.parse_args()

    client = GbifClient()
    rights_cfg = load_rights_config()
    args.out_dir.mkdir(parents=True, exist_ok=True)

    rows: list[dict] = []
    skips = 0
    seen_urls: set[str] = set()

    print(f"Fetching up to {args.target} GBIF fossil images → {args.out_dir}")
    for occurrence in client.iter_fossil_occurrences(max_records=args.target * 5):
        if len(rows) >= args.target:
            break
        for hit in extract_media_hits(occurrence):
            if len(rows) >= args.target:
                break
            decision = is_reusable_license(hit.license, rights_cfg)
            if not decision.allowed:
                skips += 1
                continue
            if hit.media_url in seen_urls:
                skips += 1
                continue

            specimen_id = f"gbif_{hit.gbif_id}"
            specimen_dir = args.out_dir / _safe(specimen_id)
            image_id = f"gbif_{hit.gbif_id}_00"
            image_path = specimen_dir / f"{image_id}.jpg"
            try:
                dl_meta = download_file(hit.media_url, image_path, session=client.session)
            except Exception as exc:  # noqa: BLE001 — log and continue pilot
                print(f"skip download {hit.media_url}: {exc}")
                skips += 1
                continue

            attribution = format_attribution(
                source="gbif",
                data_source=hit.rights_holder,
                title=hit.scientific_name,
                record_url=hit.source_url,
                license_value=hit.license,
            )
            sidecar = {
                "image_id": image_id,
                "specimen_id": specimen_id,
                "source": "gbif",
                "source_url": hit.source_url,
                "media_url": hit.media_url,
                "license": hit.license,
                "attribution": attribution,
                "taxon": hit.scientific_name,
                "verification": "unverified",
                "download": dl_meta,
            }
            write_sidecar_json(specimen_dir / f"{image_id}.json", sidecar)
            rows.append(
                {
                    "image_id": image_id,
                    "specimen_id": specimen_id,
                    "source": "gbif",
                    "source_url": hit.source_url or "",
                    "media_url": hit.media_url,
                    "local_path": str(image_path),
                    "license": hit.license or "",
                    "attribution": attribution,
                    "status": "fossil",
                    "group": "",
                    "morphology": "",
                    "taxon": hit.scientific_name or "",
                    "verification": "unverified",
                    "completeness": "unknown",
                    "split": "",
                    "query_name": "fossil_specimen_images",
                    "sha256": dl_meta["sha256"],
                }
            )
            seen_urls.add(hit.media_url)
            break  # one image per occurrence for pilot diversity

    write_manifest_csv(rows, args.manifest)
    print(f"Downloaded {len(rows)} images; skipped {skips}")
    print(f"Manifest: {args.manifest}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
