# Manifest schema (V1)

CSV columns written by acquisition / merge scripts:

| Column | Notes |
|--------|--------|
| `image_id` | Stable local id (`si_…`, `gbif_…`) |
| `specimen_id` | Museum / GBIF specimen key |
| `source` | `smithsonian` / `gbif` / … |
| `source_url` | Record page URL |
| `media_url` | Original media URL |
| `local_path` | Path under `data/raw/…` |
| `license` | Raw license string (must pass rights allowlist) |
| `attribution` | Human-readable credit |
| `section` | `fossil` / `rock` / `shark_tooth` / `footprint`, or blank for none of them |
| `subtype` | Depends on `section`, see `configs/labels.yaml`; blank for `fossil` |
| `status` | `fossil` / `non_fossil` / `uncertain` |
| `group` | `vertebrate` / `invertebrate` / `plant` / `trace` / `other` |
| `morphology` | See `configs/labels.yaml` |
| `taxon` | Optional free text |
| `verification` | `unverified` until review; `expert` for verified set |
| `completeness` | `complete` / `fragment` / `unknown` |
| `split` | `train` / `val` / `test` (specimen-level) |
| `query_name` | Acquisition query tag |
| `sha256` | Content hash of downloaded bytes |

Image binaries are gitignored; this schema and tiny fixtures may be committed.

## Review queue (`review_queue.csv`)

Extra columns: `file_exists`, `suggested_status`, `suggested_group`, `suggested_morphology`, `reviewer_notes`.

Verified columns (`section`, `subtype`, `status`, `group`, `morphology`, `verification`, `completeness`) start blank (or prefilled suggestions with `--prefill`). Only `verification=expert` rows are copied into `verified.csv` / `data/verified/` by `07_apply_verified.py`.
