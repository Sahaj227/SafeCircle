import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/widgets.dart';

import 'app/app.dart';
import 'features/auth/data/firebase_auth_repository.dart';
import 'features/profile/data/firestore_profile_repository.dart';
import 'firebase/firebase_config.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await FirebaseConfig.initialize();
  if (Firebase.apps.isEmpty) {
    runApp(const SafeCircleApp());
  } else {
    runApp(
      SafeCircleApp(
        authRepository: FirebaseAuthRepository(),
        profileRepository: FirestoreProfileRepository(),
      ),
    );
  }
}
