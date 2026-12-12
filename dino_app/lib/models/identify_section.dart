/// What the user says they are photographing.
///
/// Each section has its own identifier; nothing tries to guess the section.
enum IdentifySection {
  fossil(
    label: 'Fossil',
    noun: 'a fossil',
    tip: 'Tip: include a coin or scale bar for size',
  ),
  rock(
    label: 'Rock',
    noun: 'a rock',
    tip: 'Tip: get close enough to see the grains',
  ),
  sharkTooth(
    label: 'Shark tooth',
    noun: 'a shark tooth',
    tip: 'Tip: lay it flat and show the root and both edges',
  ),
  footprint(
    label: 'Footprint',
    noun: 'a footprint',
    tip: 'Tip: shoot straight down with light from the side',
  );

  const IdentifySection({
    required this.label,
    required this.noun,
    required this.tip,
  });

  final String label;

  /// Reads naturally after "This may not be …".
  final String noun;
  final String tip;

  static IdentifySection? fromWire(String? raw) => switch (raw) {
    'fossil' => fossil,
    'rock' => rock,
    'shark_tooth' => sharkTooth,
    'footprint' => footprint,
    _ => null,
  };
}
