"""Fetch museum/GBIF source pages and extract plain text for labeling."""

from __future__ import annotations

import re
from dataclasses import dataclass
from html.parser import HTMLParser
from typing import Any

import requests

USER_AGENT = "FossilAI/0.1 (+assisted-review; research)"
DEFAULT_TIMEOUT = 30
MAX_CHARS = 8000


class _TextExtractor(HTMLParser):
    def __init__(self) -> None:
        super().__init__()
        self._chunks: list[str] = []
        self._skip = 0

    def handle_starttag(self, tag: str, attrs: list[tuple[str, str | None]]) -> None:
        if tag in {"script", "style", "noscript", "svg"}:
            self._skip += 1

    def handle_endtag(self, tag: str) -> None:
        if tag in {"script", "style", "noscript", "svg"} and self._skip:
            self._skip -= 1

    def handle_data(self, data: str) -> None:
        if self._skip:
            return
        text = data.strip()
        if text:
            self._chunks.append(text)

    def text(self) -> str:
        joined = " ".join(self._chunks)
        return re.sub(r"\s+", " ", joined).strip()


@dataclass
class PageFetchResult:
    url: str
    ok: bool
    text: str
    error: str = ""
    status_code: int | None = None


def html_to_text(html: str) -> str:
    parser = _TextExtractor()
    try:
        parser.feed(html)
        parser.close()
    except Exception:  # noqa: BLE001 — soft-fail bad HTML
        # Fallback: crude tag strip
        return re.sub(r"<[^>]+>", " ", html)
    return parser.text()


def fetch_page_text(
    url: str,
    *,
    session: requests.Session | None = None,
    timeout: int = DEFAULT_TIMEOUT,
    max_chars: int = MAX_CHARS,
) -> PageFetchResult:
    if not url or not str(url).strip():
        return PageFetchResult(url=url or "", ok=False, text="", error="missing_url")

    sess = session or requests.Session()
    try:
        response = sess.get(
            url,
            timeout=timeout,
            headers={"User-Agent": USER_AGENT},
            allow_redirects=True,
        )
        response.raise_for_status()
        ctype = (response.headers.get("Content-Type") or "").lower()
        if "html" not in ctype and "text" not in ctype and ctype:
            # Still try decode; some SI pages omit content-type
            pass
        text = html_to_text(response.text)
        if len(text) > max_chars:
            text = text[:max_chars] + "…"
        return PageFetchResult(
            url=url, ok=True, text=text, status_code=response.status_code
        )
    except requests.RequestException as exc:
        return PageFetchResult(url=url, ok=False, text="", error=str(exc))


def page_signal_summary(text: str) -> dict[str, Any]:
    """Lightweight keyword flags used by deterministic rules."""
    lower = (text or "").lower()
    return {
        "mentions_fossil": "fossil" in lower or "paleobiology" in lower,
        "mentions_herbarium": any(
            k in lower
            for k in (
                "herbarium",
                "pressed specimen",
                "angiosperms",
                "catalog: angiosperms",
            )
        ),
        "mentions_leaf": any(
            k in lower
            for k in (
                "dicot leaf",
                "fossil leaf",
                "leaf impression",
                "leaf frond",
                "fossilized impressions of a dicot leaf",
            )
        ),
        "mentions_seed_fern": "seed fern" in lower,
        "mentions_petrified_wood": "petrified wood" in lower or "fossil wood" in lower,
        "mentions_living_collector_only": bool(
            re.search(r"\b(19|20)\d{2}\b", lower)
        )
        and "paleobiology" not in lower
        and "fossil" not in lower,
        "mentions_trilobite": "trilobite" in lower,
        "mentions_tooth": "tooth" in lower or "teeth" in lower,
        "mentions_trace": "trace fossil" in lower or "ichnofossil" in lower,
    }
