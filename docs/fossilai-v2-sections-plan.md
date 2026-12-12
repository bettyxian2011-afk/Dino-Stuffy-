# FossilAI V2: four separate identifiers

**Status:** decisions answered 2026-12-12. The app side and the dataset rules are built on `feat/FossilAI`. No FossilAI model is trained yet, so every section answers with Gemini for now.
**Branch:** `feat/FossilAI`
**Builds on:** [FossilAI V1](fossilai-v1-plan.md)

**Goal:** the user says what they are photographing (**fossil**, **rock**, **shark tooth** or **footprint**) when the camera opens, and only that section's identifier runs.

## 1. Where V1 stood before this work

Checked against the code and data files on 2026-12-12, before anything below was built. Section 4 has the current state.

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

### Problems found

Numbers 5 and 6 are now fixed. The rest still stand.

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

- **The data is outlines, not photos:** black-and-white 100×100 silhouettes. A model trained on them cannot read a phone photo. The authors' own app asks the user to trace the track, and Strata now makes an editable trace for the same reason.
- The track table lists 1,974 entries; the image file holds 1,949.
- Labels: Theropoda 978, Ornithopoda 662, extant bird 117, fossil bird 98, Stegosauria 51, Sauropoda 23, Ankylosauria 20, and 25 bird-like, unresolved or unlabelled.
- The network learned without labels. Agreement with experts was 80 to 93%.
- **Licence:** the repository is GPL-3.0 and gives no separate terms for the data. Using its code or weights inside Strata could bring GPL duties, so we write our own code and ask the authors about the data.

Photos for recognising that something *is* a footprint come from museums instead. GBIF has 231 image records matching "footprint" (208 of 285 images CC0) and 156 for *Grallator* (183 of 185 images CC0). These overlap, and most are from Yale, so variety is a risk.

### Rock

Smithsonian Mineral Sciences has about 1,038 records matching our rock types. In a 20-record sample only 12 images were downloadable and CC0, so a pilot must confirm the real yield. Our own photos of local rocks are the best supplement, because they look like what users will send.

## 3. Design

```
Camera: the user picks one
  ├─ Fossil       → fossil identifier      → genus → catalog / PBDB facts
  ├─ Rock         → rock identifier        → one of nine rock types
  ├─ Shark tooth  → shark tooth identifier → shark genus → catalog / PBDB facts
  └─ Footprint    → automatic outline → user edits it → footprint identifier → track-maker group
```

- **Nothing guesses the section.** The user's choice decides which identifier runs.
- **The identifiers are separate.** Each has its own prompt today and can be replaced by its own trained model without touching the others.
- **A wrong choice is caught, not overruled.** If the photo does not fit, the identifier says so and may suggest another section. That section runs only if the user taps it.
- **Footprints are identified from the edited outline together with the photo.** The outline is also saved as a 100×100 black-and-white silhouette, the same size as the DinoTracker data, so a trained outline model can take over later.

### Labels

The dataset has `section` and `subtype` columns. Existing `status`, `group` and `morphology` labels stay valid.

| `section` | Existing labels that go with it | `subtype` |
|---|---|---|
| `fossil` | status `fossil`, any group | blank (use group and morphology) |
| `rock` | status `non_fossil` | conglomerate, sandstone, limestone, shale, basalt, granite, chert, concrete, other_rock |
| `shark_tooth` | vertebrate / tooth | megatooth, snaggletooth, gray_shark, sand_tiger, other_shark |
| `footprint` | trace / track | theropod, ornithopod, bird, quadruped, other_track |
| blank | status `non_fossil` or `uncertain` | blank |

Shark teeth and footprints are also fossils, so the rules must be fixed:

- **The specific section wins.** A shark tooth is `shark_tooth`, never `fossil`.
- **Other teeth stay in `fossil`,** including eagle ray plates, *Smilodon* and mosasaur. They are the lookalikes that teach the shark tooth model what to refuse.
- **Burrows and trails stay in `fossil`.** Only footprints and trackways go to `footprint`.
- **Pressed plants, modern shells and tools have no section.** They are used to teach each model to refuse, and are not labelled as rock.
- A jaw with teeth still attached is `fossil`.

Tiger shark and great white become subtypes once each has at least 50 usable teeth.

