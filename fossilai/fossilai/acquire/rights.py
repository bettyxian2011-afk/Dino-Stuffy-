"""License allowlist and attribution helpers."""

from __future__ import annotations

import re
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


# NC / ND / SA variants are not accepted, so the match must be exactly "BY".
_CC_BY = re.compile(
    r"^(?:https?://(?:www\.)?creativecommons\.org/licenses/by/\d\.\d(?:/[a-z.]*)*"
    r"|cc[ _-]by(?:[ _-]\d[._]\d)?)$"
)


def requires_attribution(license_value: str | None) -> bool:
    """True for Creative Commons Attribution (BY) licenses."""
    return bool(_CC_BY.match(normalize_license(license_value)))


def is_reusable_license(
    license_value: str | None,
    rights_config: dict[str, Any] | None = None,
) -> RightsDecision:
    """Allow CC0 / public domain, and CC BY when the config opts in."""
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

    if cfg.get("allow_cc_by") and requires_attribution(raw):
        return RightsDecision(True, raw, "cc_by_with_credit")

    return RightsDecision(False, raw, "license_not_allowlisted")


def format_attribution(
    *,
    source: str,
    data_source: str | None = None,
    title: str | None = None,
    record_url: str | None = None,
    license_value: str | None = None,
) -> str:
    parts = [p for p in (source, data_source, title) if p]
    attr = " — ".join(parts) if parts else source
    if record_url:
        attr = f"{attr} ({record_url})"
    if requires_attribution(license_value):
        attr = f"{attr} [{license_value}]"
    return attr
