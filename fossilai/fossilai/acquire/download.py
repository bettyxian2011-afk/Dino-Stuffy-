"""HTTP download helpers with sidecar provenance."""

from __future__ import annotations

import hashlib
import json
import time
from pathlib import Path
from typing import Any

import requests

DEFAULT_TIMEOUT = 60
DEFAULT_USER_AGENT = "FossilAI/0.1 (+https://github.com; research acquisition)"


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def download_file(
    url: str,
    dest: Path,
    *,
    session: requests.Session | None = None,
    timeout: int = DEFAULT_TIMEOUT,
    headers: dict[str, str] | None = None,
) -> dict[str, Any]:
    """Download url to dest. Returns metadata including sha256 and bytes."""
    sess = session or requests.Session()
    req_headers = {"User-Agent": DEFAULT_USER_AGENT}
    if headers:
        req_headers.update(headers)

    dest.parent.mkdir(parents=True, exist_ok=True)
    response = sess.get(url, timeout=timeout, headers=req_headers, stream=True)
    response.raise_for_status()

    chunks: list[bytes] = []
    for chunk in response.iter_content(chunk_size=1024 * 64):
        if chunk:
            chunks.append(chunk)
    data = b"".join(chunks)
    dest.write_bytes(data)

    return {
        "url": url,
        "path": str(dest),
        "bytes": len(data),
        "sha256": sha256_bytes(data),
        "content_type": response.headers.get("Content-Type"),
        "downloaded_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
    }


def write_sidecar_json(path: Path, payload: dict[str, Any]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(payload, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
