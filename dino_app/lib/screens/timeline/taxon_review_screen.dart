import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../data/repositories/fossil_knowledge_repository.dart';
import '../../data/repositories/taxon_review_repository.dart';
import '../../data/strata_services.dart';
import '../../models/fossil_taxon.dart';
import '../../theme/strata_theme.dart';

class TaxonReviewScreen extends StatefulWidget {
  const TaxonReviewScreen({
    super.key,
    this.knowledgeRepository,
    this.reviewRepository,
  });

  final FossilKnowledgeRepository? knowledgeRepository;
  final TaxonReviewRepository? reviewRepository;

  @override
  State<TaxonReviewScreen> createState() => _TaxonReviewScreenState();
}

class _TaxonReviewScreenState extends State<TaxonReviewScreen> {
  late final Future<_ReviewQueue> _queueFuture = _load();
  int _index = 0;
  String? _message;
  bool _saving = false;
  bool _needsSignIn = false;
  final Map<String, TaxonReview> _localReviews = {};
  final _notesController = TextEditingController();

  FossilKnowledgeRepository get _knowledge =>
      widget.knowledgeRepository ?? StrataServices.fossilKnowledgeRepository;
  TaxonReviewRepository get _reviews =>
      widget.reviewRepository ?? FirestoreTaxonReviewRepository();

  Future<_ReviewQueue> _load() async {
    final taxa =
        (await _knowledge.allTaxa())
            .where((taxon) => taxon.reviewBatch == 'deep-time-2026-11')
            .toList()
          ..sort((a, b) {
            final ageCompare = (b.ageStartMa ?? 0).compareTo(a.ageStartMa ?? 0);
            return ageCompare != 0
                ? ageCompare
                : a.scientificName.compareTo(b.scientificName);
          });
    return _ReviewQueue(taxa, await _reviews.getReviews());
  }

  @override
  void dispose() {
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _save(String status, FossilTaxon taxon, int queueLength) async {
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      await _reviews.saveReview(
        taxonId: taxon.id,
        status: status,
        notes: _notesController.text,
      );
      if (!mounted) return;
      setState(() {
        _saving = false;
        _needsSignIn = false;
        _localReviews[taxon.id] = TaxonReview(
          status: status,
          notes: _notesController.text.trim(),
        );
        _message = status == 'checked'
            ? 'Review saved.'
            : 'Correction flagged.';
        if (_index + 1 < queueLength) _index++;
        _notesController.clear();
      });
    } catch (error) {
      if (!mounted) return;
      final needsSignIn = error.toString().contains('Sign in to save review');
      setState(() {
        _saving = false;
        _needsSignIn = needsSignIn;
        _message = needsSignIn
            ? 'Sign in to save your review. You can return here afterward.'
            : 'Could not save review: $error';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: StrataColors.cream,
      appBar: AppBar(title: const Text('Taxon review')),
      body: FutureBuilder<_ReviewQueue>(
        future: _queueFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(
              child: Text('Could not load review queue: ${snapshot.error}'),
            );
          }
          final queue = snapshot.data!;
          if (queue.taxa.isEmpty) {
            return const Center(child: Text('No taxa are queued for review.'));
          }
          final index = _index.clamp(0, queue.taxa.length - 1);
          final taxon = queue.taxa[index];
          final saved = _localReviews[taxon.id] ?? queue.reviews[taxon.id];
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                'Taxon ${index + 1} of ${queue.taxa.length}',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        taxon.displayName,
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      Text(
                        taxon.scientificName,
                        style: const TextStyle(color: StrataColors.muted),
                      ),
                      const Divider(height: 28),
                      _ReviewField(label: 'Age', value: _age(taxon)),
                      _ReviewField(
                        label: 'Period IDs',
                        value: taxon.periodIds.join(', '),
                      ),
                      _ReviewField(
                        label: 'Common group',
                        value: taxon.commonGroup,
                      ),
                      _ReviewField(label: 'Family', value: taxon.family),
                      _ReviewField(
                        label: 'Taxonomy',
                        value: taxon.taxonomy.join(' › '),
                      ),
                      _ReviewField(label: 'Realm', value: taxon.realm.name),
                      _ReviewField(
                        label: 'Review status',
                        value: saved?.status ?? 'Not reviewed',
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Sources',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      for (final source in taxon.sources)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${source.name} · ${source.kind}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              if (source.note.isNotEmpty) Text(source.note),
                              SelectableText(
                                source.url,
                                style: const TextStyle(
                                  color: StrataColors.brown,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (taxon.sources.isEmpty)
                        const Text(
                          'No taxon-specific citations are attached yet.',
                        ),
                    ],
                  ),
                ),
              ),
              TextField(
                controller: _notesController,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Review notes or correction needed',
                  border: OutlineInputBorder(),
                ),
              ),
              if (_message != null) ...[
                const SizedBox(height: 8),
                Text(_message!),
              ],
              if (_needsSignIn) ...[
                const SizedBox(height: 8),
                FilledButton.icon(
                  onPressed: () => context.push('/sign-in?returnTo=/review'),
                  icon: const Icon(Icons.login),
                  label: const Text('Sign in to save reviews'),
                ),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _saving
                          ? null
                          : () => _save(
                              'needs-correction',
                              taxon,
                              queue.taxa.length,
                            ),
                      icon: const Icon(Icons.flag_outlined),
                      label: const Text('Flag correction'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _saving
                          ? null
                          : () => _save('checked', taxon, queue.taxa.length),
                      icon: const Icon(Icons.check),
                      label: const Text('Looks correct'),
                    ),
                  ),
                ],
              ),
              TextButton(
                onPressed: index == 0 ? null : () => setState(() => _index--),
                child: const Text('Previous taxon'),
              ),
              const Text(
                'Your review note is saved under your own account. It does not modify the shared taxon record.',
                style: TextStyle(color: StrataColors.muted, fontSize: 12),
                textAlign: TextAlign.center,
              ),
            ],
          );
        },
      ),
    );
  }

  String _age(FossilTaxon taxon) {
    final start = taxon.ageStartMa;
    final end = taxon.ageEndMa;
    if (start == null || end == null) return 'Unknown';
    return '${_num(start)}–${_num(end)} Ma · ${taxon.ageSource?.wireValue ?? 'source unspecified'}';
  }

  String _num(double value) => value == value.roundToDouble()
      ? value.toInt().toString()
      : value.toStringAsFixed(1);
}

class _ReviewQueue {
  const _ReviewQueue(this.taxa, this.reviews);
  final List<FossilTaxon> taxa;
  final Map<String, TaxonReview> reviews;
}

class _ReviewField extends StatelessWidget {
  const _ReviewField({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 116,
          child: Text(label, style: const TextStyle(color: StrataColors.muted)),
        ),
        Expanded(child: Text(value)),
      ],
    ),
  );
}
