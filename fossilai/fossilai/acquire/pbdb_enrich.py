"""PBDB enrichment helpers — taxonomy/geology context only, never training labels."""

from __future__ import annotations

# Phase 1: stub. Reuse patterns from seed/ and dino_app taxon_repository later.
# PBDB occurrence rows must never be treated as labeled photos.


def status_note() -> str:
    return (
        "PBDB enrich is context-only (taxonomy/geology). "
        "Do not use PBDB occurrence rows as labeled training images."
    )
