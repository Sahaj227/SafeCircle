import 'package:flutter/material.dart';

import 'router.dart';
import 'theme.dart';

class SafeCircleApp extends StatelessWidget {
  const SafeCircleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SafeCircle',
      theme: buildAppTheme(),
      routes: appRoutes,
    );
  }
}
