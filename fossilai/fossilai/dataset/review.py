"""Review-queue export and verified-accept helpers (spreadsheet-first)."""

from __future__ import annotations

import shutil
from pathlib import Path
from typing import Any

import pandas as pd

from fossilai.dataset.paths import PACKAGE_ROOT, resolve_repo_path, to_repo_relative
from fossilai.labels import load_labels, validate_label_triplet

REVIEW_COLUMNS = [
    "image_id",
    "specimen_id",
    "source",
    "local_path",
    "open_image",
    "file_exists",
    "source_url",
    "license",
    "taxon",
    "suggested_status",
    "suggested_group",
    "suggested_morphology",
    "status",
    "group",
    "morphology",
    "verification",
    "completeness",
    "reviewer_notes",
]

VERIFIED_ACCEPT = {"expert"}


def build_review_frame(
    manifest: pd.DataFrame,
    *,
    root: Path | None = None,
    prefill: bool = False,
    absolute_paths: bool = True,
) -> pd.DataFrame:
    """Export a review queue with suggestions filled and verified columns blank.

    If prefill=True, copy suggested_* into status/group/morphology and set
    completeness=unknown, but leave verification blank (still requires expert).

    absolute_paths=True (default) writes full on-disk paths so Explorer/Excel
    can open them; also adds an Excel HYPERLINK formula in open_image.
    """
    base = root or PACKAGE_ROOT
    frame = manifest.copy()

    if "status" in frame.columns and "suggested_status" not in frame.columns:
        frame["suggested_status"] = frame["status"]
    if "group" in frame.columns and "suggested_group" not in frame.columns:
        frame["suggested_group"] = frame["group"]
    if "morphology" in frame.columns and "suggested_morphology" not in frame.columns:
        frame["suggested_morphology"] = frame["morphology"]

    for col in (
        "suggested_status",
        "suggested_group",
        "suggested_morphology",
        "reviewer_notes",
    ):
        if col not in frame.columns:
            frame[col] = ""

    # Paths + existence for spreadsheet review (absolute by default for Excel/Explorer)
    out_paths: list[str] = []
    open_links: list[str] = []
    exists_flags: list[str] = []
    for raw in frame.get("local_path", pd.Series([""] * len(frame))).astype(str):
        if not raw or raw.lower() in {"nan", "none"}:
            out_paths.append("")
            open_links.append("")
            exists_flags.append("no")
            continue
        resolved = resolve_repo_path(raw, base)
        exists = resolved.is_file()
        exists_flags.append("yes" if exists else "no")
        if absolute_paths:
            abs_path = str(resolved)
            out_paths.append(abs_path)
            # Excel formula — clickable when opened in Excel (enable links if prompted)
            open_links.append(
                f'=HYPERLINK("{resolved.as_uri()}","Open image")' if exists else ""
            )
        else:
            out_paths.append(to_repo_relative(resolved, base))
            open_links.append("")
    frame["local_path"] = out_paths
    frame["open_image"] = open_links
    frame["file_exists"] = exists_flags

    if prefill:
        frame["status"] = frame["suggested_status"].fillna("").astype(str)
        frame["group"] = frame["suggested_group"].fillna("").astype(str)
        frame["morphology"] = frame["suggested_morphology"].fillna("").astype(str)
        frame["completeness"] = "unknown"
    else:
        frame["status"] = ""
        frame["group"] = ""
        frame["morphology"] = ""
        frame["completeness"] = ""

    # Always require an explicit human verification mark
    frame["verification"] = ""
    frame["reviewer_notes"] = ""

    for col in REVIEW_COLUMNS:
        if col not in frame.columns:
            frame[col] = ""
    return frame[REVIEW_COLUMNS]


def write_review_csv(
    manifest: pd.DataFrame,
    path: Path,
    *,
    root: Path | None = None,
    prefill: bool = False,
    absolute_paths: bool = True,
) -> Path:
    path.parent.mkdir(parents=True, exist_ok=True)
    build_review_frame(
        manifest, root=root, prefill=prefill, absolute_paths=absolute_paths
    ).to_csv(path, index=False, na_rep="")
    return path


def _filled(value: Any) -> str:
    return str(value or "").strip()


def validate_review_row(row: dict[str, Any], labels: dict[str, Any] | None = None) -> list[str]:
    problems: list[str] = []
    status = _filled(row.get("status"))
    group = _filled(row.get("group"))
    morphology = _filled(row.get("morphology"))
    verification = _filled(row.get("verification"))
    completeness = _filled(row.get("completeness")) or "unknown"

    if not status:
        problems.append("missing status")
    if not verification:
        problems.append("missing verification")

    data = labels or load_labels()
    if status and status not in data["status"]:
        problems.append(f"unknown status: {status}")
    if verification and verification not in data["verification"]:
        problems.append(f"unknown verification: {verification}")
    if completeness not in (data.get("completeness") or ["complete", "fragment", "unknown"]):
        problems.append(f"unknown completeness: {completeness}")

    problems.extend(
        validate_label_triplet(
            status or None,
            group or None,
            morphology or None,
            labels=data,
        )
    )
    return problems


