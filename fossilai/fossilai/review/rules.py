"""Deterministic double-checks for assisted review labels."""

from __future__ import annotations

from dataclasses import dataclass, field
from typing import Any

from fossilai.labels import (
    derive_section,
    load_labels,
    validate_label_triplet,
    validate_section,
)
from fossilai.review.page_fetch import page_signal_summary


@dataclass
class LabelProposal:
    section: str = ""
    subtype: str = ""
    status: str = ""
    group: str = ""
    morphology: str = ""
    completeness: str = "unknown"
    taxon: str = ""
    confidence: str = "low"  # high | low
    rationale: str = ""
    conflicts: list[str] = field(default_factory=list)


@dataclass
class RuleResult:
    proposal: LabelProposal
    audit: bool
    audit_reasons: list[str] = field(default_factory=list)
    notes: str = ""


def _norm(value: Any) -> str:
    return str(value or "").strip()


def _blank_for_status(proposal: LabelProposal) -> None:
    if proposal.status == "non_fossil":
        proposal.group = ""
        proposal.morphology = ""
    if proposal.group == "other":
        proposal.morphology = ""


def _apply_section(p: LabelProposal, labels: dict[str, Any]) -> None:
    """Make section and subtype agree with the other labels.

    Anything the rules cannot settle is recorded as a conflict, which sends the
    row to a person.
    """
    if p.status == "uncertain":
        p.section = p.subtype = ""
        return
    if p.status == "non_fossil":
        if p.section != "rock":
            p.section = p.subtype = ""
    elif p.status == "fossil":
        derived, subtype = derive_section(
            p.status, p.group, p.morphology, p.taxon, labels
        )
        if derived == "fossil" and p.section == "shark_tooth":
            # The model sees a shark tooth but the taxon is not a known shark.
            p.conflicts.append("shark_tooth_taxon_unconfirmed")
        elif derived == "shark_tooth" and p.section == "fossil":
            # A known shark, but maybe a jaw rather than one loose tooth.
            p.conflicts.append("shark_taxon_vs_fossil_section")
        else:
            p.section = derived
        if p.section == "shark_tooth" and subtype:
            p.subtype = subtype
        if p.section == "fossil":
            p.subtype = ""

    problems = validate_section(
        p.section, p.subtype, p.status, p.group, p.morphology, labels
    )
    if any(x.startswith("subtype") for x in problems):
        p.subtype = ""
    p.conflicts.extend(problems)


