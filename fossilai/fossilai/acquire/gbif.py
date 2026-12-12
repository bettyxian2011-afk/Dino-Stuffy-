"""GBIF FOSSIL_SPECIMEN + StillImage client (Phase 1 second source)."""

from __future__ import annotations

import time
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Iterator

import requests
import yaml

PACKAGE_ROOT = Path(__file__).resolve().parents[2]
DEFAULT_SOURCES_PATH = PACKAGE_ROOT / "configs" / "sources.yaml"
DEFAULT_BASE_URL = "https://api.gbif.org/v1"


@dataclass
class GbifMediaHit:
    gbif_id: str
    scientific_name: str | None
    media_url: str
    license: str | None
    rights_holder: str | None
    source_url: str | None
    raw: dict[str, Any]


class GbifClient:
    def __init__(
        self,
        *,
        base_url: str = DEFAULT_BASE_URL,
        session: requests.Session | None = None,
        pause_seconds: float = 0.2,
    ) -> None:
        self.base_url = base_url.rstrip("/")
        self.session = session or requests.Session()
        self.pause_seconds = pause_seconds

    def _get(self, path: str, params: dict[str, Any] | None = None) -> dict[str, Any]:
        url = f"{self.base_url}/{path.lstrip('/')}"
        response = self.session.get(url, params=params or {}, timeout=60)
        response.raise_for_status()
        if self.pause_seconds:
            time.sleep(self.pause_seconds)
        return response.json()

    def iter_fossil_occurrences(
        self,
        *,
        limit: int = 100,
        max_records: int | None = None,
        extra_params: dict[str, Any] | None = None,
    ) -> Iterator[dict[str, Any]]:
        offset = 0
        yielded = 0
        while True:
            params: dict[str, Any] = {
                "basisOfRecord": "FOSSIL_SPECIMEN",
                "mediaType": "StillImage",
                "limit": limit,
                "offset": offset,
            }
            if extra_params:
                params.update(extra_params)
            page = self._get("occurrence/search", params)
            results = page.get("results") or []
            if not results:
                break
            for row in results:
                yield row
                yielded += 1
                if max_records is not None and yielded >= max_records:
                    return
            if page.get("endOfRecords"):
                break
            offset += len(results)


def extract_media_hits(occurrence: dict[str, Any]) -> list[GbifMediaHit]:
    gbif_id = str(occurrence.get("key") or occurrence.get("gbifID") or "")
    scientific = occurrence.get("scientificName")
    source_url = (
        f"https://www.gbif.org/occurrence/{gbif_id}" if gbif_id else None
    )
    hits: list[GbifMediaHit] = []
    for media in occurrence.get("media") or []:
        if (media.get("type") or "").lower() not in ("stillimage", "image", ""):
            continue
        url = media.get("identifier") or media.get("references")
        if not url:
            continue
        hits.append(
            GbifMediaHit(
                gbif_id=gbif_id,
                scientific_name=scientific,
                media_url=str(url),
                # The occurrence license covers the data record, not the photo,
                # so an image without its own license stays unlicensed.
                license=media.get("license"),
                rights_holder=(
                    media.get("creator")
                    or media.get("rightsHolder")
                    or occurrence.get("rightsHolder")
                    or occurrence.get("institutionCode")
                ),
                source_url=source_url,
                raw={"occurrence": occurrence, "media": media},
            )
        )
    return hits


def load_gbif_settings(path: Path | None = None) -> dict[str, Any]:
    sources_path = path or DEFAULT_SOURCES_PATH
    with sources_path.open(encoding="utf-8") as fh:
        data = yaml.safe_load(fh) or {}
    return data.get("gbif") or {}
