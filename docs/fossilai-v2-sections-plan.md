# FossilAI V2: four-section classification

**Status:** proposed 2026-12-12, waiting for approval. Nothing here is implemented.
**Branch:** `feat/FossilAI`
**Builds on:** [FossilAI V1](fossilai-v1-plan.md)

**Goal:** sort every Identify photo into one of four sections (**fossil**, **rock**, **shark tooth**, **footprint**), then give a section-specific answer, or say "not sure".

## 1. Where V1 really stands

Checked against the code and data files on 2026-12-12. The 17 existing tests pass.

### FossilAI V1 plan

| Step | Plan said | Found |
|---|---|---|
| Scaffold, labels, docs | completed | **Done** |
| Smithsonian pilot | in progress | **Done**: 100 CC0 images |
| GBIF pilot | completed | **Done**: 100 CC0 images, merged into a 200-row manifest |
| 500-image reviewed set | in progress | **Partly done**: 200 of 500 collected; 165 accepted in the assisted file; **0 in `verified.csv`** because script 07 has not been run on it |
| Specimen-level split | not listed | **Script written**, never run on real data |
| Experiment 001 | pending | **Not started**: scripts 05 and 06 and `fossilai/train/` are placeholders; PyTorch is not installed |
| App integration | pending | **Not started**: nothing in `dino_app/lib` refers to FossilAI |

### Assisted Review Agent plan

All five steps are done. The run covered 200 rows: 165 marked `expert`, **35 still waiting in `review_audit.csv`**.

### Problems to fix before adding sections

1. **FossilAI has no rock images.** The six `non_fossil` rows are two pressed plants and four modern brachiopods. Rock works in the *app* today because Gemini picks from nine rock types (`rock_lithology.dart`). It has no training data behind it.
2. **The accepted rows are unbalanced:** 85 plant, 42 invertebrate, 35 vertebrate, 1 trace, 2 non-fossil. Controls are 1.2% against a 10% gate, and the `other` group is empty.
3. **There is almost nothing for the new sections:** no footprints, and nine `tooth` rows of which only one (*Lamna*) is recorded as a shark tooth.
4. **`expert` mostly means "Gemini agreed".** Only five accepted rows were marked by a person first. That is fine for training under policy B, but a test set labelled by Gemini cannot fairly score a model we want to compare with Gemini.
5. **Licence gap in `acquire/gbif.py`.** When an image has no licence of its own, the code uses the record's licence, which covers the data and not necessarily the photo. In a 600-record shark sample, 129 of 1,056 images had no licence.
6. **None of this is committed.** All of `fossilai/` exists only on one computer.

## 2. What the new sources give us

### Shark teeth

