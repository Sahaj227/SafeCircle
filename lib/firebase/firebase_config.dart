import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import 'firebase_options.dart';

abstract final class FirebaseConfig {
  static Future<void> initialize() async {
    const useEmulators = bool.fromEnvironment('SAFECIRCLE_FIREBASE_EMULATORS');
    if (!kDebugMode || !useEmulators) return;

    const configuredHost = String.fromEnvironment('SAFECIRCLE_FIREBASE_HOST');
    final defaultHost = defaultTargetPlatform == TargetPlatform.android
        ? '10.0.2.2'
        : 'localhost';
    final host = configuredHost.isEmpty ? defaultHost : configuredHost;

    await Firebase.initializeApp(demoProjectId: emulatorProjectId);
    await FirebaseAuth.instance.useAuthEmulator(host, 9099);
    FirebaseFirestore.instance.settings = const Settings(
      persistenceEnabled: false,
    );
    FirebaseFirestore.instance.useFirestoreEmulator(host, 8080);
    FirebaseFunctions.instance.useFunctionsEmulator(host, 5001);
  }
}
