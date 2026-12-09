import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'app/app.dart';
import 'firebase/firebase_config.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  var ready = true;
  try {
    await FirebaseConfig.initialize();
  } on FirebaseException catch (error) {
    if (kDebugMode) {
      debugPrint('Firebase startup failed (${error.plugin}/${error.code}).');
    }
    ready = false;
  }
  runApp(SafeCircleApp(ready: ready, demo: FirebaseConfig.demo));
}
