"""License allowlist and attribution helpers."""

from __future__ import annotations

from dataclasses import dataclass
from pathlib import Path
from typing import Any

import yaml

PACKAGE_ROOT = Path(__file__).resolve().parents[2]
DEFAULT_SOURCES_PATH = PACKAGE_ROOT / "configs" / "sources.yaml"


@dataclass(frozen=True)
class RightsDecision:
    allowed: bool
    license: str
    reason: str


def load_rights_config(path: Path | None = None) -> dict[str, Any]:
    sources_path = path or DEFAULT_SOURCES_PATH
    with sources_path.open(encoding="utf-8") as fh:
        data = yaml.safe_load(fh) or {}
    return data.get("rights") or {}


def normalize_license(value: str | None) -> str:
    if not value:
        return ""
    return " ".join(str(value).strip().lower().split())


def is_reusable_license(
    license_value: str | None,
    rights_config: dict[str, Any] | None = None,
) -> RightsDecision:
    """Allow only clearly reusable licenses (prefer CC0 / public domain)."""
    cfg = rights_config if rights_config is not None else load_rights_config()
    raw = (license_value or "").strip()
    if not raw:
        return RightsDecision(False, raw, "missing_license")

    normalized = normalize_license(raw)
    allowlist = [normalize_license(x) for x in (cfg.get("allowlist") or [])]
    if normalized in allowlist:
        return RightsDecision(True, raw, "allowlist_exact")

    tokens = [normalize_license(t) for t in (cfg.get("allow_tokens") or [])]
    for token in tokens:
        if token and token in normalized:
            return RightsDecision(True, raw, f"allow_token:{token}")

    return RightsDecision(False, raw, "license_not_allowlisted")


def format_attribution(
    *,
    source: str,
    data_source: str | None = None,
    title: str | None = None,
    record_url: str | None = None,
) -> str:
    parts = [p for p in (source, data_source, title) if p]
    attr = " — ".join(parts) if parts else source
    if record_url:
        attr = f"{attr} ({record_url})"
    return attr
