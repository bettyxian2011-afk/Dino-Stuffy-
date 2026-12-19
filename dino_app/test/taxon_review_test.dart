import 'package:dino_app/data/repositories/fossil_knowledge_repository.dart';
import 'package:dino_app/data/repositories/taxon_review_repository.dart';
import 'package:dino_app/models/fossil_taxon.dart';
import 'package:dino_app/models/scientific_source.dart';
import 'package:dino_app/screens/timeline/taxon_review_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

FossilTaxon _taxon(String id, double age) => FossilTaxon(
  id: id.toLowerCase(),
  scientificName: id,
  commonGroup: 'Test group',
  family: 'Test family',
  taxonomy: const ['Animalia'],
  realm: TaxonRealm.ocean,
  periodIds: const ['cambrian'],
  ageStartMa: age,
  ageEndMa: age - 1,
  ageSource: AgeSource.manual,
  facts: const [],
  imageAsset: 'assets/images/test.png',
  useInIdentify: false,
  kidSafe: true,
  iconic: true,
  sources: const [
    ScientificSource(
      name: 'Museum source',
      url: 'https://example.org/fossil',
      kind: 'museum',
    ),
  ],
  reviewBatch: 'deep-time-2026-11',
);

class _Knowledge implements FossilKnowledgeRepository {
  final taxa = [_taxon('OlderFossil', 500), _taxon('YoungerFossil', 100)];

  @override
  Future<List<FossilTaxon>> allTaxa() async => taxa;

  @override
  Future<FossilTaxon?> getTaxon(String id) async => null;

  @override
  Stream<FossilTaxon?> watchTaxon(String id) => const Stream.empty();

  @override
  Future<List<FossilTaxon>> taxaForIdentify() async => const [];

  @override
  Future<List<FossilTaxon>> iconicForPeriod(String periodId) async => const [];

  @override
  Future<List<FossilTaxon>> kidPool(TaxonRealm realm, String periodId) async =>
      const [];
}

class _Reviews implements TaxonReviewRepository {
  _Reviews({this.requireSignIn = false});

  final bool requireSignIn;
  final saved = <String, TaxonReview>{};

  @override
  Future<Map<String, TaxonReview>> getReviews() async => saved;

  @override
  Future<void> saveReview({
    required String taxonId,
    required String status,
    required String notes,
  }) async {
    if (requireSignIn) throw StateError('Sign in to save review progress.');
    saved[taxonId] = TaxonReview(status: status, notes: notes);
  }
}

void main() {
  testWidgets('walks taxa in age order and saves review status', (
    tester,
  ) async {
    final reviews = _Reviews();
    await tester.pumpWidget(
      MaterialApp(
        home: TaxonReviewScreen(
          knowledgeRepository: _Knowledge(),
          reviewRepository: reviews,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Taxon 1 of 2'), findsOneWidget);
    expect(find.text('OlderFossil'), findsNWidgets(2));
    expect(find.text('Museum source · museum'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Looks correct'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Looks correct'));
    await tester.pumpAndSettle();

    expect(reviews.saved['olderfossil']?.status, 'checked');
    await tester.drag(find.byType(ListView), const Offset(0, 1000));
    await tester.pumpAndSettle();
    expect(find.text('Taxon 2 of 2'), findsOneWidget);
    expect(find.text('YoungerFossil'), findsNWidgets(2));
  });

  testWidgets('offers sign in when a review cannot save while signed out', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: TaxonReviewScreen(
          knowledgeRepository: _Knowledge(),
          reviewRepository: _Reviews(requireSignIn: true),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Looks correct'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Looks correct'));
    await tester.pumpAndSettle();

    expect(
      find.text('Sign in to save your review. You can return here afterward.'),
      findsOneWidget,
    );
    expect(find.text('Sign in to save reviews'), findsOneWidget);
  });
}
