import 'package:flutter/material.dart';

import '../features/auth/data/auth_repository.dart';
import '../features/identity/identity_screen.dart';
import '../features/profile/data/profile_repository.dart';
import 'theme.dart';

class SafeCircleApp extends StatelessWidget {
  const SafeCircleApp({
    super.key,
    this.authRepository,
    this.profileRepository,
  });

  final AuthRepository? authRepository;
  final ProfileRepository? profileRepository;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SafeCircle',
      theme: buildAppTheme(),
      home: authRepository == null || profileRepository == null
          ? Scaffold(
              appBar: AppBar(title: const Text('SafeCircle')),
              body: const Center(child: Text('Development build')),
            )
          : IdentityScreen(
              authRepository: authRepository!,
              profileRepository: profileRepository!,
            ),
    );
  }
}
