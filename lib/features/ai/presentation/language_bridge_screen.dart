import 'package:flutter/material.dart';

import '../data/ai_repository.dart';
import '../data/ai_repository_errors.dart';
import '../models/emergency_message_translation.dart';
import 'widgets/ai_components.dart';

class LanguageBridgeScreen extends StatefulWidget {
  const LanguageBridgeScreen({required this.repository, super.key});

  final AiRepository repository;

  @override
  State<LanguageBridgeScreen> createState() => _LanguageBridgeScreenState();
}

class _LanguageBridgeScreenState extends State<LanguageBridgeScreen> {
  static const _phrases = <String, String>{
    'need_help': 'I need help now. Please contact me.',
    'call_me': 'Please call me as soon as possible.',
    'unsafe': 'I do not feel safe. Please stay with me.',
  };

  String _messageId = 'need_help';
  String _sourceLanguage = 'en';
  String _targetLanguage = 'hi';
  EmergencyMessageTranslation? _translation;
  Object? _error;
  bool _loading = false;
  bool _approved = false;
  bool _rejected = false;

  Future<void> _translate() async {
    setState(() { _loading = true; _error = null; _translation = null; _approved = false; _rejected = false; });
    try {
      final translation = await widget.repository.translateEmergencyMessage(
        messageId: _messageId,
        sourceLanguage: _sourceLanguage,
        targetLanguage: _targetLanguage,
      );
      if (!mounted) return;
      setState(() { _translation = translation; _loading = false; });
    } catch (error) {
      if (!mounted) return;
      setState(() { _error = error; _loading = false; });
    }
  }

  void _clearDraft() => setState(() { _translation = null; _approved = false; _rejected = false; _error = null; });

  @override
  Widget build(BuildContext context) => AiPageScaffold(
    title: 'Language bridge',
    subtitle: 'Translate a predefined emergency phrase and review it before sharing.',
    children: [
      DropdownButtonFormField<String>(
        key: const Key('bridge-phrase'),
        initialValue: _messageId,
        decoration: const InputDecoration(labelText: 'Emergency phrase', border: OutlineInputBorder()),
        items: const [
          DropdownMenuItem(value: 'need_help', child: Text('I need help')),
          DropdownMenuItem(value: 'call_me', child: Text('Please call me')),
          DropdownMenuItem(value: 'unsafe', child: Text('I do not feel safe')),
        ],
        onChanged: _loading ? null : (value) { if (value != null) { _messageId = value; _clearDraft(); } },
      ),
      const SizedBox(height: 12),
      DropdownButtonFormField<String>(
        key: const Key('bridge-source-language'),
        initialValue: _sourceLanguage,
        decoration: const InputDecoration(labelText: 'Source language', border: OutlineInputBorder()),
        items: [for (final language in AiLanguage.supported) DropdownMenuItem(value: language.code, child: Text(language.label))],
        onChanged: _loading ? null : (value) { if (value != null) { _sourceLanguage = value; _clearDraft(); } },
      ),
      const SizedBox(height: 12),
      DropdownButtonFormField<String>(
        key: const Key('bridge-target-language'),
        initialValue: _targetLanguage,
        decoration: const InputDecoration(labelText: 'Target language', border: OutlineInputBorder()),
        items: [for (final language in AiLanguage.supported) DropdownMenuItem(value: language.code, child: Text(language.label))],
        onChanged: _loading ? null : (value) { if (value != null) { _targetLanguage = value; _clearDraft(); } },
      ),
      const SizedBox(height: 16),
      FilledButton.icon(
        key: const Key('translate-phrase-button'),
        onPressed: _loading ? null : _translate,
        icon: const Icon(Icons.translate),
        label: const Text('Translate phrase'),
      ),
      if (_loading) const AiLoading(),
      if (_error != null) ...[
        const SizedBox(height: 12),
        AiNotice(message: _errorMessage(_error!), icon: Icons.error_outline),
        OutlinedButton.icon(onPressed: _translate, icon: const Icon(Icons.refresh), label: const Text('Try again')),
      ],
      if (_rejected) const AiNotice(message: 'Translation rejected. The original phrase is unchanged.'),
      if (_translation case final translation?) ...[
        const SizedBox(height: 12),
        if (translation.translationStatus == 'fallback')
          const AiNotice(message: 'AI translation is unavailable. Showing the deterministic emergency phrase.'),
        if (translation.translationStatus == 'unchanged')
          const AiNotice(message: 'Source and target languages match, so the original phrase is unchanged.'),
        AiMessageCard(title: 'Original • ${languageName(translation.sourceLanguage)}', message: translation.originalMessage),
        AiMessageCard(title: 'Translation • ${languageName(translation.targetLanguage)}', message: translation.translatedMessage),
        const AiNotice(message: 'Review this translation. It has not been sent or delivered.'),
        if (_approved)
          const AiNotice(message: 'Translation approved. It is ready for the next step, but has not been sent.', icon: Icons.check_circle_outline),
        if (!_approved)
          Row(
            children: [
              Expanded(child: OutlinedButton.icon(onPressed: () => setState(() { _translation = null; _rejected = true; }), icon: const Icon(Icons.close), label: const Text('Reject'))),
              const SizedBox(width: 12),
              Expanded(child: FilledButton.icon(
                key: const Key('approve-translation'),
                onPressed: translation.requiresUserReview ? () => setState(() => _approved = true) : null,
                icon: const Icon(Icons.check),
                label: const Text('Approve translation'),
              )),
            ],
          ),
      ],
      const SizedBox(height: 8),
      Text('Supported languages: English, Hindi, and Tamil.', style: Theme.of(context).textTheme.bodySmall),
    ],
  );
}

String _errorMessage(Object error) {
  if (error is AiUnsupportedLanguageException) return 'That language is not supported. Choose English, Hindi, or Tamil.';
  if (error is AiAuthenticationException || error is AiPermissionException || error is AiRateLimitException) return error.message;
  if (error is AiNetworkException || error is AiServiceException) return error.message;
  return 'Could not translate this phrase. The original is unchanged. Try again.';
}
