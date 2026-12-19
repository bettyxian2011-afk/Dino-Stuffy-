import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

class TaxonReview {
  const TaxonReview({required this.status, this.notes = ''});

  final String status;
  final String notes;

  factory TaxonReview.fromJson(Map<String, dynamic> json) => TaxonReview(
    status: json['status'] as String,
    notes: json['notes'] as String? ?? '',
  );
}

/// Per-user review notes. This never edits canonical `taxa/{id}` documents.
abstract interface class TaxonReviewRepository {
  Future<Map<String, TaxonReview>> getReviews();

  Future<void> saveReview({
    required String taxonId,
    required String status,
    required String notes,
  });
}

class FirestoreTaxonReviewRepository implements TaxonReviewRepository {
  FirestoreTaxonReviewRepository({
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
  }) : _db = firestore ?? FirebaseFirestore.instance,
       _auth = auth ?? FirebaseAuth.instance;

  final FirebaseFirestore _db;
  final FirebaseAuth _auth;

  CollectionReference<Map<String, dynamic>> _reviewsForUser() {
    final user = _auth.currentUser;
    if (user == null) throw StateError('Sign in to save review progress.');
    return _db.collection('users').doc(user.uid).collection('taxonReviews');
  }

  @override
  Future<Map<String, TaxonReview>> getReviews() async {
    if (_auth.currentUser == null) return const {};
    final snapshot = await _reviewsForUser().get();
    return {
      for (final doc in snapshot.docs) doc.id: TaxonReview.fromJson(doc.data()),
    };
  }

  @override
  Future<void> saveReview({
    required String taxonId,
    required String status,
    required String notes,
  }) async {
    if (!const {'checked', 'needs-correction'}.contains(status)) {
      throw ArgumentError.value(status, 'status');
    }
    await _reviewsForUser().doc(taxonId).set({
      'status': status,
      'notes': notes.trim(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }
}
