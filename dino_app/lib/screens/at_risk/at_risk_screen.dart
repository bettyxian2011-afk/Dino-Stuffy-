import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../data/repositories/iucn_repository.dart';
import '../../models/iucn_assessment.dart';
import '../../theme/strata_theme.dart';

class AtRiskScreen extends StatefulWidget {
  const AtRiskScreen({super.key, this.repository});

  final IucnRepository? repository;

  @override
  State<AtRiskScreen> createState() => _AtRiskScreenState();
}

class _AtRiskScreenState extends State<AtRiskScreen> {
  final _nameController = TextEditingController();
  late final IucnRepository _repository =
      widget.repository ?? FirebaseIucnRepository();
  IucnAssessment? _assessment;
  String? _error;
  bool _loading = false;

  User? get _signedInUser {
    try {
      return FirebaseAuth.instance.currentUser;
    } catch (_) {
      return null;
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _lookup() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Enter a scientific name to search.');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
      _assessment = null;
    });
    try {
      final assessment = await _repository.lookupSpecies(name);
      if (!mounted) return;
      setState(() {
        _assessment = assessment;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      final message = error is FirebaseFunctionsException
          ? switch (error.code) {
              'unauthenticated' =>
                'Sign in to search IUCN conservation assessments.',
              'not-found' => 'IUCN has no assessment for that scientific name.',
              'invalid-argument' =>
                'Enter a scientific name with genus and species.',
              _ => 'IUCN lookup is unavailable right now. Try again shortly.',
            }
          : 'IUCN lookup is unavailable. Check your connection and try again.';
      setState(() {
        _error = message;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = _signedInUser;
    return Scaffold(
      backgroundColor: StrataColors.cream,
      appBar: AppBar(title: const Text('At Risk')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
        children: [
          Text(
            'Living species, current assessments',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 8),
          Text(
            'Look up a species by its scientific name and explore its latest '
            'IUCN Red List assessment.',
            style: Theme.of(context).textTheme.bodyLarge
                ?.copyWith(color: StrataColors.muted),
          ),
          const SizedBox(height: 20),
          TextField(
            controller: _nameController,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _lookup(),
            decoration: const InputDecoration(
              labelText: 'Scientific name',
              hintText: 'e.g. Panthera tigris',
              prefixIcon: Icon(Icons.search_rounded),
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _loading || user == null ? null : _lookup,
            icon: const Icon(Icons.travel_explore_rounded),
            label: const Text('Search IUCN'),
          ),
          if (user == null) ...[
            const SizedBox(height: 12),
            Card(
              child: ListTile(
                leading: const Icon(Icons.lock_outline_rounded),
                title: const Text('Sign in to search'),
                subtitle: const Text(
                  'IUCN lookups are available to signed-in Deep Time accounts.',
                ),
                trailing: TextButton(
                  onPressed: () => context.push('/sign-in?returnTo=/at-risk'),
                  child: const Text('Sign in'),
                ),
              ),
            ),
          ],
          if (_loading) ...[
            const SizedBox(height: 24),
            const Center(child: CircularProgressIndicator()),
          ],
          if (_error != null) ...[
            const SizedBox(height: 16),
            _MessageCard(message: _error!),
          ],
          if (_assessment case final assessment?) ...[
            const SizedBox(height: 20),
            _AssessmentCard(assessment: assessment),
          ],
          const SizedBox(height: 20),
          const Text(
            'Source: IUCN Red List of Threatened Species. Assessments include '
            'their publication date and source link; categories may change '
            'when new assessments are published.',
            style: TextStyle(fontSize: 12, color: StrataColors.muted),
          ),
        ],
      ),
    );
  }
}

class _AssessmentCard extends StatelessWidget {
  const _AssessmentCard({required this.assessment});

  final IucnAssessment assessment;

  @override
  Widget build(BuildContext context) {
    final threatened = const {'CR', 'EN', 'VU'}.contains(assessment.status);
    final categoryColor = switch (assessment.status) {
      'CR' => const Color(0xFFB3261E),
      'EN' => const Color(0xFFC45B18),
      'VU' => const Color(0xFF987000),
      'NT' => const Color(0xFF397A68),
      'LC' => const Color(0xFF34734A),
      _ => StrataColors.muted,
    };
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              assessment.commonName,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            Text(
              assessment.scientificName,
              style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                fontStyle: FontStyle.italic,
                color: StrataColors.muted,
              ),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Chip(
                  avatar: Icon(
                    threatened
                        ? Icons.warning_amber_rounded
                        : Icons.info_outline_rounded,
                    size: 18,
                    color: categoryColor,
                  ),
                  label: Text(
                    '${assessment.status} · ${assessment.statusLabel}',
                  ),
                  side: BorderSide(color: categoryColor.withValues(alpha: .4)),
                ),
                if (assessment.yearPublished != null)
                  Chip(label: Text('Assessment ${assessment.yearPublished}')),
                if (assessment.scope != null)
                  Chip(label: Text(assessment.scope!)),
              ],
            ),
            if (!threatened)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                  'This assessment does not place the species in the '
                  'threatened categories CR, EN, or VU.',
                ),
              ),
            if (assessment.taxonomy.isNotEmpty)
              _DetailSection(
                title: 'Classification',
                items: assessment.taxonomy,
              ),
            if (assessment.populationTrend != null)
              _DetailSection(
                title: 'Population trend',
                items: [assessment.populationTrend!],
              ),
            if (assessment.habitats.isNotEmpty)
              _DetailSection(title: 'Habitat', items: assessment.habitats),
            if (assessment.threats.isNotEmpty)
              _DetailSection(title: 'Threats', items: assessment.threats),
            if (assessment.conservationActions.isNotEmpty)
              _DetailSection(
                title: 'Conservation actions',
                items: assessment.conservationActions,
              ),
            if (assessment.criteria != null)
              _DetailSection(
                title: 'Assessment criteria',
                items: [assessment.criteria!],
              ),
            if (assessment.assessmentDate != null)
              Text(
                'Assessment date: ${assessment.assessmentDate}',
                style: const TextStyle(color: StrataColors.muted, fontSize: 12),
              ),
            const Divider(height: 24),
            const Text(
              'IUCN Red List of Threatened Species',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            SelectableText(
              assessment.assessmentUrl,
              style: const TextStyle(
                color: StrataColors.brown,
                fontSize: 12,
                decoration: TextDecoration.underline,
              ),
            ),
            if (assessment.citation.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                assessment.citation,
                style: const TextStyle(fontSize: 12, color: StrataColors.muted),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DetailSection extends StatelessWidget {
  const _DetailSection({required this.title, required this.items});

  final String title;
  final List<String> items;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        for (final item in items) Text('• $item'),
      ],
    ),
  );
}

class _MessageCard extends StatelessWidget {
  const _MessageCard({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) => Card(
    color: const Color(0xFFFFE8E3),
    child: Padding(padding: const EdgeInsets.all(14), child: Text(message)),
  );
}
