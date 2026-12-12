# FossilAI label cheat sheet (review)

Use this while filling `review_queue_abs.csv`.  
Order: **section → status → group → morphology**.

---

## 0. Section (which identifier learns from this photo)

| section | Use for | status / group / morphology |
|---|---|---|
| **fossil** | Any fossil not covered below, including ray plates, mammal teeth, jaws with teeth in place, burrows and trails | `fossil` + group + morphology |
| **rock** | Real rock only. Set `subtype` (shale, basalt…) | `non_fossil`, rest blank |
| **shark_tooth** | One loose shark tooth. Set `subtype` (megatooth, snaggletooth, gray_shark, sand_tiger, other_shark) | `fossil` / `vertebrate` / `tooth` |
| **footprint** | Footprint or trackway. Set `subtype` (theropod, ornithopod, bird, quadruped, other_track) | `fossil` / `trace` / `track` |
| *(blank)* | Modern shell, pressed plant, tool, or uncertain | `non_fossil` or `uncertain` |

The specific section wins: a loose shark tooth is never `fossil`. Leave `subtype` blank when unsure.

---

## 1. Status (always fill)

Most rows are `fossil` or `non_fossil`. There is a third option:

| status | When |
|--------|------|
| **fossil** | Clearly fossilized remains / impression in rock |
| **non_fossil** | Modern plant/animal, herbarium sheet, living shell, plain rock, tool, photo that is not a fossil |
| **uncertain** | Photo alone isn’t enough to decide (blurry, weird lighting, could go either way) |

**If `non_fossil` or you’re skipping:** leave **group** and **morphology blank**.

---

## 2. Group (only if fossil)

| group | Means | Typical clues on museum page / photo |
|-------|--------|--------------------------------------|
| **vertebrate** | Backboned animal (dino, mammal, fish, etc.) | bone, tooth, vertebra, skull, fish |
| **invertebrate** | No backbone (shells, trilobites, coral…) | trilobite, ammonite, clam, snail, brachiopod, coral |
| **plant** | Fossil plant parts | leaf, wood, petrified wood, frond, seed/cone fossil |
| **trace** | Evidence of activity, not the body itself | track, footprint, burrow, trail |
| **other** | Real fossil, but none of the above / can’t tell which | weird blob fossil; leave morphology blank |

---

## 3. Morphology (must match group)

Pick the **body part / shape**, not the scientific name (“dicot”, “Magnoliopsida”, genus).

### vertebrate → morphology

| morphology | Look for |
|------------|----------|
| **bone** | Limb bone, vertebra, rib, skull piece (not a tooth) |
| **tooth** | Tooth / canine / molar / tooth plate |
| **fish_remains** | Fish skeleton, scales, clearly fishy remains |
| **indeterminate_vertebrate** | Vertebrate fossil, but can’t tell bone vs tooth vs fish |

### invertebrate → morphology

| morphology | Look for |
|------------|----------|
| **trilobite** | Three-lobed arthropod fossil |
| **ammonoid** | Spiral ammonite / ammonoid shell |
| **bivalve** | Clam-like two-shell fossil |
| **gastropod** | Snail-like spiral shell |
| **brachiopod** | Lamp-shell; often different symmetry than clams |
| **coral** | Colonial / horn coral texture |
| **echinoderm** | Sea urchin, crinoid stem/plates, starfish-ish |
| **other_invertebrate** | Invertebrate, but not one of the above |

### plant → morphology

| morphology | Look for |
|------------|----------|
| **leaf_frond** | Leaf or frond impression/compression (“fossil leaf”, “dicot leaf”) |
| **wood** | Petrified wood, trunk/stem wood |
| **reproductive_structure** | Cone, seed, flower fossil |
| **indeterminate_plant** | Plant fossil, part unclear |

### trace → morphology

| morphology | Look for |
|------------|----------|
| **track** | Footprints / trackway |
| **burrow_trail** | Burrow, trail in sediment |
| **other_trace** | Other trace fossil |

### group = other

→ **morphology blank**

---

## Quick decision tree

```
Is it a fossil?
  no  → status=non_fossil  (stop)
  ?   → status=uncertain   (group/morphology optional; blank is OK)
  yes → status=fossil
          → animal with backbone?     group=vertebrate → bone/tooth/fish_remains/…
          → shell / trilobite / coral? group=invertebrate → trilobite/bivalve/…
          → leaf / wood / plant?       group=plant → leaf_frond/wood/…
          → footprint / burrow?        group=trace → track/burrow_trail/…
          → fossil but unclear type?   group=other → morphology blank
```

---

## Completeness (optional but useful)

| completeness | When |
|--------------|------|
| **complete** | Whole-looking specimen in frame |
| **fragment** | Page/notes say fragment, or clearly broken piece |
| **unknown** | Can’t tell |

---

## Examples (from your review)

| What you saw | status | group | morphology |
|--------------|--------|-------|------------|
| Pressed living plant (*Osmorhiza*), herbarium sheet | `non_fossil` | *(blank)* | *(blank)* |
| “Fragment of fossilized… **dicot leaf**” in rock | `fossil` | `plant` | `leaf_frond` |
| Smilodon tooth photo | `fossil` | `vertebrate` | `tooth` |
| Trilobite education specimen | `fossil` | `invertebrate` | `trilobite` |

Taxon on the page (Magnoliopsida, species name) stays in **`taxon`** — it does **not** replace morphology.
