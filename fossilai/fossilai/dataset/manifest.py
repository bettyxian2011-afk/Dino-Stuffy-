"""CSV/Parquet manifest schema helpers."""

from __future__ import annotations

from pathlib import Path
from typing import Any, Iterable

import pandas as pd

from fossilai.dataset.paths import to_repo_relative

MANIFEST_COLUMNS = [
    "image_id",
    "specimen_id",
    "source",
    "source_url",
    "media_url",
    "local_path",
    "license",
    "attribution",
    "section",
    "subtype",
    "status",
    "group",
    "morphology",
    "taxon",
    "verification",
    "completeness",
    "split",
    "query_name",
    "sha256",
]


def rows_to_frame(rows: Iterable[dict[str, Any]]) -> pd.DataFrame:
    frame = pd.DataFrame(list(rows))
    for col in MANIFEST_COLUMNS:
        if col not in frame.columns:
            frame[col] = ""
    if "local_path" in frame.columns:
        frame["local_path"] = frame["local_path"].map(
            lambda p: to_repo_relative(p) if str(p).strip() else ""
        )
    return frame[MANIFEST_COLUMNS]


def write_manifest_csv(rows: Iterable[dict[str, Any]], path: Path) -> Path:
    path.parent.mkdir(parents=True, exist_ok=True)
    frame = rows_to_frame(rows)
    frame.to_csv(path, index=False)
    return path


def read_manifest_csv(path: Path) -> pd.DataFrame:
    return pd.read_csv(path, dtype=str).fillna("")


def media_url_hash_key(media_url: str) -> str:
    return (media_url or "").strip().lower()


def dedupe_by_media_url(rows: list[dict[str, Any]]) -> list[dict[str, Any]]:
    seen: set[str] = set()
    out: list[dict[str, Any]] = []
    for row in rows:
        key = media_url_hash_key(str(row.get("media_url") or ""))
        if not key or key in seen:
            continue
        seen.add(key)
        out.append(row)
    return out
