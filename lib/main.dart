import 'package:flutter/widgets.dart';

import 'app/app.dart';
import 'firebase/firebase_config.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await FirebaseConfig.initialize();
  runApp(const SafeCircleApp());
}