## 4. Work plan

### Done

**App**
- Fossil / rock / shark tooth / footprint choice on the camera screen.
- One identifier per section, all using Gemini for now. Without a Gemini key, the three new sections say they are not available.
- Footprint trace: automatic outline, then drag a dot to move it, tap to add one, double tap to remove one.
- "Change section" on the result screen.

**Dataset**
- Section labels, reviewer rules and a migration for the existing 200 rows.
- CC BY 4.0 accepted with the credit line stored. NC, ND, SA and unlabelled images are refused.
- The GBIF licence gap is fixed. All 100 existing GBIF images were re-checked and have their own CC0 licence.
- One coverage gate per section:

| Section | Accepted | Target |
|---|---|---|
| fossil | 162 | 200 |
| rock | 0 | 200 |
| shark_tooth | 0 (1 waiting for review) | 200, at least 40 per main type |
| footprint | 0 | 150 |

### Phase C: collect and review
1. Review the 36 rows left in `fossilai/data/manifests/review_queue_sections.csv`.
2. Run a **50-image pilot each for rock, shark tooth and footprint**, to measure the real yield before collecting in bulk.

| Section | Source |
|---|---|
| fossil | V1 set plus more bone, coral, bivalve, gastropod |
| rock | Smithsonian Mineral Sciences, own photos |
| shark_tooth | GBIF and Smithsonian now; SharkAI Drive once UF agrees |
| footprint | GBIF and Smithsonian photos; DinoTracker outlines once the authors agree |
| no section | modern shells, plants, tools, blank slabs (about 75) |

Hold back a **human-checked test set of about 30 images per section**, with some phone photos. Gemini does not label it.

**Done when:** each section reaches its target and no specimen appears in two splits.

### Phase D: one model per section
Each model is trained, tested and switched on by itself. The photo models share one frozen DINOv2 ViT-S/14 backbone; the GTX 1660 Ti (6 GB) here should be enough.

1. **Fossil** (Experiment 001): group and morphology, comparing the V1 options.
2. **Shark tooth:** the subtypes plus "not a shark tooth". Split by specimen, and test on a museum left out of training so that background colour cannot give the answer away.
3. **Footprint:** our own small outline classifier with four groups. Quadrupeds have only 94 examples, so weight the classes and report each group separately. Always show "likely track-maker", never a species.
4. **Rock:** the nine rock types, once there are enough photos.

**Gate for each section:** it must beat Gemini on that section's human-checked test set. If it does not, that section stays on Gemini. Report macro F1, per-class recall, a confusion matrix and how often it correctly refuses a photo that does not belong.

### Phase E: catalog
The catalog has *Otodus*, *Carcharodon* and *Isurus*, but not *Hemipristis*, *Carcharhinus*, *Carcharias* or any footprint. Adding them changes the taxa data, so it needs a separate yes.

## 5. Risks

| Risk | Response |
|---|---|
| The user picks the wrong section | The identifier refuses a photo that does not fit and can suggest another section |
| Automatic footprint traces are rough | The user edits the trace before anything is identified |
| UF does not grant use of the Drive images | GBIF and Smithsonian still cover megatooth. Snaggletooth is thin, with about 50 GBIF image records, so it may fold into `other_shark` |
| Model learns museum backgrounds instead of specimens | Mix sources within each section; test on a held-out museum and phone photos |
| DinoTracker authors do not grant use of the data | The footprint identifier stays on Gemini |
| Too few rock images | Own photos; keep rock types on Gemini |

## 6. Decisions made (2026-12-12)

1. Sections are separate in the algorithm, and the user's choice at the camera decides which one runs.
2. CC BY 4.0 images are allowed with credit.
3. Permission emails to UF and the DinoTracker authors are drafted for the project owner to send.
4. The app makes the footprint trace and the user can edit it before it is identified.

## 7. Next steps

1. Owner: send the two permission emails and review the 36 rows.
2. Try the camera and the footprint trace on a phone with real photos.
3. The three 50-image pilots.

## Not verified

- The licence of the SharkAI Drive images. None was found on the curriculum pages checked; the PDFs and slides were not read.
- Some study details (great white errors, photo setup) come from an automated summary of the paper.
- GBIF and Smithsonian totals count matching records, not confirmed usable photos.
