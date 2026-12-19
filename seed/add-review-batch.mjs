// Adds only the curated Deep Time review batch to the offline catalog and
// derives periodIds/schedule facts from the current pinned periods.
// Does not call PBDB/Macrostrat or write to Firestore.
import { readFile, writeFile } from 'node:fs/promises';
import { fileURLToPath } from 'node:url';
import path from 'node:path';
import { periodIdsFor, syncScheduleFact } from './lib/ages.mjs';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const readJson = async (file) => JSON.parse(await readFile(file, 'utf8'));
const taxaPath = path.join(root, 'dino_app/assets/data/taxa.json');
const taxa = await readJson(taxaPath);
const periods = await readJson(path.join(root, 'dino_app/assets/data/periods.json'));
const curated = await readJson(path.join(root, 'seed/curated/taxa.json'));

const batch = Object.entries(curated).filter(([, row]) =>
  row.reviewBatch === 'deep-time-2026-11');
if (batch.length !== 20) {
  throw new Error(`Expected 20 curated review taxa, found ${batch.length}`);
}

for (const [name, row] of batch) {
  const id = name.toLowerCase();
  if (taxa[id] && taxa[id].reviewBatch !== 'deep-time-2026-11') {
    throw new Error(`Refusing to replace existing taxa/${id}`);
  }
  if (!Number.isFinite(row.ageStartMa) || !Number.isFinite(row.ageEndMa)
      || row.ageStartMa < row.ageEndMa) {
    throw new Error(`Invalid curated age range for ${name}`);
  }
  const periodIds = periodIdsFor(row.ageStartMa, row.ageEndMa, periods);
  const facts = syncScheduleFact([], row.ageStartMa, row.ageEndMa, periodIds, periods);
  const imageAsset = row.taxonomy.includes('Trilobita')
    ? 'assets/images/fossil_trilobite.png'
    : 'assets/images/fossil_velociraptor.png';
  taxa[id] = {
    scientificName: name,
    commonName: row.commonName,
    commonGroup: row.commonGroup,
    family: row.family,
    taxonomy: row.taxonomy,
    realm: row.realm,
    periodIds,
    ageStartMa: row.ageStartMa,
    ageEndMa: row.ageEndMa,
    ageSource: 'manual',
    ageEnvelope: null,
    ageCore: { startMa: row.ageStartMa, endMa: row.ageEndMa },
    reviewed: false,
    facts,
    funFacts: row.funFacts ?? [],
    tip: row.tip ?? '',
    imageAsset,
    useInIdentify: false,
    kidSafe: row.kidSafe ?? false,
    iconic: row.iconic ?? true,
    sources: row.sources ?? [],
    reviewBatch: row.reviewBatch,
  };
  console.log(`${name}: ${row.ageStartMa}–${row.ageEndMa} Ma → ${periodIds.join(', ')}`);
}

await writeFile(taxaPath, `${JSON.stringify(taxa, null, 2)}\n`, 'utf8');
console.log(`Added ${batch.length} review taxa to the offline catalog. No Firestore writes.`);
