# Deep Time taxon database update guidelines

These guidelines turn the November 2026 scientific catalog audit into a repeatable update process for taxon facts, geological ranges, period membership, index-fossil labels, and images.

Related documents: [PBDB accuracy plan](./pbdb-accuracy-plan.md), [2026-11 scientific catalog audit](./scientific-catalog-audit-2026-11.md), and the pinned [ICS 2024-12 period fixture](../seed/fixtures/ics-periods-2024-12.json).

## 1. Source-of-truth rules

1. **Curated source:** maintain accepted scientific decisions in `seed/curated/taxa.json`. This is the editable, version-controlled source for taxon data.
2. **Generated catalog:** `dino_app/assets/data/taxa.json` is build output. Do not make a correction only there; the next build can erase it.
3. **Firestore:** treat Firestore as the live runtime copy. Compare it with the curated/generated candidate before a scoped sync. Do not use Firestore Console edits as the only copy of a scientific correction.
4. **Period table:** period boundaries come from the versioned ICS fixture. PBDB may help supply interval identifiers or colors, but it does not define accepted taxon ages or replace the chosen ICS version.
5. **One age system:** final `ageStartMa` and `ageEndMa` drive `periodIds` and the schedule fact for Deep Time, Identify, and Kids Mode. Never maintain a separate hand-edited period assignment or a second age range for another screen.
6. **Review states:** `reviewed: true` is a shared catalog lock, not the same thing as a person leaving a note in the review tab. User review notes live under that user’s review subcollection and do not by themselves approve canonical data.

## 2. Evidence standard

Keep evidence linked to each taxon using the existing `sources` array (`name`, `url`, `kind`, `note`). In each source note, say which claim the source supports: classification, age, occurrence/locality, diagnostic feature, size, or index-fossil use. Do not cite a general web page for a more precise statement than it actually makes.

For a new taxon or a material correction, aim for **two to four independent, reputable sources**, with each source serving a clear role:

- **Taxonomic identity:** a current systematic revision, relevant specialist treatise, or reputable taxonomic authority for that group. Cross-check the accepted name, rank, synonymy, and taxonomic concept. Use a marine register for marine names when appropriate; use fossil-specific literature and collections for extinct taxa. A general species aggregator is a discovery aid, not sufficient evidence for a disputed fossil genus.
- **Fossil occurrence:** the primary description or a museum collection record that identifies the specimen and provides its locality and formation/member. A PBDB occurrence can help locate the record, but inspect the original publication or collection data for important edges.
- **Rock age:** a peer-reviewed stratigraphic/date study, authoritative geological survey, or well-documented museum source that cites the unit’s age. The ICS chart defines period/stage boundaries; it does not establish the age of an individual fossil-bearing bed.
- **Educational facts or diagnostic tips:** a museum, university, or primary study that directly supports the feature being shown.

Sources are not independent just because they have different URLs. If several databases repeat one paper or an old occurrence record, count the original evidence once. Prefer a primary paper plus an independent institutional or stratigraphic cross-check. If reputable sources disagree, document the disagreement and keep the field provisional instead of averaging their endpoints.

### PBDB and Macrostrat use

- Use PBDB to discover occurrences, formation names, and leads for verification. Treat its genus first/last appearance and raw age envelope as provisional because names may include uncertain IDs, historical synonyms, old identifications, and broad interval bins.
- Inspect the underlying record’s accepted identification, rank, collection/catalog number, formation, interval, and reference. A `certain` occurrence filter helps triage but does not prove that the taxon identification or age is correct.
- Use Macrostrat as formation context only after confirming the named formation/member and its age in the relevant geological literature. Do not accept a fuzzy formation-name match as an occurrence age.
- Never let one unsupported PBDB or Macrostrat occurrence automatically extend a reviewed educational range. Record it as an envelope candidate and investigate it.

## 3. How to choose a geological range

Record time in Ma before present, with the **older (larger) number first**:

- `ageStartMa`: oldest accepted occurrence in the chosen taxonomic concept.
- `ageEndMa`: youngest accepted occurrence. For a living taxon, this is `0`, not the age of its youngest fossil.
- A range applies to the named taxon concept. Do not mix a genus range with one species’ range or combine a genus with historical synonyms that have since been reassigned.

