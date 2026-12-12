"""Build labeling context from sidecars + APIs (SI HTML pages often 403)."""

from __future__ import annotations

import json
import os
from pathlib import Path
from typing import Any

import requests

from fossilai.dataset.paths import resolve_repo_path
from fossilai.review.page_fetch import PageFetchResult, fetch_page_text


def _sidecar_path(image_path: Path) -> Path:
    return image_path.with_suffix(".json")


def load_sidecar_text(image_path: Path) -> str:
    side = _sidecar_path(image_path)
    if not side.is_file():
        return ""
    try:
        data = json.loads(side.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return ""
    keys = [
        "title",
        "taxon",
        "data_source",
        "unit_code",
        "license",
        "suggested_status",
        "suggested_group",
        "suggested_morphology",
        "query_name",
        "source",
        "source_url",
    ]
    parts = [f"{k}: {data.get(k)}" for k in keys if data.get(k)]
    return "Sidecar metadata. " + " | ".join(parts)


def fetch_smithsonian_api_text(
    specimen_id: str,
    *,
    content_url_key: str = "",
    api_key: str = "",
    session: requests.Session | None = None,
) -> PageFetchResult:
    key = api_key or os.getenv("SMITHSONIAN_API_KEY", "").strip()
    if not key:
        return PageFetchResult(url="", ok=False, text="", error="missing_si_api_key")
    # Prefer content key from sidecar; else construct edanmdm:{specimen_id}
    cid = content_url_key or (f"edanmdm:{specimen_id}" if specimen_id else "")
    if not cid:
        return PageFetchResult(url="", ok=False, text="", error="missing_content_key")
    from urllib.parse import quote

    sess = session or requests.Session()
    url = f"https://api.si.edu/openaccess/api/v1.0/content/{quote(cid, safe=':')}"
    try:
        response = sess.get(url, params={"api_key": key}, timeout=45)
        response.raise_for_status()
        payload = response.json().get("response") or {}
        content = payload.get("content") or {}
        dnr = content.get("descriptiveNonRepeating") or {}
        freetext = content.get("freetext") or {}
        indexed = content.get("indexedStructured") or {}
        chunks: list[str] = [
            f"title: {payload.get('title')}",
            f"unit: {payload.get('unitCode')}",
            f"data_source: {dnr.get('data_source')}",
            f"metadata_usage: {(dnr.get('metadata_usage') or {})}",
        ]
        for field, values in indexed.items():
            if isinstance(values, list) and values:
                chunks.append(f"{field}: {', '.join(str(v) for v in values[:12])}")
        for field, items in freetext.items():
            if not isinstance(items, list):
                continue
            for item in items[:6]:
                if isinstance(item, dict):
                    chunks.append(f"{item.get('label') or field}: {item.get('content')}")
        text = "Smithsonian Open Access API. " + " | ".join(c for c in chunks if c)
        return PageFetchResult(url=url, ok=True, text=text[:8000], status_code=200)
    except requests.RequestException as exc:
        return PageFetchResult(url=url, ok=False, text="", error=str(exc))


def fetch_gbif_api_text(
    specimen_id: str,
    *,
    session: requests.Session | None = None,
) -> PageFetchResult:
    # specimen_id like gbif_123456
    gbif_id = specimen_id.replace("gbif_", "").strip()
    if not gbif_id.isdigit():
        return PageFetchResult(url="", ok=False, text="", error="bad_gbif_id")
    url = f"https://api.gbif.org/v1/occurrence/{gbif_id}"
    sess = session or requests.Session()
    try:
        response = sess.get(url, timeout=45)
        response.raise_for_status()
        data = response.json()
        keys = [
            "scientificName",
            "basisOfRecord",
            "kingdom",
            "phylum",
            "class",
            "order",
            "family",
            "genus",
            "datasetName",
            "license",
            "media",
        ]
        parts = []
        for k in keys:
            if k == "media":
                continue
            if data.get(k) is not None:
                parts.append(f"{k}: {data.get(k)}")
        text = "GBIF occurrence API. " + " | ".join(parts)
        # Fossil signal
        if str(data.get("basisOfRecord", "")).upper() == "FOSSIL_SPECIMEN":
            text += " | fossil: true | paleobiology: fossil specimen"
        return PageFetchResult(url=url, ok=True, text=text[:8000], status_code=200)
    except requests.RequestException as exc:
        return PageFetchResult(url=url, ok=False, text="", error=str(exc))


def build_context(
    row: dict[str, Any],
    *,
    root: Path,
    session: requests.Session | None = None,
) -> PageFetchResult:
    """Best-effort context: sidecar + source API + optional HTML."""
    local = resolve_repo_path(str(row.get("local_path") or ""), root)
    parts: list[str] = []
    ok = False
    errors: list[str] = []

    side = load_sidecar_text(local) if local.is_file() else ""
    if side:
        parts.append(side)
        ok = True

    source = str(row.get("source") or "").lower()
    specimen_id = str(row.get("specimen_id") or "")
    content_key = ""
    side_path = _sidecar_path(local) if local.is_file() else None
    if side_path and side_path.is_file():
        try:
            content_key = str(
                json.loads(side_path.read_text(encoding="utf-8")).get("content_url_key")
                or ""
            )
        except (OSError, json.JSONDecodeError):
            content_key = ""

    if source == "smithsonian" or specimen_id.startswith("nmnh"):
        api = fetch_smithsonian_api_text(
            specimen_id, content_url_key=content_key, session=session
        )
        if api.ok:
            parts.append(api.text)
            ok = True
        else:
            errors.append(api.error)

    if source == "gbif" or specimen_id.startswith("gbif_"):
        api = fetch_gbif_api_text(specimen_id, session=session)
        if api.ok:
            parts.append(api.text)
            ok = True
        else:
            errors.append(api.error)

    # HTML often 403 for SI; keep as optional bonus
    url = str(row.get("source_url") or "")
    if url and not ok:
        html = fetch_page_text(url, session=session, timeout=20)
        if html.ok and html.text:
            parts.append(html.text)
            ok = True
        else:
            errors.append(html.error or "html_failed")

    # Always include CSV hints
    parts.append(
        "CSV hints. "
        f"taxon={row.get('taxon')} | suggested_status={row.get('suggested_status')} | "
        f"suggested_group={row.get('suggested_group')} | "
        f"suggested_morphology={row.get('suggested_morphology')}"
    )

    text = "\n".join(parts)
    return PageFetchResult(
        url=url,
        ok=ok or bool(side),
        text=text[:10000],
        error="; ".join(e for e in errors if e),
    )
