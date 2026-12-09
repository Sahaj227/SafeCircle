import 'package:flutter/material.dart';
import '../core/widgets/screen_widgets.dart';
import '../data/datasources/firebase_api.dart';
import '../features/auth/data/firebase_auth_repository.dart';
import '../features/auth/models/auth_user.dart';
import '../features/auth/screens/auth_screen.dart';
import '../features/profile/data/firebase_profile_repository.dart';
import '../features/profile/models/user_profile.dart';
import '../features/profile/screens/profile_screen.dart';
import 'session_home.dart';

class SessionRouter extends StatefulWidget {
  const SessionRouter({
    super.key,
    required this.auth,
    required this.api,
    required this.demo,
  });
  final FirebaseAuthRepository auth;
  final FirebaseApi api;
  final bool demo;
  @override
  State<SessionRouter> createState() => _SessionRouterState();
}

class _SessionRouterState extends State<SessionRouter> {
  late final _sessions = widget.auth.watchAuthState();
  bool _connecting = false;
  @override
  Widget build(BuildContext context) => StreamBuilder<AuthUser?>(
    stream: _sessions,
    builder: (context, state) {
      if (state.hasError) {
        return Scaffold(body: Center(child: LoadError(state.error!)));
      }
      if (state.connectionState == ConnectionState.waiting) {
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      }
      final user = state.data;
      if (user == null) {
        if (widget.demo) return AuthScreen(auth: widget.auth, demo: true);
        return Scaffold(
          body: Center(
            child: FilledButton(
              onPressed: _connecting
                  ? null
                  : () async {
                      setState(() => _connecting = true);
                      await runAction(context, () async {
                        await widget.auth.auth.signInAnonymously();
                      });
                      if (mounted) setState(() => _connecting = false);
                    },
              child: Text(_connecting ? 'Connecting…' : 'Set up SafeCircle'),
            ),
          ),
        );
      }
      return _ProfileGate(
        key: ValueKey(user.id),
        user: user,
        auth: widget.auth,
        api: widget.api,
        demo: widget.demo,
      );
    },
  );
}

class _ProfileGate extends StatefulWidget {
  const _ProfileGate({
    super.key,
    required this.user,
    required this.auth,
    required this.api,
    required this.demo,
  });
  final AuthUser user;
  final FirebaseAuthRepository auth;
  final FirebaseApi api;
  final bool demo;
  @override
  State<_ProfileGate> createState() => _ProfileGateState();
}

class _ProfileGateState extends State<_ProfileGate> {
  late final _profile = FirebaseProfileRepository(
    widget.api,
    widget.user.id,
    local: !widget.demo,
  );
  Stream<UserProfile?> _localProfile() => _profile.getProfile().asStream();
  late Stream<UserProfile?> _profileStream = widget.demo
      ? _profile.watchProfile()
      : _localProfile();

  @override
  Widget build(BuildContext context) => StreamBuilder<UserProfile?>(
    stream: _profileStream,
    builder: (context, state) {
      if (state.hasError) {
        return Scaffold(
          appBar: AppBar(
            title: const Text('SafeCircle'),
            actions: [
              TextButton(
                onPressed: widget.auth.logout,
                child: const Text('Sign out'),
              ),
            ],
          ),
          body: Center(child: LoadError(state.error!)),
        );
      }
      if (state.connectionState == ConnectionState.waiting) {
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      }
      final profile = state.data;
      if (profile == null) {
        return Scaffold(
          appBar: AppBar(
            title: const Text('SafeCircle'),
            actions: [
              TextButton(
                onPressed: widget.auth.logout,
                child: const Text('Sign out'),
              ),
            ],
          ),
          body: ProfileForm(
            user: widget.user,
            local: !widget.demo,
            save: (profile) async {
              await _profile.registerProfile(profile);
              if (!widget.demo && mounted) {
                setState(() => _profileStream = _localProfile());
              }
            },
          ),
        );
      }
      return SessionHome(
        user: widget.user,
        profile: profile,
        profileRepo: _profile,
        auth: widget.auth,
        api: widget.api,
        demo: widget.demo,
      );
    },
  );
}
