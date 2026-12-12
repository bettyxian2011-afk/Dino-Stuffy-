# FossilAI review protocol (Phase 2)

Spreadsheet-first review for the 500-image POC.

**Label cheat sheet (status / group / morphology):** [`label-cheatsheet.md`](label-cheatsheet.md)

## Workflow

```powershell
cd fossilai
.\.venv\Scripts\Activate.ps1

# After acquisition + merge
python scripts/03_build_manifest.py
python scripts/04_review_export.py --prefill

# Assisted review (Gemini vision + museum page + cheat-sheet rules)
# Requires GEMINI_API_KEY in fossilai/.env
python scripts/09_assisted_review.py
# Writes data/manifests/review_queue_assisted.csv (+ review_audit.csv)

# Human: only open data/manifests/review_audit.csv (conflicts / uncertain)
# Fix those rows in review_queue_assisted.csv, set verification=expert when accepted

# Review files made before sections existed: run scripts/10_add_sections.py first
python scripts/07_apply_verified.py --review data/manifests/review_queue_sections.csv

# When verified set is large enough:
python scripts/08_specimen_split.py
```

### Assisted review notes

- High-confidence rows are marked `verification=expert` (school-project policy B).
- Existing `expert` rows are skipped unless `--force`.
- Audit list: `data/manifests/review_audit.csv`
- Log (no secrets): `reports/assisted_review_log.jsonl`

## Columns to fill

| Column | Required | Notes |
|--------|----------|--------|
| `section` | when fossil or rock | `fossil` / `rock` / `shark_tooth` / `footprint`; blank for lookalikes |
| `subtype` | recommended | Rock type, shark type or track-maker group |
| `status` | yes | `fossil` / `non_fossil` / `uncertain` |
| `group` | when fossil | `vertebrate` / `invertebrate` / `plant` / `trace` / `other` |
| `morphology` | when group known | Must match group enums in `configs/labels.yaml` |
| `verification` | yes | Use **`expert`** for accepted training rows |
| `completeness` | recommended | `complete` / `fragment` / `unknown` |
| `reviewer_notes` | optional | Ambiguity, collage, wrong taxon, etc. |

`suggested_*` columns are acquisition hints only (query tags / metadata). Do not rubber-stamp them.

## Acceptance rules

- `07_apply_verified.py` copies only `verification=expert` into `data/verified/` by default.
- `source_metadata` and blanks are rejected (logged).
- Label triplet must pass enum checks (e.g. no `trilobite` under `vertebrate`).
- Missing image files are rejected (`file_exists` on export helps spot these).

## Coverage gates (before Experiment 001)

Printed by `07_apply_verified.py` → `reports/coverage_gate.json`:

Each section has its own gate, because each identifier is trained separately:

1. Images: fossil 200, rock 200, shark_tooth 200, footprint 150
2. Lookalikes (no section): at least 10% of the section target
3. Fossil only: all 5 groups represented

Current raw pool is ~200 CC0 images (100 SI + 100 GBIF). Grow acquisition + review until gates pass.

## How careful do labels need to be?

You do **not** need to be a paleontologist to do useful review. A solid high-school bar:

1. Open the photo + the museum/`source_url` page.
2. Confirm the image looks like the specimen described (not a random rock collage).
3. Keep/fix coarse labels (`status` / `group` / `morphology`) when the page + photo agree.
4. Use `uncertain` when you cannot tell; leave `verification` blank if you skip.
5. Reverse image search is optional backup — prefer the museum page over Google guesses.

Mark `verification=expert` when **you** checked photo vs labels. If you only trust the museum text without looking at the photo, leave verification blank (or ask to accept `source_metadata` later — not for training by default).

## Lessons from Phase 1 pilots

- Review export defaults to **absolute** `local_path` + Excel `open_image` links.
- GBIF rows often have empty suggested group/morphology — label during review.
- Many SI search hits index “Images” without downloadable media; skips are expected.
- Rate limits (429) can interrupt long SI pulls; resume is supported via sidecars.