def apply_rules(
    proposal: LabelProposal,
    *,
    page_text: str = "",
    page_ok: bool = True,
) -> RuleResult:
    """Validate/fix a model proposal; decide if human audit is required."""
    labels = load_labels()
    audit_reasons: list[str] = []
    p = LabelProposal(
        section=_norm(proposal.section).lower(),
        subtype=_norm(proposal.subtype).lower(),
        status=_norm(proposal.status).lower(),
        group=_norm(proposal.group).lower(),
        morphology=_norm(proposal.morphology).lower(),
        completeness=_norm(proposal.completeness).lower() or "unknown",
        taxon=_norm(proposal.taxon),
        confidence=_norm(proposal.confidence).lower() or "low",
        rationale=_norm(proposal.rationale),
        conflicts=list(proposal.conflicts or []),
    )

    signals = page_signal_summary(page_text)

    # --- Session heuristics (override model when page is clear) ---
    if signals["mentions_herbarium"] and not signals["mentions_fossil"]:
        if p.status != "non_fossil":
            p.conflicts.append("herbarium_page_vs_fossil_label")
        p.status = "non_fossil"
        p.group = ""
        p.morphology = ""

    if "petrified forest" in (page_text or "").lower() and signals["mentions_herbarium"]:
        p.status = "non_fossil"
        p.group = ""
        p.morphology = ""

    if signals["mentions_seed_fern"] and p.morphology == "reproductive_structure":
        p.morphology = "leaf_frond"
        p.group = "plant"
        if p.status != "non_fossil":
            p.status = "fossil"
        p.conflicts.append("seed_fern_not_reproductive_structure")
        audit_reasons.append("seed_fern_name_trap")

    if signals["mentions_leaf"] and p.status == "fossil":
        if p.group in {"", "other"}:
            p.group = "plant"
        if p.morphology in {"", "wood", "reproductive_structure"}:
            if p.morphology == "wood":
                p.conflicts.append("leaf_page_vs_wood_morphology")
                audit_reasons.append("leaf_vs_wood_conflict")
            p.morphology = "leaf_frond"

    _blank_for_status(p)

    if p.completeness not in (labels.get("completeness") or []):
        p.completeness = "unknown"

    if p.confidence not in {"high", "low"}:
        p.confidence = "low"
        audit_reasons.append("bad_confidence_value")

    problems = validate_label_triplet(
        p.status or None, p.group or None, p.morphology or None, labels
    )
    if problems:
        audit_reasons.extend(problems)
        if any("not valid for group" in x for x in problems):
            p.morphology = ""
            audit_reasons.append("cleared_invalid_morphology")
        if p.status and p.status not in labels["status"]:
            p.status = "uncertain"
            audit_reasons.append("unknown_status_forced_uncertain")
        if p.group and p.group not in labels["group"]:
            p.group = ""
            p.morphology = ""
            audit_reasons.append("unknown_group_cleared")

    problems2 = validate_label_triplet(
        p.status or None, p.group or None, p.morphology or None, labels
    )
    if problems2:
        audit_reasons.extend(problems2)
        p.confidence = "low"

    _apply_section(p, labels)

    if p.status == "uncertain":
        audit_reasons.append("status_uncertain")

    if not page_ok:
        audit_reasons.append("page_fetch_failed")
        # Do not force low confidence if the model was already high — sidecar/API
        # context may still be enough for school-project policy B.

    if p.confidence == "low":
        audit_reasons.append("low_confidence")

    # Soft conflicts about wrong suggestions on clear herbarium non-fossils are expected
    if p.status == "non_fossil" and signals["mentions_herbarium"] and p.confidence == "high":
        p.conflicts = [
            c
            for c in p.conflicts
            if "suggested" not in c.lower() and "locality" not in c.lower()
        ]

    for c in p.conflicts:
        tag = f"conflict:{c}"
        if tag not in audit_reasons:
            audit_reasons.append(tag)

    # seed fern / leaf-wood traps always audit
    force_audit_tags = {
        "seed_fern_name_trap",
        "leaf_vs_wood_conflict",
        "status_uncertain",
        "low_confidence",
        "bad_confidence_value",
    }
    audit = False
    if p.confidence != "high" or p.status == "uncertain":
        audit = True
    if any(a.startswith("conflict:") for a in audit_reasons):
        audit = True
    if any(a in force_audit_tags for a in audit_reasons):
        audit = True
    if problems2:
        audit = True
    if p.status not in {"fossil", "non_fossil"}:
        audit = True
    # Missing page context only forces audit when confidence is not high
    if (not page_ok) and p.confidence != "high":
        audit = True

    # Clean high-confidence fossil/non_fossil with no conflicts → no audit
    if (
        p.confidence == "high"
        and p.status in {"fossil", "non_fossil"}
        and not problems2
        and not p.conflicts
        and "seed_fern_name_trap" not in audit_reasons
        and "leaf_vs_wood_conflict" not in audit_reasons
    ):
        audit = False
        audit_reasons = []

    _blank_for_status(p)

    notes_parts = ["assisted:gemini+page"]
    if p.rationale:
        notes_parts.append(p.rationale[:240])
    if audit and audit_reasons:
        notes_parts.append("audit:" + ",".join(audit_reasons[:8]))

    return RuleResult(
        proposal=p,
        audit=audit,
        audit_reasons=audit_reasons if audit else [],
        notes="; ".join(notes_parts),
    )


def parse_model_json(data: dict[str, Any]) -> LabelProposal:
    conflicts = data.get("conflicts") or []
    if isinstance(conflicts, str):
        conflicts = [conflicts]
    return LabelProposal(
        section=_norm(data.get("section")),
        subtype=_norm(data.get("subtype")),
        status=_norm(data.get("status")),
        group=_norm(data.get("group")),
        morphology=_norm(data.get("morphology")),
        completeness=_norm(data.get("completeness")) or "unknown",
        taxon=_norm(data.get("taxon")),
        confidence=_norm(data.get("confidence")) or "low",
        rationale=_norm(data.get("rationale")),
        conflicts=[str(c) for c in conflicts],
    )
