"""MorphoSource metadata client — reference retrieval only (no bulk training)."""

from __future__ import annotations

# Intentionally minimal in Phase 1. MorphoSource collections need per-collection
# rights review before any image is used for training.


def status_note() -> str:
    return (
        "MorphoSource: metadata / permitted 2D views only for later reference "
        "retrieval. Do not bulk-train until rights are verified per collection."
    )
