import '../../models/fossil_taxon.dart';
import '../../models/geologic_period.dart';
import '../catalog/knowledge_assets.dart';
import 'period_repository.dart';

/// Shared fossil knowledge (`taxa`) for Identify, Lost Worlds, and Kids Mode.
///
/// Implementations are **read-only**. Catalog writes happen outside the app.
abstract class FossilKnowledgeRepository {
  /// All valid taxa from the selected source. Firestore is preferred online;
  /// bundled assets are used only when the collection is unavailable/empty.
  Future<List<FossilTaxon>> allTaxa();

  Future<FossilTaxon?> getTaxon(String id);

  Stream<FossilTaxon?> watchTaxon(String id);

  /// Docs with `useInIdentify == true`.
  Future<List<FossilTaxon>> taxaForIdentify();

  /// Iconic taxa whose `periodIds` contain [periodId].
  Future<List<FossilTaxon>> iconicForPeriod(String periodId);

  /// Kid-safe taxa for a realm + period (Kids Mode consumes this later).
  Future<List<FossilTaxon>> kidPool(TaxonRealm realm, String periodId);
}

/// Bundled `assets/data/taxa.json`. Offline / empty-cloud fallback only.
class AssetFossilKnowledgeRepository implements FossilKnowledgeRepository {
  AssetFossilKnowledgeRepository({Map<String, FossilTaxon>? taxa})
    : _seed = taxa;

  final Map<String, FossilTaxon>? _seed;
  Map<String, FossilTaxon>? _cache;

  Future<Map<String, FossilTaxon>> _all() async {
    return _cache ??= _seed ?? await KnowledgeAssets.loadTaxa();
  }

  List<FossilTaxon> _values(Map<String, FossilTaxon> all) =>
      all.values.toList(growable: false);

  @override
  Future<List<FossilTaxon>> allTaxa() async => _values(await _all());

  @override
  Future<FossilTaxon?> getTaxon(String id) async {
    return (await _all())[id.toLowerCase()];
  }

  @override
  Stream<FossilTaxon?> watchTaxon(String id) async* {
    yield await getTaxon(id);
  }

  @override
  Future<List<FossilTaxon>> taxaForIdentify() async {
    return (await allTaxa()).where((t) => t.useInIdentify).toList();
  }

  @override
  Future<List<FossilTaxon>> iconicForPeriod(String periodId) async {
    return (await allTaxa())
        .where((t) => t.iconic && t.periodIds.contains(periodId))
        .toList();
  }

  @override
  Future<List<FossilTaxon>> kidPool(TaxonRealm realm, String periodId) async {
    return (await allTaxa())
        .where(
          (t) =>
              t.kidSafe && t.realm == realm && t.periodIds.contains(periodId),
        )
        .toList();
  }
}

/// Merges the bundled seed with Firestore, with Firestore winning per taxon.
/// This keeps locally queued taxa visible while a targeted Firestore sync is
/// pending, without allowing stale asset copies to replace cloud edits.
class FallbackFossilKnowledgeRepository implements FossilKnowledgeRepository {
  FallbackFossilKnowledgeRepository({required this.local, this.remote});

  final FossilKnowledgeRepository local;
  final FossilKnowledgeRepository? remote;

  @override
  Future<List<FossilTaxon>> allTaxa() async {
    final localTaxa = await local.allTaxa();
    final cloud = remote;
    if (cloud == null) return localTaxa;
    try {
      return _mergeTaxa(localTaxa, await cloud.allTaxa());
    } catch (_) {
      return localTaxa;
    }
  }

  List<FossilTaxon> _mergeTaxa(
    Iterable<FossilTaxon> localTaxa,
    Iterable<FossilTaxon> cloudTaxa,
  ) {
    final merged = {for (final taxon in localTaxa) taxon.id: taxon};
    for (final taxon in cloudTaxa) {
      merged[taxon.id] = taxon;
    }
    return merged.values.toList(growable: false);
  }

  Future<T> _preferRemote<T>({
    required Future<T> Function(FossilKnowledgeRepository source) read,
    required bool Function(T value) isEmpty,
  }) async {
    final cloud = remote;
    if (cloud == null) return read(local);
    try {
      final value = await read(cloud);
      if (!isEmpty(value)) return value;
    } catch (_) {
      // Fall back to the bundled catalog if Firestore cannot be read.
    }
    return read(local);
  }

