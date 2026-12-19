/// A source attached to a curated timeline or taxon claim.
class ScientificSource {
  const ScientificSource({
    required this.name,
    required this.url,
    required this.kind,
    this.note = '',
  });

  final String name;
  final String url;
  final String kind;
  final String note;

  factory ScientificSource.fromJson(Map<String, dynamic> json) =>
      ScientificSource(
        name: json['name'] as String,
        url: json['url'] as String,
        kind: json['kind'] as String,
        note: json['note'] as String? ?? '',
      );

  Map<String, dynamic> toJson() => {
    'name': name,
    'url': url,
    'kind': kind,
    if (note.isNotEmpty) 'note': note,
  };
}
