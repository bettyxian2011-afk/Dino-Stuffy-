"""Smithsonian Open Access search + content client."""

from __future__ import annotations

import json
import time
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any, Iterator
from urllib.parse import quote

import requests
import yaml

from fossilai.acquire.download import download_file, write_sidecar_json
from fossilai.acquire.rights import (
    format_attribution,
    is_reusable_license,
    load_rights_config,
)

PACKAGE_ROOT = Path(__file__).resolve().parents[2]
DEFAULT_SOURCES_PATH = PACKAGE_ROOT / "configs" / "sources.yaml"
DEFAULT_BASE_URL = "https://api.si.edu/openaccess/api/v1.0"


@dataclass
class SmithsonianMedia:
    media_id: str
    media_url: str
    thumbnail_url: str | None
    license: str
    width: int | None = None
    height: int | None = None


@dataclass
class SmithsonianRecord:
    specimen_id: str
    content_url_key: str
    title: str
    scientific_name: str | None
    record_url: str | None
    data_source: str | None
    unit_code: str | None
    metadata_license: str | None
    media: list[SmithsonianMedia] = field(default_factory=list)
    raw: dict[str, Any] = field(default_factory=dict, repr=False)


@dataclass
class SkipEvent:
    specimen_id: str
    reason: str
    detail: str = ""


class SmithsonianClient:
    def __init__(
        self,
        api_key: str,
        *,
        base_url: str = DEFAULT_BASE_URL,
        session: requests.Session | None = None,
        pause_seconds: float = 0.25,
    ) -> None:
        if not api_key:
            raise ValueError("SMITHSONIAN_API_KEY is required")
        self.api_key = api_key
        self.base_url = base_url.rstrip("/")
        self.session = session or requests.Session()
        self.pause_seconds = pause_seconds

    def _get(
        self,
        path: str,
        params: dict[str, Any] | None = None,
        *,
        max_retries: int = 5,
        max_retry_wait_seconds: float = 30.0,
    ) -> dict[str, Any]:
        query = dict(params or {})
        query["api_key"] = self.api_key
        url = f"{self.base_url}/{path.lstrip('/')}"
        last_error: Exception | None = None
        for attempt in range(max_retries):
            response = self.session.get(url, params=query, timeout=60)
            if response.status_code == 429:
                retry_after = response.headers.get("Retry-After")
                if retry_after and retry_after.replace(".", "", 1).isdigit():
                    wait = float(retry_after)
                else:
                    wait = float(2**attempt)
                # Cap waits so a large Retry-After cannot hang the pilot for hours.
                wait = min(wait, max_retry_wait_seconds)
                print(
                    f"rate limited (429); sleeping {wait:.1f}s "
                    f"(attempt {attempt + 1}/{max_retries})",
                    flush=True,
                )
                time.sleep(wait)
                last_error = requests.HTTPError(
                    f"429 Too Many Requests for {url}", response=response
                )
                continue
            response.raise_for_status()
            payload = response.json()
            if self.pause_seconds:
                time.sleep(self.pause_seconds)
            return payload
        assert last_error is not None
        raise last_error

    def search(
        self,
        q: str,
        *,
        start: int = 0,
        rows: int = 50,
        sort: str = "relevancy",
    ) -> dict[str, Any]:
        return self._get(
            "search",
            {"q": q, "start": start, "rows": rows, "sort": sort, "type": "edanmdm"},
        )

    def iter_search(
        self,
        q: str,
        *,
        rows: int = 50,
        max_records: int | None = None,
    ) -> Iterator[dict[str, Any]]:
        start = 0
        yielded = 0
        while True:
            page = self.search(q, start=start, rows=rows)
            body = page.get("response") or {}
            batch = body.get("rows") or []
            if not batch:
                break
            for row in batch:
                yield row
                yielded += 1
                if max_records is not None and yielded >= max_records:
                    return
            start += len(batch)
            total = body.get("rowCount")
            if total is not None and start >= int(total):
                break
            if len(batch) < rows:
                break

    def content(self, content_url_key: str) -> dict[str, Any]:
        # content keys look like "edanmdm:nmnhpaleo_..." — encode safely
        encoded = quote(content_url_key, safe=":")
        payload = self._get(f"content/{encoded}")
        return payload.get("response") or {}


def _freetext_first(content: dict[str, Any], field: str) -> str | None:
    items = (content.get("freetext") or {}).get(field) or []
    if not items:
        return None
    return items[0].get("content")


def _indexed_first(content: dict[str, Any], field: str) -> str | None:
    values = (content.get("indexedStructured") or {}).get(field) or []
    if not values:
        return None
    return values[0]


