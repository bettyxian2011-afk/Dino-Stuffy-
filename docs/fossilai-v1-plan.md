# FossilAI Version 1

Research stack for hierarchical fossil photo classification, integrated into Strata Identify as a **Gemini-conditioning and rejection layer** (not a Gemini replacement).

Branch: **`feat/FossilAI`** (keep Gemini Identify on `main` usable).

## Architecture

```
User photo → FossilAI (status / group / morphology + confidence)
  ├─ reject / non_fossil / uncertain → existing rock / uncertain UI
  └─ accept fossil → Gemini with morphology/group conditioning → PBDB + catalog → IdResult
```

FossilAI V1 does **not** claim genus. Gemini + catalog remain the genus path.

## Label taxonomy

Three independent axes (see `fossilai/configs/labels.yaml`):

| Level | Labels |
|-------|--------|
| Status | `fossil`, `non_fossil`, `uncertain` |
| Group | `vertebrate`, `invertebrate`, `plant`, `trace`, `other` |
| Morphology | per-group enums (trilobite, tooth, leaf_frond, …) |

Plus optional `taxon` (free text) and `verification` (`expert` / `source_metadata` / `unverified`).

## Phases

| Phase | Goal |
|-------|------|
| **0** | Prerequisites: API key, Python package, label enums |
| **1** | Rights-aware Smithsonian + GBIF acquisition → provenance manifest |
| **2** | Curate 500-image expert-reviewed POC |
| **3** | Experiment 001: flat vs hierarchical DINOv2 (macro F1 + rejection) |
| **4** | Experiment 002: fragment robustness (after 001) |
| **5** | Hybrid Flutter IdentifyRepository + feature flag |

## Phase 1 status

Implemented under `fossilai/`:

- Smithsonian search → content → CC0 gate → download + sidecar + CSV manifest (~100)
- GBIF FOSSIL_SPECIMEN + StillImage pilot with same rights filter (~100)
- Unified manifest merge (`raw_unified.csv`, 200 rows, relative paths)
- Resume + soft 429 handling + list-shaped `metadata_usage` parse fixes
- MorphoSource / PBDB stubs (metadata / context only — no training images)

## Phase 2 status

- Review export (`04_review_export.py`) with `file_exists` + suggested labels
- Expert accept → `data/verified/` (`07_apply_verified.py`) + coverage gates
- Specimen-level split script (`08_specimen_split.py`)
- Protocol: `fossilai/docs/review-protocol.md`
- Human expert labeling still required to grow toward 500 + controls

## Related Strata Identify docs

- [Iteration 7 Identify roadmap](iteration-7-identify-roadmap.md)
- [App development plan](app-development-plan.md)
- Flutter Identify swap point: `dino_app/lib/data/repositories/identify_repository.dart`

## Out of scope for V1

- Species-level recognition as primary target
- Training on MorphoSource/PBDB without per-record rights
- Replacing Gemini genus candidates before rejection/calibration is validated
- Committing image binaries or API keys
