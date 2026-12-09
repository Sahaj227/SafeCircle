import 'package:flutter/material.dart';

final Map<String, WidgetBuilder> appRoutes = {
  '/': (context) => Scaffold(
    appBar: AppBar(title: const Text('SafeCircle')),
    body: const Center(child: Text('Development build')),
  ),
};
