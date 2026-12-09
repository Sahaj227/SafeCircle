import 'package:flutter/material.dart';
import '../../../core/widgets/screen_widgets.dart';
import '../../auth/models/auth_user.dart';
import '../data/firebase_profile_repository.dart';
import '../models/emergency_contact.dart';
import '../models/user_profile.dart';

class ProfileForm extends StatefulWidget {
  const ProfileForm({
    super.key,
    required this.user,
    required this.save,
    this.initial,
    this.local = false,
  });
  final AuthUser user;
  final Future<void> Function(UserProfile) save;
  final UserProfile? initial;
  final bool local;
  @override
  State<ProfileForm> createState() => _ProfileFormState();
}

class _ProfileFormState extends State<ProfileForm> {
  late final _name = TextEditingController(text: widget.initial?.displayName);
  late final _email = TextEditingController(
    text: widget.initial?.email ?? widget.user.email,
  );
  late final _phone = TextEditingController(text: widget.initial?.phoneNumber);
  late final _info = TextEditingController(text: widget.initial?.emergencyInfo);
  late String _language = widget.initial?.preferredLocale ?? 'en';
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _phone.dispose();
    _info.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) {
      showNotice(context, 'Enter your name.');
      return;
    }
    if (widget.local &&
        !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(_email.text.trim())) {
      showNotice(context, 'Enter a valid email address.');
      return;
    }
    if (widget.local &&
        !RegExp(r'^\+?[0-9 ()-]{7,24}$').hasMatch(_phone.text.trim())) {
      showNotice(context, 'Enter a callback phone number.');
      return;
    }
    setState(() => _busy = true);
    await runAction(
      context,
      () => widget.save(
        UserProfile(
          userId: widget.user.id,
          displayName: _name.text.trim(),
          email: widget.local ? _email.text.trim() : widget.user.email,
          phoneNumber: _phone.text.trim(),
          emergencyInfo: _info.text.trim(),
          preferredLocale: _language,
        ),
      ),
    );
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => ScreenList(
    children: [
      Text(
        widget.initial == null ? 'Set up your profile' : 'Edit profile',
        style: Theme.of(context).textTheme.headlineMedium,
      ),
      if (!widget.local) Text(widget.user.email),
      TextField(
        controller: _name,
        maxLength: 80,
        decoration: const InputDecoration(labelText: 'Name'),
      ),
      if (widget.local)
        TextField(
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          decoration: const InputDecoration(labelText: 'Email'),
        ),
      TextField(
        controller: _phone,
        keyboardType: TextInputType.phone,
        decoration: InputDecoration(
          labelText: widget.local
              ? 'Callback phone number'
              : 'Phone number (optional)',
        ),
      ),
      DropdownButtonFormField<String>(
        initialValue: _language,
        decoration: const InputDecoration(labelText: 'Preferred language'),
        items: const [
          DropdownMenuItem(value: 'en', child: Text('English')),
          DropdownMenuItem(value: 'hi', child: Text('Hindi')),
        ],
        onChanged: (value) => setState(() => _language = value ?? 'en'),
      ),
      TextField(
        controller: _info,
        maxLength: 300,
        maxLines: 3,
        decoration: const InputDecoration(
          labelText: 'Private emergency notes (optional)',
        ),
      ),
      FilledButton(
        onPressed: _busy ? null : _save,
        child: Text(_busy ? 'Saving…' : 'Save profile'),
      ),
    ],
  );
}

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({
    super.key,
    required this.user,
    required this.profile,
    required this.repo,
    required this.verifyEmail,
    required this.enablePush,
    required this.openResponders,
    required this.signOut,
    required this.demo,
  });
  final AuthUser user;
  final UserProfile profile;
  final FirebaseProfileRepository repo;
  final Future<void> Function() verifyEmail;
  final Future<void> Function() enablePush;
  final Future<void> Function() signOut;
  final VoidCallback openResponders;
  final bool demo;
  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  late final _contacts = widget.repo.watchEmergencyContacts();

  void _editProfile() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => Scaffold(
          appBar: AppBar(title: const Text('Profile')),
          body: ProfileForm(
            user: widget.user,
            initial: widget.profile,
            local: widget.repo.local,
            save: (profile) async {
              await widget.repo.updateProfile(profile);
              if (context.mounted) Navigator.pop(context);
            },
          ),
        ),
      ),
    );
  }

  void _editContact([EmergencyContact? initial]) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => _ContactEditor(
          existing: initial,
          save: widget.repo.saveEmergencyContact,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ScreenList(
    children: [
      Text(
        widget.profile.displayName,
        style: Theme.of(context).textTheme.headlineMedium,
      ),
      Text(widget.repo.local ? widget.profile.email : widget.user.email),
      Wrap(
        spacing: 8,
        runSpacing: 6,
        children: [
          OutlinedButton(
            onPressed: _editProfile,
            child: const Text('Edit profile'),
          ),
          OutlinedButton(
            onPressed: widget.openResponders,
            child: const Text('Responder dashboard'),
          ),
          OutlinedButton(
            onPressed: () => runAction(context, widget.enablePush),
            child: const Text('Enable push alerts'),
          ),
          if (!widget.demo && !widget.repo.local)
            OutlinedButton(
              onPressed: () => runAction(context, () async {
                await widget.verifyEmail();
                if (context.mounted) {
                  showNotice(context, 'Verification email requested.');
                }
              }),
              child: const Text('Verify my email'),
            ),
        ],
      ),
      if (!widget.repo.local) ...[
        Text('My circle', style: Theme.of(context).textTheme.titleLarge),
        const Text(
          'Link a verified SafeCircle email so your contact can receive alerts.',
        ),
        StreamBuilder<List<EmergencyContact>>(
          stream: _contacts,
          builder: (context, view) {
            if (view.hasError) return LoadError(view.error!);
            if (!view.hasData) return const LinearProgressIndicator();
            if (view.data!.isEmpty) {
              return const InfoCard(
                title: 'No contacts yet',
                body: 'Add someone you trust.',
                icon: Icons.people_outline,
              );
            }
            return Column(
              children: [
                for (final contact in view.data!)
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.person_outline),
                      title: Text(contact.name),
                      subtitle: Text(
                        contact.accountEmail.isEmpty
                            ? contact.phoneNumber
                            : contact.accountEmail,
                      ),
                      onTap: () => _editContact(contact),
                      trailing: IconButton(
                        tooltip: 'Remove ${contact.name}',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => runAction(
                          context,
                          () => widget.repo.deleteEmergencyContact(contact.id),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
        FilledButton.icon(
          onPressed: _editContact,
          icon: const Icon(Icons.person_add_outlined),
          label: const Text('Add contact'),
        ),
        TextButton(
          onPressed: () => runAction(context, widget.signOut),
          child: const Text('Sign out'),
        ),
      ],
    ],
  );
}

class _ContactEditor extends StatefulWidget {
  const _ContactEditor({this.existing, required this.save});
  final EmergencyContact? existing;
  final Future<void> Function(EmergencyContact) save;
  @override
  State<_ContactEditor> createState() => _ContactEditorState();
}

class _ContactEditorState extends State<_ContactEditor> {
  late final _name = TextEditingController(text: widget.existing?.name);
  late final _phone = TextEditingController(text: widget.existing?.phoneNumber);
  late final _email = TextEditingController(
    text: widget.existing?.accountEmail,
  );
  bool _busy = false;
  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _email.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        widget.existing == null
            ? 'Add emergency contact'
            : 'Edit emergency contact',
      ),
    ),
    body: ScreenList(
      children: [
        TextField(
          controller: _name,
          decoration: const InputDecoration(labelText: 'Name'),
        ),
        TextField(
          controller: _phone,
          keyboardType: TextInputType.phone,
          decoration: const InputDecoration(labelText: 'Phone'),
        ),
        TextField(
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          decoration: const InputDecoration(
            labelText: 'SafeCircle account email (optional)',
          ),
        ),
        FilledButton(
          onPressed: _busy
              ? null
              : () async {
                  setState(() => _busy = true);
                  await runAction(context, () async {
                    await widget.save(
                      EmergencyContact(
                        id: widget.existing?.id ?? '',
                        name: _name.text.trim(),
                        phoneNumber: _phone.text.trim(),
                        accountEmail: _email.text.trim(),
                      ),
                    );
                    if (context.mounted) Navigator.pop(context);
                  });
                  if (mounted) setState(() => _busy = false);
                },
          child: Text(_busy ? 'Saving…' : 'Save contact'),
        ),
      ],
    ),
  );
}
