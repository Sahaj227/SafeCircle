import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import 'firebase_options.dart';

abstract final class FirebaseConfig {
  static const demo =
      kDebugMode && bool.fromEnvironment('SAFECIRCLE_FIREBASE_EMULATORS');

  static late final FirebaseApp _app;
  static FirebaseAuth get auth => FirebaseAuth.instanceFor(app: _app);
  static FirebaseFirestore get firestore =>
      FirebaseFirestore.instanceFor(app: _app);
  static FirebaseFunctions get functions =>
      FirebaseFunctions.instanceFor(app: _app);

  static Future<void> initialize() async {
    if (demo) {
      final platform = defaultTargetPlatform == TargetPlatform.android
          ? 'android'
          : 'ios';
      try {
        // Firestore's platform delegate requires a default app before it can bind a secondary app.
        _app = await Firebase.initializeApp(
          options: FirebaseOptions(
            apiKey: 'ADemoProjectApiKey000000000000000000000',
            appId: '1:1:$platform:1',
            messagingSenderId: '1',
            projectId: emulatorProjectId,
          ),
        );
      } on FirebaseException catch (error) {
        if (error.code != 'duplicate-app') rethrow;
        _app = await Firebase.initializeApp(demoProjectId: emulatorProjectId);
      }
      const configuredHost = String.fromEnvironment('SAFECIRCLE_FIREBASE_HOST');
      final defaultHost = defaultTargetPlatform == TargetPlatform.android
          ? '10.0.2.2'
          : 'localhost';
      final host = configuredHost.isEmpty ? defaultHost : configuredHost;
      await auth.useAuthEmulator(host, 9099);
      firestore.settings = const Settings(persistenceEnabled: false);
      firestore.useFirestoreEmulator(host, 8080);
      functions.useFunctionsEmulator(host, 5001);
      return;
    }

    const apiKey = String.fromEnvironment('SAFECIRCLE_FIREBASE_API_KEY');
    const appId = String.fromEnvironment('SAFECIRCLE_FIREBASE_APP_ID');
    const sender = String.fromEnvironment(
      'SAFECIRCLE_FIREBASE_MESSAGING_SENDER_ID',
    );
    const project = String.fromEnvironment('SAFECIRCLE_FIREBASE_PROJECT_ID');
    if ([apiKey, appId, sender, project].every((value) => value.isNotEmpty)) {
      _app = await Firebase.initializeApp(
        options: const FirebaseOptions(
          apiKey: apiKey,
          appId: appId,
          messagingSenderId: sender,
          projectId: project,
        ),
      );
    } else {
      _app = await Firebase.initializeApp();
    }
    firestore.settings = const Settings(persistenceEnabled: false);
  }
}
