import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';

import '../../config/strata_config.dart';
import '../../firebase_options.dart';

/// Optional Firebase startup. Missing FlutterFire config must not crash the app.
class FirebaseBootstrap {
  FirebaseBootstrap._();

  /// True when [DefaultFirebaseOptions.currentPlatform] returns real options.
  static bool get hasGeneratedOptions {
    try {
      DefaultFirebaseOptions.currentPlatform;
      return true;
    } on UnsupportedError {
      return false;
    }
  }

  /// Creates the default Firebase app when options exist.
  ///
  /// Returns `null` when FlutterFire has not been run, the platform is
  /// unsupported, or native plugins are unavailable (widget tests).
  static Future<FirebaseApp?> constructFirebase() async {
    try {
      if (Firebase.apps.isNotEmpty) {
        return Firebase.app();
      }
      if (!hasGeneratedOptions) {
        debugPrint(
          'StrataServices: Firebase options missing. Using local repositories.',
        );
        return null;
      }
      final configuredOptions = DefaultFirebaseOptions.currentPlatform;
      final options = StrataConfig.useFirebaseEmulators
          ? configuredOptions.copyWith(projectId: 'demo-strata-local')
          : configuredOptions;
      final app = await Firebase.initializeApp(options: options);
      debugPrint('StrataServices: Firebase initialized (${options.projectId})');
      return app;
    } on UnsupportedError catch (e) {
      debugPrint(
        'StrataServices: Firebase options missing ($e). Using local repositories.',
      );
      return null;
    } catch (e) {
      debugPrint(
        'StrataServices: Firebase init skipped ($e). Using local repositories.',
      );
      return null;
    }
  }

  static Future<bool> initialize() async {
    final app = await constructFirebase();
    if (app != null && StrataConfig.useFirebaseEmulators) {
      final host = _emulatorHost;
      try {
        await FirebaseAuth.instanceFor(app: app).useAuthEmulator(host, 9099);
        FirebaseFirestore.instanceFor(app: app)
            .useFirestoreEmulator(host, 8080);
        FirebaseFunctions.instanceFor(
          app: app,
          region: 'us-central1',
        ).useFunctionsEmulator(host, 5001);
        await FirebaseStorage.instanceFor(app: app)
            .useStorageEmulator(host, 9199);
        debugPrint(
          'StrataServices: Firebase emulators at $host (demo-strata-local)',
        );
      } catch (error) {
        debugPrint('StrataServices: emulator setup skipped ($error)');
      }
    }
    return app != null;
  }

  static String get _emulatorHost {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return '10.0.2.2';
    }
    return '127.0.0.1';
  }

  /// True when a default Firebase app exists (native plugins available).
  static bool get isAppReady {
    try {
      return Firebase.apps.isNotEmpty;
    } catch (_) {
      return false;
    }
  }
}
