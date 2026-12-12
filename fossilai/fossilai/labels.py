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