def apply_verified_reviews(
    review_frame: pd.DataFrame,
    *,
    raw_root: Path | None = None,
    verified_root: Path | None = None,
    accept: set[str] | None = None,
    copy_images: bool = True,
) -> dict[str, Any]:
    """
    Accept reviewed rows into data/verified/.

    Only rows with verification in `accept` (default: expert) are kept.
    Images are copied under verified_root/{specimen_id}/.
    """
    base = PACKAGE_ROOT
    raw_root = raw_root or (base / "data" / "raw")
    verified_root = verified_root or (base / "data" / "verified")
    accept = accept or VERIFIED_ACCEPT
    labels = load_labels()

    accepted_rows: list[dict[str, Any]] = []
    rejected: list[dict[str, Any]] = []

    for raw in review_frame.to_dict(orient="records"):
        verification = _filled(raw.get("verification")).lower()
        if verification not in accept:
            rejected.append(
                {
                    "image_id": raw.get("image_id"),
                    "reason": "verification_not_accepted",
                    "detail": verification or "blank",
                }
            )
            continue

        problems = validate_review_row(raw, labels)
        if problems:
            rejected.append(
                {
                    "image_id": raw.get("image_id"),
                    "reason": "validation_failed",
                    "detail": "; ".join(problems),
                }
            )
            continue

        src = resolve_repo_path(_filled(raw.get("local_path")), base)
        if not src.is_file():
            # Fallback: search under data/raw by image_id
            image_id = _filled(raw.get("image_id"))
            matches = list(raw_root.glob(f"**/{image_id}.*")) if image_id else []
            matches = [m for m in matches if m.suffix.lower() in {".jpg", ".jpeg", ".png", ".tif", ".tiff"}]
            if not matches:
                rejected.append(
                    {
                        "image_id": raw.get("image_id"),
                        "reason": "missing_image",
                        "detail": str(src),
                    }
                )
                continue
            src = matches[0]

        specimen_id = _filled(raw.get("specimen_id")) or "unknown"
        image_id = _filled(raw.get("image_id")) or src.stem
        dest_dir = verified_root / specimen_id
        dest_dir.mkdir(parents=True, exist_ok=True)
        dest = dest_dir / f"{image_id}{src.suffix.lower()}"
        if copy_images:
            shutil.copy2(src, dest)

        accepted_rows.append(
            {
                "image_id": image_id,
                "specimen_id": specimen_id,
                "source": _filled(raw.get("source")),
                "source_url": _filled(raw.get("source_url")),
                "media_url": "",
                "local_path": to_repo_relative(dest, base),
                "license": _filled(raw.get("license")),
                "attribution": "",
                "status": _filled(raw.get("status")),
                "group": _filled(raw.get("group")),
                "morphology": _filled(raw.get("morphology")),
                "taxon": _filled(raw.get("taxon")),
                "verification": verification,
                "completeness": _filled(raw.get("completeness")) or "unknown",
                "split": "",
                "query_name": "",
                "sha256": "",
                "reviewer_notes": _filled(raw.get("reviewer_notes")),
            }
        )

    return {
        "accepted": accepted_rows,
        "rejected": rejected,
        "verified_root": str(verified_root),
    }


def coverage_report(frame: pd.DataFrame) -> dict[str, Any]:
    """Coverage gates for the curated POC (plan Phase 2)."""
    n = len(frame)
    if n == 0:
        return {
            "n": 0,
            "groups_present": [],
            "missing_groups": ["vertebrate", "invertebrate", "plant", "trace", "other"],
            "control_fraction": 0.0,
            "control_ok": False,
            "groups_ok": False,
            "ready_for_training_gate": False,
        }

    groups = sorted({g for g in frame["group"].astype(str).str.strip() if g})
    required = {"vertebrate", "invertebrate", "plant", "trace", "other"}
    missing = sorted(required - set(groups))
    controls = frame["status"].astype(str).isin(["non_fossil", "uncertain"]).sum()
    control_fraction = float(controls) / float(n)
    groups_ok = len(missing) == 0
    control_ok = control_fraction >= 0.10
    return {
        "n": n,
        "groups_present": groups,
        "missing_groups": missing,
        "control_count": int(controls),
        "control_fraction": control_fraction,
        "control_ok": control_ok,
        "groups_ok": groups_ok,
        "ready_for_training_gate": groups_ok and control_ok and n >= 500,
        "notes": (
            "Training gate wants ≥500 expert images, all 5 groups, "
            "and ≥10% non_fossil+uncertain controls."
        ),
    }
