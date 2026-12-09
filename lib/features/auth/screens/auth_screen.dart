import 'package:flutter/material.dart';

import '../../../app/theme.dart';
import '../../../core/widgets/screen_widgets.dart';
import '../data/auth_repository.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key, required this.auth, required this.demo});
  final AuthRepository auth;
  final bool demo;
  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _registered = true;
  bool _busy = false;
  bool _obscure = true;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit({bool reset = false}) async {
    final email = _email.text.trim();
    if (!email.contains('@') || (!reset && _password.text.length < 6)) {
      showNotice(
        context,
        reset
            ? 'Enter your email first.'
            : 'Enter a valid email and at least six password characters.',
      );
      return;
    }
    setState(() => _busy = true);
    await runAction(context, () async {
      if (reset) {
        await widget.auth.sendPasswordReset(email);
        if (mounted) {
          showNotice(
            context,
            'If an account exists, a reset link was requested.',
          );
        }
      } else if (_registered) {
        await widget.auth.login(email: email, password: _password.text);
      } else {
        await widget.auth.register(email: email, password: _password.text);
      }
    });
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: ScreenList(
        children: [
          const SizedBox(height: 28),
          const Align(
            alignment: Alignment.centerLeft,
            child: CircleAvatar(
              radius: 27,
              backgroundColor: softTeal,
              foregroundColor: teal,
              child: Icon(Icons.shield_outlined, size: 30),
            ),
          ),
          Text('SafeCircle', style: Theme.of(context).textTheme.headlineMedium),
          Text(
            _registered
                ? 'Sign in to reach your safety circle.'
                : 'Create your SafeCircle account.',
          ),
          if (widget.demo)
            const InfoCard(
              title: 'Demo mode',
              body: 'Use synthetic accounts and simulated alerts.',
              icon: Icons.science_outlined,
            ),
          TextField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            decoration: const InputDecoration(labelText: 'Email'),
          ),
          TextField(
            controller: _password,
            obscureText: _obscure,
            decoration: InputDecoration(
              labelText: 'Password',
              suffixIcon: IconButton(
                tooltip: _obscure ? 'Show password' : 'Hide password',
                onPressed: () => setState(() => _obscure = !_obscure),
                icon: Icon(
                  _obscure
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                ),
              ),
            ),
          ),
          FilledButton(
            onPressed: _busy ? null : _submit,
            child: Text(
              _busy
                  ? 'Working…'
                  : _registered
                  ? 'Sign in'
                  : 'Create account',
            ),
          ),
          if (_registered)
            TextButton(
              onPressed: _busy ? null : () => _submit(reset: true),
              child: const Text('Reset password'),
            ),
          TextButton(
            onPressed: _busy
                ? null
                : () => setState(() => _registered = !_registered),
            child: Text(
              _registered ? 'Create a SafeCircle account' : 'Back to sign in',
            ),
          ),
        ],
      ),
    ),
  );
}
