"""Load and validate hierarchical label enums from configs/labels.yaml."""

from __future__ import annotations

from pathlib import Path
from typing import Any

import yaml

PACKAGE_ROOT = Path(__file__).resolve().parents[1]
DEFAULT_LABELS_PATH = PACKAGE_ROOT / "configs" / "labels.yaml"


def load_labels(path: Path | None = None) -> dict[str, Any]:
    labels_path = path or DEFAULT_LABELS_PATH
    with labels_path.open(encoding="utf-8") as fh:
        data = yaml.safe_load(fh)
    if not isinstance(data, dict):
        raise ValueError(f"Invalid labels file: {labels_path}")
    return data


def all_morphology_labels(labels: dict[str, Any] | None = None) -> list[str]:
    data = labels or load_labels()
    morph = data.get("morphology") or {}
    out: list[str] = []
    for values in morph.values():
        out.extend(values)
    return out


def validate_label_triplet(
    status: str | None,
    group: str | None,
    morphology: str | None,
    labels: dict[str, Any] | None = None,
) -> list[str]:
    """Return a list of validation problems (empty means OK)."""
    data = labels or load_labels()
    problems: list[str] = []

    if status is not None and status not in data["status"]:
        problems.append(f"unknown status: {status}")

    if group is not None and group not in data["group"]:
        problems.append(f"unknown group: {group}")

    if morphology is not None:
        allowed = set(all_morphology_labels(data))
        if morphology not in allowed:
            problems.append(f"unknown morphology: {morphology}")
        elif group and group in (data.get("morphology") or {}):
            if morphology not in data["morphology"][group]:
                problems.append(
                    f"morphology {morphology!r} not valid for group {group!r}"
                )

    return problems


def shark_subtype_for_taxon(
    taxon: str | None, labels: dict[str, Any] | None = None
) -> str:
    """Return the shark_tooth subtype for a taxon name, or "" if not a known shark."""
    data = labels or load_labels()
    words = (taxon or "").strip().lower().split()
    if not words:
        return ""
    return (data.get("shark_genera") or {}).get(words[0], "")


def derive_section(
    status: str | None,
    group: str | None,
    morphology: str | None,
    taxon: str | None = None,
    labels: dict[str, Any] | None = None,
) -> tuple[str, str]:
    """Return (section, subtype) implied by the V1 labels.

    Rock is never implied: non_fossil also covers modern shells and plants, so
    a reviewer has to say that something is rock.
    """
    if status != "fossil":
        return "", ""
    if group == "trace" and morphology == "track":
        return "footprint", ""
    if group == "vertebrate" and morphology == "tooth":
        shark = shark_subtype_for_taxon(taxon, labels)
        if shark:
            return "shark_tooth", shark
    return "fossil", ""


def validate_section(
    section: str | None,
    subtype: str | None,
    status: str | None,
    group: str | None,
    morphology: str | None,
    labels: dict[str, Any] | None = None,
) -> list[str]:
    """Check section and subtype against each other and the V1 labels."""
    data = labels or load_labels()
    problems: list[str] = []
    section = section or ""
    subtype = subtype or ""

    if section and section not in data["section"]:
        return [f"unknown section: {section}"]

    allowed = (data.get("subtype") or {}).get(section) or []
    if subtype and subtype not in allowed:
        problems.append(f"subtype {subtype!r} not valid for section {section!r}")

    if status == "fossil" and not section:
        problems.append("fossil needs a section")
    if section == "rock" and status != "non_fossil":
        problems.append("section 'rock' needs status non_fossil")
    if section in {"fossil", "shark_tooth", "footprint"} and status != "fossil":
        problems.append(f"section {section!r} needs status fossil")
    if section == "shark_tooth" and (group, morphology) != ("vertebrate", "tooth"):
        problems.append("section 'shark_tooth' needs vertebrate / tooth")
    is_track = (group, morphology) == ("trace", "track")
    if section == "footprint" and not is_track:
        problems.append("section 'footprint' needs trace / track")
    if section == "fossil" and is_track:
        problems.append("trace / track belongs in section 'footprint'")
    return problems
