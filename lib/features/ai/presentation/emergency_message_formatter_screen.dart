import 'package:flutter/material.dart';

import '../data/ai_repository.dart';
import '../data/ai_repository_errors.dart';
import '../models/formatted_emergency_message.dart';
import 'widgets/ai_components.dart';

class EmergencyMessageFormatterScreen extends StatefulWidget {
  const EmergencyMessageFormatterScreen({required this.repository, super.key});

  final AiRepository repository;

  @override
  State<EmergencyMessageFormatterScreen> createState() => _EmergencyMessageFormatterScreenState();
}

class _EmergencyMessageFormatterScreenState extends State<EmergencyMessageFormatterScreen> {
  final _controller = TextEditingController();
  String _language = 'en';
  FormattedEmergencyMessage? _draft;
  Object? _error;
  bool _loading = false;
  bool _approved = false;
  bool _rejected = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _format() async {
    final message = _controller.text;
    if (message.trim().isEmpty) {
      setState(() { _error = 'Enter a message first.'; _draft = null; });
      return;
    }
    if (message.length > 500) {
      setState(() { _error = 'Messages can be up to 500 characters.'; _draft = null; });
      return;
    }
    setState(() { _loading = true; _error = null; _draft = null; _approved = false; _rejected = false; });
    try {
      final draft = await widget.repository.formatEmergencyMessage(message: message, language: _language);
      if (!mounted) return;
      setState(() { _draft = draft; _loading = false; });
    } catch (error) {
      if (!mounted) return;
      setState(() { _error = error; _loading = false; });
    }
  }

  void _reject() => setState(() { _draft = null; _approved = false; _rejected = true; });

  @override
  Widget build(BuildContext context) => AiPageScaffold(
    title: 'Clearer emergency message',
    subtitle: 'Create a draft that keeps your meaning. Review it before sharing.',
    children: [
      TextField(
        key: const Key('formatter-message-input'),
        controller: _controller,
        minLines: 3,
        maxLines: 6,
        maxLength: 500,
        onChanged: (_) => setState(() { _draft = null; _approved = false; _rejected = false; }),
        decoration: const InputDecoration(
          labelText: 'Your message',
          hintText: 'Write what you want to say',
          border: OutlineInputBorder(),
          alignLabelWithHint: true,
        ),
      ),
      const SizedBox(height: 8),
      DropdownButtonFormField<String>(
        key: const Key('formatter-language'),
        initialValue: _language,
        decoration: const InputDecoration(labelText: 'Message language', border: OutlineInputBorder()),
        items: [for (final language in AiLanguage.supported) DropdownMenuItem(value: language.code, child: Text(language.label))],
        onChanged: _loading ? null : (value) { if (value != null) setState(() { _language = value; _draft = null; }); },
      ),
      const SizedBox(height: 16),
      FilledButton.icon(
        key: const Key('format-message-button'),
        onPressed: _loading ? null : _format,
        icon: const Icon(Icons.auto_awesome),
        label: const Text('Create clearer draft'),
      ),
      if (_loading) const AiLoading(),
      if (_error != null) ...[
        const SizedBox(height: 12),
        AiNotice(message: _errorMessage(_error!), icon: Icons.error_outline),
      ],
      if (_rejected) const AiNotice(message: 'Draft rejected. Your original message remains unchanged.'),
      if (_draft case final draft?) ...[
        const SizedBox(height: 12),
        if (draft.source == 'fallback')
          const AiNotice(message: 'AI formatting is unavailable. The original text is shown as the fallback draft.'),
        AiMessageCard(title: 'Original message', message: draft.originalMessage),
        AiMessageCard(title: 'Clearer draft', message: draft.formattedMessage),
        const AiNotice(message: 'Review the draft carefully. It has not been sent.'),
        if (_approved)
          const AiNotice(message: 'Draft approved. It is ready for the next step, but has not been sent.', icon: Icons.check_circle_outline),
        if (!_approved)
          Row(
            children: [
              Expanded(child: OutlinedButton.icon(onPressed: _reject, icon: const Icon(Icons.close), label: const Text('Reject'))),
              const SizedBox(width: 12),
              Expanded(child: FilledButton.icon(
                key: const Key('approve-formatted-message'),
                onPressed: draft.requiresUserReview ? () => setState(() => _approved = true) : null,
                icon: const Icon(Icons.check),
                label: const Text('Approve draft'),
              )),
            ],
          ),
      ],
    ],
  );
}

String _errorMessage(Object error) {
  if (error is AiAuthenticationException || error is AiPermissionException || error is AiRateLimitException) return error.message;
  if (error is AiNetworkException || error is AiServiceException || error is AiUnsupportedLanguageException) return error.message;
  return 'Could not create a draft. Your original message is unchanged. Try again.';
}