def prefer_media_url(media_obj: dict[str, Any]) -> str | None:
    """Prefer screen/high-res JPEG over IDS delivery service when available."""
    resources = media_obj.get("resources") or []
    preferred_labels = (
        "High-resolution JPEG",
        "Screen Image",
        "High-resolution TIFF",
    )
    by_label = {r.get("label"): r.get("url") for r in resources if r.get("url")}
    for label in preferred_labels:
        if by_label.get(label):
            return by_label[label]
    return media_obj.get("content") or media_obj.get("thumbnail")


def _usage_access(value: Any) -> str | None:
    """SI sometimes returns metadata_usage/usage as a dict, sometimes as a list."""
    if value is None:
        return None
    if isinstance(value, dict):
        access = value.get("access")
        return str(access) if access is not None else None
    if isinstance(value, list):
        for item in value:
            if isinstance(item, dict) and item.get("access") is not None:
                return str(item["access"])
            if isinstance(item, str) and item.strip():
                return item.strip()
    if isinstance(value, str) and value.strip():
        return value.strip()
    return None


def _title_text(content_payload: dict[str, Any], dnr: dict[str, Any]) -> str:
    title = content_payload.get("title")
    if isinstance(title, str) and title.strip():
        return title
    dnr_title = dnr.get("title")
    if isinstance(dnr_title, dict):
        return str(dnr_title.get("content") or "")
    if isinstance(dnr_title, str):
        return dnr_title
    return ""


def _online_media_list(dnr: dict[str, Any]) -> list[dict[str, Any]]:
    online = dnr.get("online_media") or {}
    if isinstance(online, list):
        return [m for m in online if isinstance(m, dict)]
    if isinstance(online, dict):
        return [m for m in (online.get("media") or []) if isinstance(m, dict)]
    return []


def parse_record(content_payload: dict[str, Any]) -> SmithsonianRecord:
    content = content_payload.get("content") or {}
    dnr = content.get("descriptiveNonRepeating") or {}
    if not isinstance(dnr, dict):
        dnr = {}
    specimen_id = (
        dnr.get("record_ID")
        or content_payload.get("url")
        or content_payload.get("id")
        or "unknown"
    )
    metadata_license = _usage_access(dnr.get("metadata_usage"))
    scientific = _indexed_first(content, "scientific_name") or _freetext_first(
        content, "publisher"
    )

    media_list: list[SmithsonianMedia] = []
    for media_obj in _online_media_list(dnr):
        if (media_obj.get("type") or "").lower() not in ("images", "image", ""):
            # Keep Images; skip video/3d for V1 pilot
            if media_obj.get("type") and media_obj.get("type") != "Images":
                continue
        license_value = _usage_access(media_obj.get("usage")) or metadata_license
        url = prefer_media_url(media_obj)
        if not url:
            continue
        media_list.append(
            SmithsonianMedia(
                media_id=str(media_obj.get("id") or media_obj.get("guid") or url),
                media_url=url,
                thumbnail_url=media_obj.get("thumbnail"),
                license=str(license_value or ""),
                width=media_obj.get("width"),
                height=media_obj.get("height"),
            )
        )

    return SmithsonianRecord(
        specimen_id=str(specimen_id),
        content_url_key=str(content_payload.get("url") or ""),
        title=_title_text(content_payload, dnr),
        scientific_name=scientific,
        record_url=dnr.get("record_link") or dnr.get("guid"),
        data_source=dnr.get("data_source"),
        unit_code=dnr.get("unit_code") or content_payload.get("unitCode"),
        metadata_license=metadata_license,
        media=media_list,
        raw=content_payload,
    )


def load_smithsonian_queries(path: Path | None = None) -> list[dict[str, Any]]:
    sources_path = path or DEFAULT_SOURCES_PATH
    with sources_path.open(encoding="utf-8") as fh:
        data = yaml.safe_load(fh) or {}
    return list((data.get("smithsonian") or {}).get("queries") or [])


def load_smithsonian_settings(path: Path | None = None) -> dict[str, Any]:
    sources_path = path or DEFAULT_SOURCES_PATH
    with sources_path.open(encoding="utf-8") as fh:
        data = yaml.safe_load(fh) or {}
    return data.get("smithsonian") or {}


def extension_for_url(url: str) -> str:
    lower = url.lower()
    if ".tif" in lower:
        return ".tif"
    if ".png" in lower:
        return ".png"
    if ".jpg" in lower or ".jpeg" in lower or "jpeg" in lower:
        return ".jpg"
    return ".jpg"


