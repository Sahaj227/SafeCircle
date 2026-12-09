import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../app/glass_effects.dart';
import '../auth/data/auth_repository.dart';
import '../auth/models/auth_user.dart';
import '../profile/data/profile_repository.dart';
import '../profile/models/emergency_contact.dart';
import '../profile/models/user_profile.dart';

class IdentityScreen extends StatelessWidget {
  const IdentityScreen({
    required this.authRepository,
    required this.profileRepository,
    super.key,
  });

  final AuthRepository authRepository;
  final ProfileRepository profileRepository;

  @override
  Widget build(BuildContext context) => StreamBuilder<AuthUser?>(
    stream: authRepository.watchAuthState(),
    initialData: authRepository.getCurrentUser(),
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return const _MessageScreen(message: 'Could not check your sign-in status.');
      }
      if (!snapshot.hasData) {
        return _AuthForm(authRepository: authRepository);
      }
      return _ProfileHome(
        user: snapshot.data!,
        authRepository: authRepository,
        profileRepository: profileRepository,
      );
    },
  );
}

class _AuthForm extends StatefulWidget {
  const _AuthForm({required this.authRepository});

  final AuthRepository authRepository;

  @override
  State<_AuthForm> createState() => _AuthFormState();
}

class _AuthFormState extends State<_AuthForm> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _registering = false;
  bool _busy = false;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      if (_registering) {
        await widget.authRepository.register(
          email: _emailController.text,
          password: _passwordController.text,
        );
      } else {
        await widget.authRepository.login(
          email: _emailController.text,
          password: _passwordController.text,
        );
      }
    } on FirebaseAuthException catch (error) {
      _showMessage(_authErrorMessage(error));
    } catch (_) {
      _showMessage('Could not complete sign-in. Check your connection and try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _authErrorMessage(FirebaseAuthException error) => switch (error.code) {
    'email-already-in-use' => 'An account already uses that email.',
    'invalid-email' => 'Enter a valid email address.',
    'weak-password' => 'Choose a stronger password.',
    'user-not-found' || 'wrong-password' || 'invalid-credential' =>
      'Email or password is incorrect.',
    _ => 'Could not complete sign-in. Check your details and try again.',
  };

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.transparent,
    appBar: AppBar(
      title: const Text('SafeCircle'),
      backgroundColor: const Color(0xEE0D2B35),
      foregroundColor: Colors.white,
      elevation: 0,
    ),
    body: GlassBackdrop(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: GlassPanel(
              child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  _registering ? 'Create your account' : 'Welcome back',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                const Text('Sign in to manage your SafeCircle profile.'),
                const SizedBox(height: 24),
                TextFormField(
                  controller: _emailController,
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.email],
                  decoration: const InputDecoration(labelText: 'Email'),
                  validator: (value) =>
                      value == null || !value.contains('@') ? 'Enter a valid email.' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _passwordController,
                  obscureText: true,
                  autofillHints: _registering
                      ? const [AutofillHints.newPassword]
                      : const [AutofillHints.password],
                  decoration: const InputDecoration(labelText: 'Password'),
                  validator: (value) => value == null || value.length < 6
                      ? 'Use at least 6 characters.'
                      : null,
                ),
                const SizedBox(height: 20),
                CursorInteractive(
                  enabled: !_busy,
                  child: FilledButton(
                    onPressed: _busy ? null : _submit,
                    child: Text(_busy ? 'Please wait…' : _registering ? 'Create account' : 'Sign in'),
                  ),
                ),
                CursorInteractive(
                  enabled: !_busy,
                  child: TextButton(
                    onPressed: _busy ? null : () => setState(() => _registering = !_registering),
                    child: Text(
                      _registering ? 'Already have an account? Sign in' : 'Create an account',
                    ),
                  ),
                ),
                if (!_registering)
                  CursorInteractive(
                    enabled: !_busy,
                    child: TextButton(
                      onPressed: _busy ? null : _sendPasswordReset,
                      child: const Text('Forgot password?'),
                    ),
                  ),
              ],
            ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Future<void> _sendPasswordReset() async {
    final email = _emailController.text.trim();
    if (!email.contains('@')) {
      _showMessage('Enter your email first, then choose Forgot password.');
      return;
    }
    setState(() => _busy = true);
    try {
      await widget.authRepository.sendPasswordReset(email);
      _showMessage('If an account uses that email, a reset link will be sent.');
    } catch (_) {
      _showMessage('Could not send the reset link. Check your connection and try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}

class _ProfileHome extends StatefulWidget {
  const _ProfileHome({
    required this.user,
    required this.authRepository,
    required this.profileRepository,
  });

  final AuthUser user;
  final AuthRepository authRepository;
  final ProfileRepository profileRepository;

  @override
  State<_ProfileHome> createState() => _ProfileHomeState();
}

class _ProfileHomeState extends State<_ProfileHome> {
  final _nameController = TextEditingController();
  final _localeController = TextEditingController();
  late final Stream<List<EmergencyContact>> _emergencyContactsStream;
  bool _loading = true;
  bool _saving = false;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _emergencyContactsStream = widget.profileRepository.watchEmergencyContacts();
    _loadProfile();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _localeController.dispose();
    super.dispose();
  }

  Future<void> _loadProfile() async {
    setState(() {
      _loadError = null;
      _loading = true;
    });
    try {
      final profile = await widget.profileRepository.getProfile();
      if (profile != null) {
        _nameController.text = profile.displayName;
        _localeController.text = profile.preferredLocale ?? '';
      }
    } catch (_) {
      _loadError = 'Could not load your profile. Check your connection and try again.';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _saveProfile() async {
    setState(() => _saving = true);
    try {
      await widget.profileRepository.updateProfile(
        UserProfile(
          userId: widget.user.id,
          displayName: _nameController.text,
          preferredLocale: _localeController.text.trim().isEmpty
              ? null
              : _localeController.text.trim(),
        ),
      );
      _showMessage('Profile saved.');
    } catch (_) {
      _showMessage('Could not save your profile. Check your connection and try again.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.transparent,
    appBar: AppBar(
      title: const Text('Your SafeCircle'),
      backgroundColor: const Color(0xEE0D2B35),
      foregroundColor: Colors.white,
      elevation: 0,
      actions: [
        CursorInteractive(
          child: IconButton(
            tooltip: 'Sign out',
            onPressed: widget.authRepository.logout,
            icon: const Icon(Icons.logout),
          ),
        ),
      ],
    ),
    body: GlassBackdrop(
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : Padding(
              padding: const EdgeInsets.all(14),
              child: GlassPanel(
                padding: EdgeInsets.zero,
                child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Text(widget.user.email, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 20),
              if (_loadError != null) ...[
                Text(_loadError!),
                Align(
                  alignment: Alignment.centerLeft,
                  child: CursorInteractive(
                    child: TextButton(onPressed: _loadProfile, child: const Text('Try again')),
                  ),
                ),
              ],
              TextField(
                controller: _nameController,
                decoration: const InputDecoration(labelText: 'Display name'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _localeController,
                decoration: const InputDecoration(
                  labelText: 'Preferred language tag',
                  hintText: 'For example, en or hi',
                ),
              ),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerLeft,
                child: CursorInteractive(
                  enabled: !_saving,
                  child: FilledButton(
                    onPressed: _saving ? null : _saveProfile,
                    child: Text(_saving ? 'Saving…' : 'Save profile'),
                  ),
                ),
              ),
              const Divider(height: 36),
              Row(
                children: [
                  Expanded(
                    child: Text('Emergency contacts', style: Theme.of(context).textTheme.titleLarge),
                  ),
                  CursorInteractive(
                    child: IconButton(
                      tooltip: 'Add contact',
                      onPressed: _addContact,
                      icon: const Icon(Icons.add),
                    ),
                  ),
                ],
              ),
              StreamBuilder<List<EmergencyContact>>(
                stream: _emergencyContactsStream,
                builder: (context, snapshot) {
                  if (snapshot.hasError) return const Text('Could not load emergency contacts.');
                  if (!snapshot.hasData) {
                    return const Padding(
                      padding: EdgeInsets.all(20),
                      child: Center(child: CircularProgressIndicator()),
                    );
                  }
                  if (snapshot.data!.isEmpty) {
                    return const Text('Add someone you trust as an emergency contact.');
                  }
                  return Column(
                    children: snapshot.data!
                        .map((contact) => ListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(contact.name),
                              subtitle: Text(contact.phoneNumber),
                              trailing: CursorInteractive(
                                child: IconButton(
                                  tooltip: 'Delete ${contact.name}',
                                  onPressed: () => _deleteContact(contact),
                                  icon: const Icon(Icons.delete_outline),
                                ),
                              ),
                            ))
                        .toList(),
                  );
                },
              ),
            ],
                ),
              ),
            ),
    ),
  );

  Future<void> _addContact() async {
    final formKey = GlobalKey<FormState>();
    final name = TextEditingController();
    final phone = TextEditingController();
    final contact = await showDialog<EmergencyContact>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Add emergency contact'),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: name,
                decoration: const InputDecoration(labelText: 'Name'),
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Enter a name.'
                    : null,
              ),
              TextFormField(
                controller: phone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Phone number'),
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Enter a phone number.'
                    : null,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              if (formKey.currentState!.validate()) {
                Navigator.pop(
                  context,
                  EmergencyContact(id: '', name: name.text, phoneNumber: phone.text),
                );
              }
            },
            child: const Text('Add'),
          ),
        ],
      ),
    );
    name.dispose();
    phone.dispose();
    if (contact == null) return;
    try {
      await widget.profileRepository.saveEmergencyContact(contact);
    } catch (_) {
      _showMessage('Could not save the contact. Check your connection and try again.');
    }
  }

  Future<void> _deleteContact(EmergencyContact contact) async {
    try {
      await widget.profileRepository.deleteEmergencyContact(contact.id);
    } catch (_) {
      _showMessage('Could not delete the contact. Check your connection and try again.');
    }
  }
}

class _MessageScreen extends StatelessWidget {
  const _MessageScreen({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.transparent,
    appBar: AppBar(
      title: const Text('SafeCircle'),
      backgroundColor: const Color(0xEE0D2B35),
      foregroundColor: Colors.white,
      elevation: 0,
    ),
    body: GlassBackdrop(
      child: Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(message))),
    ),
  );
}