For every proposed endpoint, keep an occurrence evidence row in the review notes or source note with:

1. accepted identification and rank (including `cf.`, `aff.`, indeterminate, or synonym status);
2. specimen/catalog number and institution, when available;
3. locality, formation/member/bed, and whether the specimen is in place or may be reworked;
4. fossil interval and the source for that interval’s absolute age;
5. age estimate and uncertainty as stated in the source;
6. the reason this occurrence is accepted or rejected as a range endpoint.

Do not silently turn a stage label into a precise age. Keep the paper’s uncertainty and the actual dated unit visible. If the source gives only “Late Jurassic,” do not invent a narrow decimal endpoint.

### Core and envelope

The current generator stores an `ageEnvelope` from the outer limits of dated PBDB/Macrostrat occurrences and an `ageCore` from its outlier-trimmed subset. These are algorithm outputs, not automatic scientific conclusions. Review the occurrences behind both edges, especially if:

- the envelope and core differ by more than 5 Ma;
- one occurrence or one formation sets an edge;
- a coarse stage bin expands an edge;
- the age crosses a major period boundary;
- the genus is extant or has a long range;
- a taxonomic revision may change which fossils belong to the genus.

For hand-reviewed records, keep the chosen final range and its source notes clear. Do not rewrite `ageCore` or `ageEnvelope` to make them look like the accepted range unless the field semantics and generator are deliberately changed together.

## 4. Period membership and schedule facts

- Recompute `periodIds` from the chosen final age range with `periodIdsFor`; do not set them by hand or infer them from a common name.
- Recompute the `schedule` fact with `syncScheduleFact`. Other independently supported facts can remain, but an old schedule value or label must not survive an age change.
- Check edge cases: exact period boundaries use the runtime’s strict-overlap rule; an extant record ends at 0 Ma; ages below 1 Ma need ka or decimal precision so they do not display as `0Ma`.
- Confirm the period label agrees with the displayed age and the pinned period table. If an age crosses a boundary, show both periods only when the evidence supports the crossing.
- Keep ICS pin versions explicit. Update the fixture only as a separate, reviewed timescale change; regenerate all dependent period IDs and facts after such a change.

## 5. Taxonomy, common names, and index-fossil claims

- Use one consistent, rank-aware taxonomy path. Each item should represent a taxonomic rank from the selected authority; do not put a group, ecological label, or outdated order into the same path without identifying its rank.
- Record a genus-level scientific name separately from common name, common group, family, and realm. Do not use a famous species’ common name for a broader genus. For example, *Otodus* is not synonymous with *Otodus megalodon*; use a broader name such as “megatooth sharks,” or add a separate species record.
- Keep **iconic** as an educational/editorial choice. Do not use it as a proxy for fossil age quality or index-fossil status.
- Label a taxon an **index fossil** only when the evidence supports a short-ranging, geographically useful fossil taxon used for correlation. Prefer the actual species and named biozone. State whether the claim is global, regional, or local.
- When a genus contains a zonal species, write “species-level index candidate” until that species is actually identified. Do not promote the entire genus to index-fossil status. This matters for ammonites, belemnites, and *Mucrospirifer*.
- A visually famous or common fossil such as *Elrathia*, *Glossopteris*, or a dinosaur can be iconic or an important regional marker without being a high-resolution index fossil.

## 6. Identification tips, facts, and images

- Ensure an identification tip describes the taxon’s own diagnostic morphology and does not borrow a feature from a related group. For example, a brachiopod tip must match that brachiopod’s shell, and a lycopsid tip should not describe seed-fern venation.
- State measurement scope (species, specimen, or typical estimate) and units. For strongly variable traits, label the fact as a range and cite its source.
- Keep geological times in `schedule` generated. For young dates, use a human-readable Ma/ka representation rather than rounding both ends to zero.
- Set `imageAsset` to an image of that taxon or an explicitly labeled comparison image. Check rights and attribution before adding images. A shared placeholder file must never imply that it depicts every taxon assigned to it.
- Leave `funFacts` empty rather than adding unsourced facts. For `kidSafe: true`, ensure the required facts are populated and age-appropriate under the existing app rules.

## 7. Review status and user review

Set canonical `reviewed: true` only after a human has checked the scientific fields and evidence for that exact catalog revision. At minimum, review:

