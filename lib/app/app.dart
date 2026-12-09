import 'package:flutter/material.dart';

import '../data/datasources/firebase_api.dart';
import '../features/auth/data/firebase_auth_repository.dart';
import '../firebase/firebase_config.dart';
import 'router.dart';
import 'theme.dart';

class SafeCircleApp extends StatelessWidget {
  const SafeCircleApp({super.key, required this.ready, required this.demo});
  final bool ready;
  final bool demo;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'SafeCircle',
    theme: buildAppTheme(),
    debugShowCheckedModeBanner: false,
    home: ready
        ? SessionRouter(
            auth: FirebaseAuthRepository(auth: FirebaseConfig.auth),
            api: FirebaseApi(
              firestore: FirebaseConfig.firestore,
              functions: FirebaseConfig.functions,
            ),
            demo: demo,
          )
        : const SetupScreen(),
  );
}

class SetupScreen extends StatelessWidget {
  const SetupScreen({super.key});

  @override
  Widget build(BuildContext context) => const Scaffold(
    body: SafeArea(
      child: Center(
        child: Padding(
          padding: EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.shield_outlined, size: 56, color: teal),
              SizedBox(height: 16),
              Text(
                'SafeCircle',
                style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
              ),
              SizedBox(height: 8),
              Text(
                'Firebase setup required',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              SizedBox(height: 8),
              Text(
                'Connect the demo emulators or configure your Firebase project to sign in.',
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
