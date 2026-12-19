import 'package:material_ui/material_ui.dart';

import '../../theme/strata_theme.dart';

class TimelineSourceSheet extends StatelessWidget {
  const TimelineSourceSheet({super.key});

  static const sources = <_TimelineSource>[
    _TimelineSource(
      name: 'International Commission on Stratigraphy',
      version: 'Live chart; version shown in the app',
      url: 'https://stratigraphy.org/chart/',
      role: 'Authority for the consensus period boundaries and chart colors.',
    ),
    _TimelineSource(
      name: 'Geologic Time Scale 2020',
      version: 'Gradstein, Ogg et al. (2020)',
      url: 'https://doi.org/10.1016/C2020-1-02369-3',
      role: 'Scholarly synthesis behind most numerical boundaries on the ICS chart.',
    ),
    _TimelineSource(
      name: 'U.S. Geological Survey: Divisions of Geologic Time',
      version: 'General Information Product 141, v3.0 (2024)',
      url: 'https://doi.org/10.3133/gip141',
      role: 'Independent public reference for broad period names and approximate ages.',
    ),
    _TimelineSource(
      name: 'Macrostrat',
      version: 'API v2',
      url: 'https://www.macrostrat.org/docs/data-services',
      role: 'Formation and rock-unit age context; local formation dates can differ from period-wide boundaries.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Timeline sources',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 6),
            const Text(
              'Lost Worlds uses one consensus timeline. ICS supplies the period boundaries; the other sources provide scientific context and cross-checks, not competing clocks.',
              style: TextStyle(color: StrataColors.muted, height: 1.4),
            ),
            const SizedBox(height: 12),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: sources.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final source = sources[index];
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          source.name,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        Text(
                          source.version,
                          style: const TextStyle(
                            color: StrataColors.muted,
                            fontSize: 12,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(source.role, style: const TextStyle(height: 1.35)),
                        const SizedBox(height: 4),
                        SelectableText(
                          source.url,
                          style: const TextStyle(
                            color: StrataColors.brown,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TimelineSource {
  const _TimelineSource({
    required this.name,
    required this.version,
    required this.url,
    required this.role,
  });

  final String name;
  final String version;
  final String url;
  final String role;
}