- accepted scientific name, taxonomic rank/concept, family, taxonomy path, common name, and aliases;
- oldest and youngest occurrence evidence and how the final range was chosen;
- period IDs and schedule fact after normalization;
- every displayed fact, identification tip, index-fossil claim, and image assignment;
- source links and the claim each supports.

Record reviewer, review date, and a short decision note in the project’s approved review mechanism. A per-user review-tab note is feedback, not canonical approval. If any key claim is uncertain, leave `reviewed: false` and document what needs checking.

### Special handling for records already marked reviewed

Current `build.mjs` and `apply-catalog-ages.mjs` skip previously reviewed local records, and `upload.mjs` skips Firestore records already marked reviewed. This is intentional protection against accidental overwrite. **Do not clear the flag just to make a build or upload work.** A correction to a reviewed record must:

1. be made in the curated source with updated evidence;
2. be reviewed as a proposed revision against the currently deployed record;
3. use a future or explicitly approved allowlisted update process for that taxon and field set;
4. show the exact before/after diff and preserve fields not covered by the approved change;
5. be resynced and re-reviewed as a new revision.

The current full-catalog uploader is not that scoped migration mechanism. Until a scoped path exists, stop at the generated/local candidate and report that a reviewed Firestore record needs a controlled update path.

## 8. Safe update workflow

### Add or correct a taxon in source control

1. Check that the accepted taxon is not already present under a synonym or different ID.
2. Add/edit the taxon in `seed/curated/taxa.json`; attach sources with claim-specific notes. Add manual `ageStartMa`/`ageEndMa` only when supported and agreed. Keep uncertain fields visibly provisional.
3. Regenerate through the intended offline or build path. `apply-ages` changes local `taxa.json` only; `build` may contact PBDB/Macrostrat and changes generated assets. Neither should write Firestore.
4. Review the diff. Confirm only intended taxa changed, no hand-curated fields were lost, and `ageStartMa > ageEndMa >= 0`.
5. Verify `periodIds` and schedule fact are generated from the final range. Compare `ageEnvelope`, `ageCore`, formation evidence, and sources; explain each accepted or rejected outlier.
6. Review taxonomy, common name, facts, tips, index-fossil label, image path, extant handling, and display precision.
7. Run the relevant offline checks described below. Save the evidence and reviewer decision with the proposed change.
8. Only after a separate, explicit data-sync approval, compare the exact local candidate with Firestore and sync a deliberate allowlist. Do not run a full upload as a substitute for review.

### Correct an already deployed/reviewed taxon

Follow the special handling above. First prepare a source-controlled candidate and a before/after diff. Then use an approved, taxon-scoped migration that preserves unrelated fields. The current tooling intentionally skips these records; a full upload will not apply the correction.

## 9. Checks for every catalog change

Before calling a record ready, check:

- age endpoints are ordered, nonnegative, sourced, and consistent with extant status;
- source notes support the exact claims and identify unresolved taxonomic concepts;
- derived `periodIds` equal `periodIdsFor(final ageStartMa, final ageEndMa, periods)`;
- exactly the expected schedule fact is present and agrees with final ages and periods;
- no unsupported range crosses a period boundary;
- species-level index claims include species, biozone, and geographic scope;
- no generic image or unrelated diagnostic tip is presented as taxon-specific;
- generated file diff and Firestore candidate diff are limited to intended fields and documents.

Relevant offline seed commands (run from `seed/`):

```sh
npm run test-ages
npm run eval-ages
npm run apply-ages   # only when applying curated ages to the local generated catalog
```

These checks help catch internal mismatches; they do not replace source review. Run Flutter checks for affected parsers, repositories, timeline/profile display, or review behavior when app code or serialized fields change. Do not run a Firestore upload to test a local data change.

## 10. Audit log and unresolved evidence

For each update, preserve:

- catalog ID and accepted name/concept;
- fields changed and before/after values;
- source URLs and the precise claim each supports;
- accepted/rejected occurrence edges, with reason;
- final range, age source, and period IDs;
- reviewer, date, decision, and unresolved issues;
- generated JSON and Firestore diff/sync result, if a scoped sync is approved.

Use this log to keep future catalog growth traceable. Never convert “source missing,” “index-fossil candidate,” or “review requested” into a positive scientific claim without the evidence and human decision that support it.
