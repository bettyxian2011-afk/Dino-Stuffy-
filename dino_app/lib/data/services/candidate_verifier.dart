import 'dart:typed_data';

import '../../models/identify_evidence.dart';
import 'gemini_vision_service.dart';

abstract interface class CandidateVerifier {
  Future<CandidateVerificationResponse> verify({
    required Uint8List imageBytes,
    required String mimeType,
    required List<Map<String, Object?>> candidateEvidence,
  });
}

class GeminiCandidateVerifier implements CandidateVerifier {
  const GeminiCandidateVerifier(this._vision);

  final GeminiVisionService _vision;

  @override
  Future<CandidateVerificationResponse> verify({
    required Uint8List imageBytes,
    required String mimeType,
    required List<Map<String, Object?>> candidateEvidence,
  }) => _vision.verifyCandidates(
    jpegBytes: imageBytes,
    mimeType: mimeType,
    candidateEvidence: candidateEvidence,
  );
}