| Source | Contents | Can we use it? |
|---|---|---|
| [SharkAI curriculum](https://education.ufl.edu/sharkai/curriculum/), [Module 3](https://education.ufl.edu/sharkai/curriculum/module-3/) | Public Drive folder with about **1,250 cropped photos** in five classes | **Best starting set, but no image licence found.** Ask UF first |
| [Dryad zpc866tpq](https://datadryad.org/dataset/doi:10.5061/dryad.zpc866tpq) | 1 MB of PDFs, result CSVs and R code, CC0. **No images** | Benchmark and method only |
| [Zenodo record](https://zenodo.org/records/18420781) linked from Dryad | The study's image set (3,150 photos, six classes) | **No: embargoed until 2028-06-12**, unless the authors grant access |
| GBIF | 10,312 fossil shark and ray records with images | Yes, image by image. In the sample, 23% of images were CC0 and 17% CC BY |
| Smithsonian | 79 *Otodus* / *Carcharocles* / megalodon records | Yes, where the image is CC0 |

SharkAI Drive counts, from the folder listing:

| Class | Calvert Marine Museum | Florida Museum | myFOSSIL | Total |
|---|---|---|---|---|
| Megatooth (*Otodus megalodon*) | 59 | 87 | 18 | 164 |
| Snaggletooth (*Hemipristis serra*) | 167 | 36 | 52 | 255 |
| Gray shark (*Carcharhinus*) | 122 | 32 | 91 | 245 |
| Sand tiger (*Carcharias*) | 294 | 10 | 15 | 319 |
| Eagle ray (Myliobatiformes) | 200 | 65 | 2 | 267 |

These are photo counts. Many teeth appear two or three times (front, back, side), so the number of separate teeth is lower. Splits must be made by specimen.

The [published study](https://doi.org/10.1017/pab.2025.10084) used *O. megalodon*, *Carcharodon carcharias*, *C. hastalis*, *Galeocerdo cuvier*, *H. serra* and *Carcharhinus*. It reports 93.4% mean accuracy with 50 teeth per class and about 99% with 200 to 500. Its photos were taken under controlled lighting, so **expect lower accuracy on phone photos**. Great white teeth reportedly caused most of its mistakes. Its [code](https://github.com/brberis/djtensor) is CC BY-NC 4.0.

### Footprints

The [PNAS paper](https://www.pnas.org/doi/10.1073/pnas.2527222122) (Hartmann et al. 2026, CC BY 4.0) is the DinoTracker study. Its [data and app](https://github.com/gregh83/DinoTracker) are on GitHub.

- **The data is outlines, not photos:** black-and-white 100×100 silhouettes. A model trained on them cannot read a phone photo. The authors' own app asks the user to trace the track.
- The track table lists 1,974 entries; the image file holds 1,949.
- Labels: Theropoda 978, Ornithopoda 662, extant bird 117, fossil bird 98, Stegosauria 51, Sauropoda 23, Ankylosauria 20, and 25 bird-like, unresolved or unlabelled.
- The network learned without labels. Agreement with experts was 80 to 93%.
- **Licence:** the repository is GPL-3.0 and gives no separate terms for the data. Using its code or weights inside Strata could bring GPL duties, so we write our own code and ask the authors about the data.

Photos for recognising that something *is* a footprint come from museums instead. GBIF has 231 image records matching "footprint" (208 of 285 images CC0) and 156 for *Grallator* (183 of 185 images CC0). These overlap, and most are from Yale, so variety is a risk.

### Rock

Smithsonian Mineral Sciences has about 1,038 records matching our rock types. In a 20-record sample only 12 images were downloadable and CC0, so a pilot must confirm the real yield. Our own photos of local rocks are the best supplement, because they look like what users will send.

## 3. Design

```
Photo
  └─ Section model: fossil | rock | shark_tooth | footprint   (or "not sure")
        ├─ fossil       → V1 group + morphology → Gemini genus → PBDB
        ├─ rock         → nine existing rock types (Gemini for now)
        ├─ shark_tooth  → shark-tooth type → catalog / PBDB facts
        └─ footprint    → user traces outline → track-maker group
```

One section model runs first. Fossil, shark tooth and footprint then have their own small model. All photo models share one frozen DINOv2 backbone, so adding a section later does not mean retraining the rest.

### Labels

Add `section` and `subtype` columns. Existing `status`, `group` and `morphology` labels stay valid.

| `section` | Existing labels that go with it | `subtype` |
|---|---|---|
| `fossil` | status `fossil`, any group | blank (use group and morphology) |
| `rock` | status `non_fossil` | conglomerate, sandstone, limestone, shale, basalt, granite, chert, concrete, other_rock |
| `shark_tooth` | vertebrate / tooth | megatooth, snaggletooth, gray_shark, sand_tiger, other_shark |
| `footprint` | trace / track | theropod, ornithopod, bird, quadruped, other_track |
| blank | status `non_fossil` or `uncertain` | blank |

Shark teeth and footprints are also fossils, so the rules must be fixed:

- **The specific section wins.** A shark tooth is `shark_tooth`, never `fossil`.
- **Other teeth stay in `fossil`,** including eagle ray plates, *Smilodon* and mosasaur. They are the lookalikes that teach the model the boundary.
- **Burrows and trails stay in `fossil`.** Only footprints and trackways go to `footprint`.
- **Pressed plants, modern shells and tools have no section.** They are used to teach "not sure", not labelled as rock.
- A jaw with teeth still attached is `fossil`.

Tiger shark and great white become subtypes once each has at least 50 usable teeth.

## 4. Work plan

### Phase A: close out V1
1. Commit the existing `fossilai/` work and this plan (no images or keys).
2. Review the 35 audit rows.
3. Run script 07 with `--review data/manifests/review_queue_assisted.csv`.
4. Fix the GBIF licence fallback and re-check the 100 existing GBIF images.

**Done when:** `verified.csv` is filled and every image has its own recorded licence.

### Phase B: add sections to labels and data
1. Update `labels.yaml`, `labels.py`, the manifest schema and the cheat sheet.
2. Write a migration that fills `section` for existing rows. Shark teeth are matched by taxon and then checked by a person.
3. Teach the assisted reviewer the rules above, with a test for each one.
4. Replace the single coverage gate with one per section.

**Done when:** all 200 rows pass the new validation and the tests pass.

### Phase C: collect and review

| Section | Source | First target |
|---|---|---|
| fossil | V1 set plus more bone, coral, bivalve, gastropod | 200 |
| rock | Smithsonian Mineral Sciences, own photos | 200 |
| shark_tooth | GBIF and Smithsonian now; SharkAI Drive once UF agrees | 200, at least 40 per main type |
| footprint | GBIF and Smithsonian photos | 150 |
| no section | modern shells, plants, tools, blank slabs | 75 |

Extend the licence gate from CC0 to **CC0 and CC BY 4.0**, storing the credit line. Skip NC, ND and unlabelled images.

Hold back a **human-checked test set of about 30 images per section**, with some phone photos. Gemini does not label it.

**Done when:** each section reaches its target and no specimen appears in two splits.

### Phase D: Experiment 001, revised
1. Train the section model on frozen DINOv2 ViT-S/14 features. The GTX 1660 Ti (6 GB) here should be enough.
2. Compare the V1 options, flat and hierarchical, with sections included.
3. Score Gemini alone on the same test set. **If FossilAI does not beat it, we do not ship the section model.**
4. Report macro F1, per-section recall, a confusion matrix and the "not sure" trade-off.

**Proposed gate:** section macro F1 of at least 0.85, and no section below 0.75 recall.

### Phase E: specialist models
- **Shark tooth:** classify the subtypes. Split by specimen, and test on a museum left out of training so that background colour cannot give the answer away.
- **Footprint:** train our own small outline classifier with four groups. Quadrupeds have only 94 examples, so weight the classes and report each group separately. Always show it as a "likely track-maker group", never a species.

### Phase F: app
1. Add `section` and `subtype` to `IdResult`, defaulting to today's behaviour.
2. Add a `FOSSILAI_ENABLED` flag, off by default. With it off, Identify works exactly as now.
3. Wrap `GeminiIdentifyRepository`: FossilAI chooses the section and Gemini gets a section-specific prompt.
4. Add a section label to results, and a "Not right? Change section" control.
5. Add a trace-the-outline screen for footprints.
6. The catalog has *Otodus*, *Carcharodon* and *Isurus*, but not *Hemipristis*, *Carcharhinus*, *Carcharias* or any footprint. Those entries need adding, as a separate approved change to the taxa data.

A prompt-only version of the sections could ship before any training, by adding `section` to Gemini's response. It would also supply the baseline for Phase D.

## 5. Risks

| Risk | Response |
|---|---|
| UF does not grant use of the Drive images | GBIF and Smithsonian still cover megatooth. Snaggletooth is thin, with about 50 GBIF image records, so it may fold into `other_shark` |
| Model learns museum backgrounds instead of specimens | Mix sources within each section; test on a held-out museum and phone photos |
| DinoTracker authors do not grant use of the data | Ship footprint recognition without the track-maker group |
| Too few rock images | Own photos; keep rock types with Gemini |

## 6. Decisions needed

1. **Approve the four-section design** and the "specific section wins" rule.
2. **Allow CC BY 4.0 images with credit?** Recommended. CC0 alone leaves shark teeth thin.
3. **Contact the two research groups?** Recommended. UF: licence for the Drive photos and early access to the embargoed set. DinoTracker: terms for the silhouettes. Emails would be drafted for you to send.
4. **Footprint tracing:** accept that naming the track-maker needs the user to trace the outline. Without it, the app can only say "this looks like a footprint".

## 7. Next steps

1. You: answer the four decisions and review the 35 audit rows.
2. Phase A, then Phase B.
3. A 50-image pilot for each of rock, shark tooth and footprint, to measure real yield before collecting in bulk.

## Not verified

- The licence of the SharkAI Drive images. None was found on the curriculum pages checked; the PDFs and slides were not read.
- Some study details (great white errors, photo setup) come from an automated summary of the paper.
- GBIF and Smithsonian totals count matching records, not confirmed usable photos.
