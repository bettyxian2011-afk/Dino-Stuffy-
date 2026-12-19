const { onCall, HttpsError } = require('firebase-functions/v2/https');
const { defineSecret } = require('firebase-functions/params');

const iucnApiKey = defineSecret('IUCN_API_KEY');
const apiRoot = 'https://api.iucnredlist.org/api/v4';

exports.lookupIucnSpecies = onCall(
  {
    region: 'us-central1',
    secrets: [iucnApiKey],
    maxInstances: 5,
    timeoutSeconds: 35,
  },
  async (request) => {
    if (!request.auth) {
      throw new HttpsError('unauthenticated', 'Sign in to search IUCN.');
    }

    const scientificName = String(request.data?.scientificName ?? '')
      .trim()
      .replace(/\s+/g, ' ');
    const words = scientificName.split(' ');
    if (
      words.length < 2 ||
      words.length > 3 ||
      !words.every((word) => /^[\p{L}][\p{L}.'-]*$/u.test(word))
    ) {
      throw new HttpsError(
        'invalid-argument',
        'Enter a scientific binomial or trinomial name.',
      );
    }

    const [genusName, speciesName, infraName] = words;
    const lookup = new URL(`${apiRoot}/taxa/scientific_name`);
    lookup.searchParams.set('genus_name', genusName);
    lookup.searchParams.set('species_name', speciesName);
    if (infraName) lookup.searchParams.set('infra_name', infraName);

    const taxonResult = await iucnFetch(lookup, iucnApiKey.value());
    const assessments = Array.isArray(taxonResult.assessments)
      ? taxonResult.assessments
      : [];
    const latestGlobal = assessments.filter(
      (assessment) =>
        assessment.latest === true &&
        assessment.scopes?.some((scope) => scope.code === '1'),
    );
    const candidates = latestGlobal.length > 0
      ? latestGlobal
      : assessments.filter((assessment) => assessment.latest === true);
    candidates.sort((a, b) =>
      String(b.assessment_date ?? '').localeCompare(
        String(a.assessment_date ?? ''),
      ),
    );
    const selected = candidates[0];
    if (!selected?.assessment_id) {
      throw new HttpsError(
        'not-found',
        'No current assessment was found for that scientific name.',
      );
    }

    const detailUrl = `${apiRoot}/assessment/${encodeURIComponent(selected.assessment_id)}`;
    const detail = await iucnFetch(new URL(detailUrl), iucnApiKey.value());
    const taxon = detail.taxon ?? taxonResult.taxon ?? {};
    const category = detail.red_list_category ?? {};
    const code = String(category.code ?? selected.red_list_category_code ?? '')
      .split('/')
      .pop()
      .toUpperCase();
    const englishNames = (taxon.common_names ?? []).filter(
      (entry) => entry.language === 'eng',
    );
    const commonName =
      englishNames.find((entry) => entry.main === true)?.name ??
      englishNames[0]?.name ??
      taxon.scientific_name ?? scientificName;
    const taxonomy = [
      taxon.kingdom_name,
      taxon.phylum_name,
      taxon.class_name,
      taxon.order_name,
      taxon.family_name,
    ].filter((value) => typeof value === 'string' && value.length > 0);
    const names = (items, limit) =>
      (Array.isArray(items) ? items : [])
        .map((item) => item.description?.en)
        .filter((value) => typeof value === 'string' && value.length > 0)
        .filter((value, index, all) => all.indexOf(value) === index)
        .slice(0, limit);
    const globalScope = (detail.scopes ?? []).find(
      (scope) => scope.code === '1',
    );

    return {
      scientificName: taxon.scientific_name ?? scientificName,
      commonName,
      status: code,
      statusLabel: category.description?.en ?? code,
      taxonomy,
      habitats: names(detail.habitats, 5),
      threats: names(detail.threats, 5),
      conservationActions: names(detail.conservation_actions, 4),
      populationTrend: detail.population_trend?.description?.en ?? null,
      criteria: detail.criteria ?? null,
      assessmentDate: detail.assessment_date ?? selected.assessment_date ?? null,
      yearPublished: detail.year_published ?? selected.year_published ?? null,
      scope: globalScope?.description?.en ?? 'Latest available assessment',
      assessmentUrl: detail.url ?? selected.url ?? '',
      citation: detail.citation ?? '',
    };
  },
);

async function iucnFetch(url, token) {
  let response;
  try {
    response = await fetch(url, {
      headers: {
        Authorization: `Bearer ${token}`,
        Accept: 'application/json',
      },
      signal: AbortSignal.timeout(15000),
    });
  } catch (error) {
    console.error('IUCN request failed:', error.name);
    throw new HttpsError('unavailable', 'IUCN is temporarily unavailable.');
  }

  if (response.status === 404) {
    throw new HttpsError('not-found', 'No IUCN record was found.');
  }
  if (response.status === 429 || response.status >= 500) {
    throw new HttpsError('unavailable', 'IUCN is temporarily unavailable.');
  }
  if (!response.ok) {
    console.error('IUCN API returned HTTP status:', response.status);
    throw new HttpsError('internal', 'IUCN could not complete that lookup.');
  }
  return response.json();
}
