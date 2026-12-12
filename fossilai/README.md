# FossilAI

Hierarchical fossil photo classification research stack for [Strata](../dino_app/). Sibling of `dino_app/` and `seed/`.

**Architecture (locked):** FossilAI owns coarse labels + abstention; Gemini owns genus candidates when FossilAI accepts the photo. See [`docs/fossilai-v1-plan.md`](../docs/fossilai-v1-plan.md).

## Setup

```powershell
cd fossilai
python -m venv .venv
.\.venv\Scripts\Activate.ps1
pip install -e ".[dev]"
copy .env.example .env
```

Put your Smithsonian Open Access key in `.env`:

```
SMITHSONIAN_API_KEY=your_api_data_gov_key
```

Register at [api.data.gov/signup](https://api.data.gov/signup/). Never commit `.env`.

## Phase 1 — acquisition

```powershell
# ~100 rights-checked Smithsonian images + raw manifest
python scripts/01_fetch_smithsonian_pilot.py --target 100

# Optional second source (no API key)
python scripts/02_fetch_gbif_pilot.py --target 100

# Unified raw manifest
python scripts/03_build_manifest.py
```

Outputs:

- Images: `data/raw/smithsonian/{specimen_id}/` (+ sidecar JSON)
- Skip log: `data/raw/smithsonian_skips.jsonl`
- Manifest: `data/manifests/smithsonian_pilot.csv` / `raw_unified.csv`

License gate accepts **CC0, public domain and CC BY** (credit is stored in `attribution`). The image itself must carry the license. NC, ND, SA and unlabelled images are skipped with reasons.

## Phase 2 — review → verified

```powershell
python scripts/04_review_export.py --prefill
# Assisted (needs GEMINI_API_KEY in fossilai/.env):
python scripts/09_assisted_review.py
# Spot-check only review_audit.csv, then:
# Only for review files made before sections existed:
python scripts/10_add_sections.py
python scripts/07_apply_verified.py --review data/manifests/review_queue_sections.csv
python scripts/08_specimen_split.py
```

See [`docs/review-protocol.md`](docs/review-protocol.md) and the short [`docs/label-cheatsheet.md`](docs/label-cheatsheet.md). Coverage gates write `reports/coverage_gate.json`.

## Tests

```powershell
pytest
```

## Layout

```
fossilai/
  configs/          labels, sources, experiment configs
  fossilai/         Python package (acquire / dataset / train)
  scripts/          numbered pilot + training entrypoints
  data/             gitignored binaries; schemas committed
  reports/          experiment writeups
```
