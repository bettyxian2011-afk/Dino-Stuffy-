import 'package:cloud_functions/cloud_functions.dart';

import '../../models/iucn_assessment.dart';

abstract class IucnRepository {
  Future<IucnAssessment> lookupSpecies(String scientificName);
}

/// Calls a Firebase callable function so the IUCN token is never shipped in
/// the Flutter client. The function requires a signed-in Firebase user.
class FirebaseIucnRepository implements IucnRepository {
  FirebaseIucnRepository({FirebaseFunctions? functions})
    : _functions = functions ?? FirebaseFunctions.instance;

  final FirebaseFunctions _functions;

  @override
  Future<IucnAssessment> lookupSpecies(String scientificName) async {
    final result = await _functions
        .httpsCallable(
          'lookupIucnSpecies',
          options: HttpsCallableOptions(timeout: const Duration(seconds: 30)),
        )
        .call<Map<String, dynamic>>({'scientificName': scientificName});
    return IucnAssessment.fromJson(result.data);
  }
}
