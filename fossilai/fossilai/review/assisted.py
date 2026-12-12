"""Batch orchestrator for assisted review."""

from __future__ import annotations

import json
import time
from pathlib import Path
from typing import Any

import pandas as pd
import requests
from tqdm import tqdm

from fossilai.dataset.paths import resolve_repo_path
from fossilai.review.context import build_context
from fossilai.review.gemini_labeler import GeminiLabeler
from fossilai.review.rules import apply_rules

AUDIT_COLUMNS = [
    "image_id",
    "specimen_id",
    "source_url",
    "local_path",
    "section",
    "subtype",
    "status",
    "group",
    "morphology",
    "completeness",
    "audit_reasons",
    "reviewer_notes",
]


def _filled(value: Any) -> str:
    return str(value or "").strip()


def review_one_row(
    row: dict[str, Any],
    *,
    labeler: GeminiLabeler,
    session: requests.Session,
    root: Path,
    pause_seconds: float = 0.35,
) -> tuple[dict[str, Any], dict[str, Any] | None, dict[str, Any]]:
    """
    Returns (updated_row, audit_row_or_None, log_record).
    """
    updated = dict(row)
    image_id = _filled(row.get("image_id"))
    local_path = resolve_repo_path(_filled(row.get("local_path")), root)
    source_url = _filled(row.get("source_url"))

    if not local_path.is_file():
        updated["verification"] = ""
        updated["reviewer_notes"] = "assisted:missing_image"
        audit = {
            "image_id": image_id,
            "specimen_id": _filled(row.get("specimen_id")),
            "source_url": source_url,
            "local_path": str(local_path),
            "status": _filled(row.get("status")),
            "group": _filled(row.get("group")),
            "morphology": _filled(row.get("morphology")),
            "completeness": _filled(row.get("completeness")),
            "audit_reasons": "missing_image",
            "reviewer_notes": updated["reviewer_notes"],
        }
        log = {"image_id": image_id, "error": "missing_image"}
        return updated, audit, log

    page = build_context(row, root=root, session=session)
    try:
        proposal = labeler.label_image(
            local_path,
            page_text=page.text,
            taxon=_filled(row.get("taxon")),
            suggested_status=_filled(row.get("suggested_status")),
            suggested_group=_filled(row.get("suggested_group")),
            suggested_morphology=_filled(row.get("suggested_morphology")),
        )
    except Exception as exc:  # noqa: BLE001 — capture and audit
        updated["verification"] = ""
        updated["status"] = "uncertain"
        updated["reviewer_notes"] = f"assisted:gemini_error:{exc}"
        audit = {
            "image_id": image_id,
            "specimen_id": _filled(row.get("specimen_id")),
            "source_url": source_url,
            "local_path": str(local_path),
            "status": "uncertain",
            "group": "",
            "morphology": "",
            "completeness": "unknown",
            "audit_reasons": f"gemini_error:{exc}",
            "reviewer_notes": updated["reviewer_notes"],
        }
        log = {"image_id": image_id, "error": str(exc)}
        if pause_seconds:
            time.sleep(pause_seconds)
        return updated, audit, log

    result = apply_rules(proposal, page_text=page.text, page_ok=page.ok)
    p = result.proposal
    updated["section"] = p.section
    updated["subtype"] = p.subtype
    updated["status"] = p.status
    updated["group"] = p.group
    updated["morphology"] = p.morphology
    updated["completeness"] = p.completeness or "unknown"
    if p.taxon:
        updated["taxon"] = p.taxon
    updated["reviewer_notes"] = result.notes

    audit_row = None
    if result.audit:
        updated["verification"] = ""
        audit_row = {
            "image_id": image_id,
            "specimen_id": _filled(row.get("specimen_id")),
            "source_url": source_url,
            "local_path": str(local_path),
            "section": p.section,
            "subtype": p.subtype,
            "status": p.status,
            "group": p.group,
            "morphology": p.morphology,
            "completeness": p.completeness,
            "audit_reasons": ",".join(result.audit_reasons),
            "reviewer_notes": result.notes,
        }
    else:
        updated["verification"] = "expert"

    log = {
        "image_id": image_id,
        "page_ok": page.ok,
        "confidence": p.confidence,
        "audit": result.audit,
        "audit_reasons": result.audit_reasons,
        "section": p.section,
        "subtype": p.subtype,
        "status": p.status,
        "group": p.group,
        "morphology": p.morphology,
        "rationale": p.rationale[:300],
    }
    if pause_seconds:
        time.sleep(pause_seconds)
    return updated, audit_row, log


def run_assisted_review(
    frame: pd.DataFrame,
    *,
    labeler: GeminiLabeler,
    root: Path,
    force: bool = False,
    limit: int | None = None,
    pause_seconds: float = 0.35,
    checkpoint_every: int = 10,
    checkpoint_path: Path | None = None,
) -> tuple[pd.DataFrame, pd.DataFrame, list[dict[str, Any]]]:
    """
    Process review queue rows. Skips verification=expert unless force=True.
    Optionally writes checkpoint_path after every checkpoint_every updates.
    """
    rows = frame.to_dict(orient="records")
    audits: list[dict[str, Any]] = []
    logs: list[dict[str, Any]] = []
    session = requests.Session()

    pending_idx = []
    for i, row in enumerate(rows):
        if not force and _filled(row.get("verification")).lower() == "expert":
            continue
        pending_idx.append(i)
    if limit is not None:
        pending_idx = pending_idx[:limit]

    processed = 0
    for i in tqdm(pending_idx, desc="assisted-review"):
        updated, audit, log = review_one_row(
            rows[i],
            labeler=labeler,
            session=session,
            root=root,
            pause_seconds=pause_seconds,
        )
        rows[i] = updated
        logs.append(log)
        if audit:
            audits.append(audit)
        processed += 1
        if checkpoint_path and processed % checkpoint_every == 0:
            pd.DataFrame(rows).to_csv(checkpoint_path, index=False, na_rep="")

    out = pd.DataFrame(rows)
    audit_frame = pd.DataFrame(audits, columns=AUDIT_COLUMNS) if audits else pd.DataFrame(
        columns=AUDIT_COLUMNS
    )
    return out, audit_frame, logs


def write_jsonl(records: list[dict[str, Any]], path: Path) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w", encoding="utf-8") as fh:
        for rec in records:
            fh.write(json.dumps(rec, ensure_ascii=False) + "\n")