def _load_existing_sidecars(out_dir: Path) -> list[dict[str, Any]]:
    """Resume from prior downloads so re-runs top up instead of starting over."""
    rows: list[dict[str, Any]] = []
    if not out_dir.exists():
        return rows
    for sidecar in sorted(out_dir.glob("*/*.json")):
        try:
            payload = json.loads(sidecar.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError):
            continue
        image_id = payload.get("image_id") or sidecar.stem
        local_image = None
        for ext in (".jpg", ".jpeg", ".png", ".tif", ".tiff"):
            candidate = sidecar.with_name(f"{image_id}{ext}")
            if candidate.exists():
                local_image = candidate
                break
        if local_image is None:
            continue
        download_meta = payload.get("download") or {}
        rows.append(
            {
                "image_id": image_id,
                "specimen_id": str(payload.get("specimen_id") or sidecar.parent.name),
                "source": payload.get("source") or "smithsonian",
                "source_url": payload.get("source_url") or "",
                "media_url": payload.get("media_url") or "",
                "local_path": str(local_image),
                "license": payload.get("license") or "",
                "attribution": payload.get("attribution") or "",
                "status": payload.get("suggested_status") or "fossil",
                "group": payload.get("suggested_group") or "",
                "morphology": payload.get("suggested_morphology") or "",
                "taxon": payload.get("taxon") or "",
                "verification": payload.get("verification") or "unverified",
                "completeness": "unknown",
                "split": "",
                "query_name": payload.get("query_name") or "",
                "sha256": download_meta.get("sha256") or "",
            }
        )
    return rows


