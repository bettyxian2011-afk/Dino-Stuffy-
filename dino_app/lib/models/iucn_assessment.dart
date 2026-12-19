/// A compact, display-safe summary of the latest IUCN assessment.
/// The API token stays on the server and is never included in this model.
class IucnAssessment {
  const IucnAssessment({
    required this.scientificName,
    required this.commonName,
    required this.status,
    required this.statusLabel,
    required this.assessmentUrl,
    required this.citation,
    this.taxonomy = const [],
    this.habitats = const [],
    this.threats = const [],
    this.conservationActions = const [],
    this.populationTrend,
    this.criteria,
    this.assessmentDate,
    this.yearPublished,
    this.scope,
  });

  final String scientificName;
  final String commonName;
  final String status;
  final String statusLabel;
  final List<String> taxonomy;
  final List<String> habitats;
  final List<String> threats;
  final List<String> conservationActions;
  final String? populationTrend;
  final String? criteria;
  final String? assessmentDate;
  final String? yearPublished;
  final String? scope;
  final String assessmentUrl;
  final String citation;

  factory IucnAssessment.fromJson(Map<String, dynamic> json) {
    List<String> strings(String key) =>
        (json[key] as List<dynamic>? ?? const []).whereType<String>().toList();

    String? optionalString(String key) {
      final value = json[key];
      return value is String && value.isNotEmpty ? value : null;
    }

    return IucnAssessment(
      scientificName: json['scientificName'] as String,
      commonName: json['commonName'] as String,
      status: json['status'] as String,
      statusLabel: json['statusLabel'] as String,
      taxonomy: strings('taxonomy'),
      habitats: strings('habitats'),
      threats: strings('threats'),
      conservationActions: strings('conservationActions'),
      populationTrend: optionalString('populationTrend'),
      criteria: optionalString('criteria'),
      assessmentDate: optionalString('assessmentDate'),
      yearPublished: optionalString('yearPublished'),
      scope: optionalString('scope'),
      assessmentUrl: json['assessmentUrl'] as String,
      citation: json['citation'] as String,
    );
  }
}