  @override
  Future<FossilTaxon?> getTaxon(String id) {
    return _getTaxon(id);
  }

  Future<FossilTaxon?> _getTaxon(String id) async {
    final cloud = remote;
    if (cloud != null) {
      try {
        final taxon = await cloud.getTaxon(id);
        if (taxon != null) return taxon;
      } catch (_) {
        // Try the bundled copy below.
      }
    }
    return local.getTaxon(id);
  }

  @override
  Stream<FossilTaxon?> watchTaxon(String id) async* {
    final cloud = remote;
    if (cloud == null) {
      yield* local.watchTaxon(id);
      return;
    }
    try {
      await for (final value in cloud.watchTaxon(id)) {
        if (value != null) {
          yield value;
        } else {
          yield await local.getTaxon(id);
        }
      }
    } catch (_) {
      yield* local.watchTaxon(id);
    }
  }

  @override
  Future<List<FossilTaxon>> taxaForIdentify() {
    return _mergedQuery((source) => source.taxaForIdentify());
  }

  @override
  Future<List<FossilTaxon>> iconicForPeriod(String periodId) {
    return _mergedQuery((source) => source.iconicForPeriod(periodId));
  }

  @override
  Future<List<FossilTaxon>> kidPool(TaxonRealm realm, String periodId) {
    return _mergedQuery((source) => source.kidPool(realm, periodId));
  }

  Future<List<FossilTaxon>> _mergedQuery(
    Future<List<FossilTaxon>> Function(FossilKnowledgeRepository source) query,
  ) async {
    final localItems = await query(local);
    final cloud = remote;
    if (cloud == null) return localItems;
    try {
      return _mergeTaxa(localItems, await query(cloud));
    } catch (_) {
      return localItems;
    }
  }
}

/// Rebuilds denormalized period membership and schedule facts from Firestore
/// age ranges plus the active ICS period catalog on every read path.
class PeriodAwareFossilKnowledgeRepository
    implements FossilKnowledgeRepository {
  PeriodAwareFossilKnowledgeRepository({
    required this.source,
    required this.periodRepository,
  });

  final FossilKnowledgeRepository source;
  final PeriodRepository periodRepository;

  Future<List<GeologicPeriod>>? _periodsCache;

  Future<List<GeologicPeriod>> _periods() async {
    try {
      return await (_periodsCache ??= periodRepository.getPeriods());
    } catch (_) {
      _periodsCache = null;
      rethrow;
    }
  }

  FossilTaxon _normalize(FossilTaxon taxon, List<GeologicPeriod> periods) =>
      taxon.withDerivedPeriodData(periods);

  List<FossilTaxon> _normalizeAll(
    Iterable<FossilTaxon> taxa,
    List<GeologicPeriod> periods,
  ) => taxa.map((taxon) => _normalize(taxon, periods)).toList(growable: false);

  @override
  Future<List<FossilTaxon>> allTaxa() async =>
      _normalizeAll(await source.allTaxa(), await _periods());

  @override
  Future<FossilTaxon?> getTaxon(String id) async {
    final taxon = await source.getTaxon(id);
    if (taxon == null) return null;
    return _normalize(taxon, await _periods());
  }

  @override
  Stream<FossilTaxon?> watchTaxon(String id) async* {
    final periods = await _periods();
    await for (final taxon in source.watchTaxon(id)) {
      yield taxon == null ? null : _normalize(taxon, periods);
    }
  }

  @override
  Future<List<FossilTaxon>> taxaForIdentify() async =>
      _normalizeAll(await source.taxaForIdentify(), await _periods());

  @override
  Future<List<FossilTaxon>> iconicForPeriod(String periodId) async {
    final periods = await _periods();
    return _normalizeAll(await source.allTaxa(), periods)
        .where((taxon) => taxon.iconic && taxon.periodIds.contains(periodId))
        .toList(growable: false);
  }

  @override
  Future<List<FossilTaxon>> kidPool(TaxonRealm realm, String periodId) async {
    final periods = await _periods();
    return _normalizeAll(await source.allTaxa(), periods)
        .where(
          (taxon) =>
              taxon.kidSafe &&
              taxon.realm == realm &&
              taxon.periodIds.contains(periodId),
        )
        .toList(growable: false);
  }
}