def acquire_smithsonian_pilot(
    client: SmithsonianClient,
    *,
    out_dir: Path,
    target_records: int = 100,
    queries: list[dict[str, Any]] | None = None,
    sources_path: Path | None = None,
) -> dict[str, Any]:
    """
    Search → content → rights check → download.

    Writes images under out_dir/{specimen_id}/ with sidecar JSON.
    Returns summary + row dicts for the raw manifest.
    """
    settings = load_smithsonian_settings(sources_path)
    rights_cfg = load_rights_config(sources_path)
    query_list = queries if queries is not None else load_smithsonian_queries(sources_path)
    rows_per_page = int(settings.get("rows_per_page") or 50)
    pause = float(settings.get("request_pause_seconds") or client.pause_seconds)
    client.pause_seconds = pause

    out_dir.mkdir(parents=True, exist_ok=True)
    skips_path = out_dir.parent / "smithsonian_skips.jsonl"

    rows = _load_existing_sidecars(out_dir)
    skips: list[SkipEvent] = []
    seen_specimens: set[str] = {str(r["specimen_id"]) for r in rows}
    seen_media_urls: set[str] = {str(r["media_url"]) for r in rows if r.get("media_url")}
    if rows:
        print(f"resuming with {len(rows)} existing downloads in {out_dir}", flush=True)

    for query_index, query in enumerate(query_list):
        if len(rows) >= target_records:
            break
        q = query["q"]
        suggest_group = query.get("suggest_group")
        suggest_morphology = query.get("suggest_morphology")
        query_name = query.get("name") or q
        remaining_queries = len(query_list) - query_index
        remaining_needed = target_records - len(rows)
        # Redistribute leftover quota when earlier queries under-deliver.
        per_query_cap = max(
            1, (remaining_needed + remaining_queries - 1) // max(remaining_queries, 1)
        )
        print(
            f"query start: {query_name} (need {per_query_cap}, have {len(rows)}/{target_records})",
            flush=True,
        )

        # Over-fetch search hits; many lack downloadable media after content fetch
        search_budget = min(max(per_query_cap * 8, 40), max(40, remaining_needed * 4))
        accepted_for_query = 0

        try:
            for hit in client.iter_search(q, rows=rows_per_page, max_records=search_budget):
                if len(rows) >= target_records or accepted_for_query >= per_query_cap:
                    break

                content_key = hit.get("url")
                if not content_key:
                    skips.append(SkipEvent("unknown", "missing_content_key", query_name))
                    continue

                if not hit.get("thumbnail"):
                    indexed = ((hit.get("content") or {}).get("indexedStructured") or {})
                    if "Images" not in (indexed.get("online_media_type") or []):
                        skips.append(SkipEvent(str(content_key), "no_thumbnail_hint", query_name))
                        continue

                try:
                    content_payload = client.content(str(content_key))
                except requests.HTTPError as exc:
                    skips.append(SkipEvent(str(content_key), "content_http_error", str(exc)))
                    if getattr(exc.response, "status_code", None) == 429:
                        print(f"  content rate-limited; ending query {query_name}", flush=True)
                        break
                    continue

                try:
                    record = parse_record(content_payload)
                except (TypeError, AttributeError, KeyError, ValueError) as exc:
                    skips.append(SkipEvent(str(content_key), "parse_error", str(exc)))
                    continue

                if record.specimen_id in seen_specimens:
                    skips.append(SkipEvent(record.specimen_id, "duplicate_specimen", query_name))
                    continue

                if not record.media:
                    skips.append(SkipEvent(record.specimen_id, "no_downloadable_media", query_name))
                    if len(skips) % 10 == 0:
                        print(
                            f"  … {len(skips)} skips so far, {len(rows)} downloaded "
                            f"(last: no_downloadable_media)",
                            flush=True,
                        )
                    continue

                meta_decision = is_reusable_license(record.metadata_license, rights_cfg)
                if not meta_decision.allowed:
                    skips.append(
                        SkipEvent(
                            record.specimen_id,
                            "metadata_license_blocked",
                            meta_decision.reason,
                        )
                    )
                    continue

                specimen_dir = out_dir / _safe_dirname(record.specimen_id)
                specimen_dir.mkdir(parents=True, exist_ok=True)
                downloaded_any = False

                for index, media in enumerate(record.media):
                    if len(rows) >= target_records:
                        break
                    media_decision = is_reusable_license(media.license, rights_cfg)
                    if not media_decision.allowed:
                        skips.append(
                            SkipEvent(
                                record.specimen_id,
                                "media_license_blocked",
                                f"{media.media_id}:{media_decision.reason}",
                            )
                        )
                        continue
                    if media.media_url in seen_media_urls:
                        skips.append(
                            SkipEvent(
                                record.specimen_id, "duplicate_media_url", media.media_url
                            )
                        )
                        continue

                    ext = extension_for_url(media.media_url)
                    image_id = f"si_{_safe_dirname(record.specimen_id)}_{index:02d}"
                    image_path = specimen_dir / f"{image_id}{ext}"

                    try:
                        dl_meta = download_file(
                            media.media_url, image_path, session=client.session
                        )
                    except requests.RequestException as exc:
                        skips.append(
                            SkipEvent(
                                record.specimen_id,
                                "download_failed",
                                f"{media.media_url}: {exc}",
                            )
                        )
                        continue

                    attribution = format_attribution(
                        source="smithsonian",
                        data_source=record.data_source,
                        title=record.title,
                        record_url=record.record_url,
                        license_value=media.license or record.metadata_license,
                    )
                    sidecar = {
                        "image_id": image_id,
                        "specimen_id": record.specimen_id,
                        "source": "smithsonian",
                        "query_name": query_name,
                        "content_url_key": record.content_url_key,
                        "source_url": record.record_url,
                        "media_url": media.media_url,
                        "media_id": media.media_id,
                        "license": media.license or record.metadata_license,
                        "attribution": attribution,
                        "title": record.title,
                        "taxon": record.scientific_name,
                        "unit_code": record.unit_code,
                        "data_source": record.data_source,
                        "suggested_status": "fossil",
                        "suggested_group": suggest_group,
                        "suggested_morphology": suggest_morphology,
                        "verification": "unverified",
                        "download": dl_meta,
                    }
                    write_sidecar_json(specimen_dir / f"{image_id}.json", sidecar)

                    rows.append(
                        {
                            "image_id": image_id,
                            "specimen_id": record.specimen_id,
                            "source": "smithsonian",
                            "source_url": record.record_url or "",
                            "media_url": media.media_url,
                            "local_path": str(image_path),
                            "license": media.license or record.metadata_license or "",
                            "attribution": attribution,
                            "status": "fossil",
                            "group": suggest_group or "",
                            "morphology": suggest_morphology or "",
                            "taxon": record.scientific_name or "",
                            "verification": "unverified",
                            "completeness": "unknown",
                            "split": "",
                            "query_name": query_name,
                            "sha256": dl_meta["sha256"],
                        }
                    )
                    seen_media_urls.add(media.media_url)
                    downloaded_any = True
                    break  # one image per specimen

                if downloaded_any:
                    seen_specimens.add(record.specimen_id)
                    accepted_for_query += 1
                    print(
                        f"  downloaded {len(rows)}/{target_records}: "
                        f"{record.specimen_id} [{query_name}]",
                        flush=True,
                    )
        except requests.HTTPError as exc:
            print(f"  search aborted for {query_name}: {exc}", flush=True)
            skips.append(SkipEvent(query_name, "search_http_error", str(exc)))

        print(
            f"query done: {query_name} accepted={accepted_for_query} total={len(rows)}",
            flush=True,
        )

    with skips_path.open("w", encoding="utf-8") as fh:
        for event in skips:
            fh.write(
                json.dumps(
                    {
                        "specimen_id": event.specimen_id,
                        "reason": event.reason,
                        "detail": event.detail,
                    },
                    ensure_ascii=False,
                )
                + "\n"
            )

    return {
        "downloaded": len(rows),
        "skipped": len(skips),
        "rows": rows,
        "skips_path": str(skips_path),
    }


def _safe_dirname(value: str) -> str:
    return "".join(ch if ch.isalnum() or ch in "-_" else "_" for ch in value)
