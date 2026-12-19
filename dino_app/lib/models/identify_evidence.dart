/// Classification labels emitted by the preliminary image assessment.
/// Multiple labels are allowed when the specimen is ambiguous.
enum SpecimenClass {
  sharkTeeth,
  otherTeeth,
  completeBones,
  boneFragments,
  traceFossils,
  invertebrateFossils,
  plantFossils,
  unidentifiedFossils,
  sedimentaryRocks,
  igneousRocks,
  metamorphicRocks,
  minerals,
  modernBiological,
  pseudofossils,
  unknownObjects;

  String get wireValue => switch (this) {
    SpecimenClass.sharkTeeth => 'shark_teeth',
    SpecimenClass.otherTeeth => 'other_teeth',
    SpecimenClass.completeBones => 'complete_bones',
    SpecimenClass.boneFragments => 'bone_fragments',
    SpecimenClass.traceFossils => 'trace_fossils',
    SpecimenClass.invertebrateFossils => 'invertebrate_fossils',
    SpecimenClass.plantFossils => 'plant_fossils',
    SpecimenClass.unidentifiedFossils => 'unidentified_fossils',
    SpecimenClass.sedimentaryRocks => 'sedimentary_rocks',
    SpecimenClass.igneousRocks => 'igneous_rocks',
    SpecimenClass.metamorphicRocks => 'metamorphic_rocks',
    SpecimenClass.minerals => 'minerals',
    SpecimenClass.modernBiological => 'modern_biological',
    SpecimenClass.pseudofossils => 'pseudofossils',
    SpecimenClass.unknownObjects => 'unknown_objects',
  };

  static SpecimenClass? fromWire(String value) {
    for (final item in values) {
      if (item.wireValue == value) return item;
    }
    return null;
  }

  bool get isFossil => switch (this) {
    SpecimenClass.sharkTeeth ||
    SpecimenClass.otherTeeth ||
    SpecimenClass.completeBones ||
    SpecimenClass.boneFragments ||
    SpecimenClass.traceFossils ||
    SpecimenClass.invertebrateFossils ||
    SpecimenClass.plantFossils ||
    SpecimenClass.unidentifiedFossils => true,
    _ => false,
  };
}

enum VerificationStatus {
  verified,
  mixed,
  inconclusive,
  unavailable,
  notApplicable,
}

class CandidateVerification {
  const CandidateVerification({
    required this.name,
    required this.supportedName,
    required this.supportedRank,
    required this.supportingEvidence,
    required this.contradictions,
    required this.unknownEvidence,
    required this.status,
  });

  final String name;
  final String supportedName;
  final String supportedRank;
  final List<String> supportingEvidence;
  final List<String> contradictions;
  final List<String> unknownEvidence;
  final VerificationStatus status;
}

class IdentifyCitation {
  const IdentifyCitation({
    required this.source,
    required this.url,
    this.recordId,
  });

  final String source;
  final String url;
  final String? recordId;
}
