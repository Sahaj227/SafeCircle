import 'package:flutter/material.dart';

class AiPageScaffold extends StatelessWidget {
  const AiPageScaffold({
    required this.title,
    required this.subtitle,
    required this.children,
    super.key,
  });

  final String title;
  final String subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title)),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
            children: [
              Text(subtitle, style: Theme.of(context).textTheme.bodyLarge),
              const SizedBox(height: 20),
              ...children,
            ],
          ),
        ),
      ),
    ),
  );
}

class AiMessageCard extends StatelessWidget {
  const AiMessageCard({required this.title, required this.message, super.key});

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          SelectableText(message, style: Theme.of(context).textTheme.bodyLarge),
        ],
      ),
    ),
  );
}

class AiInfoCard extends StatelessWidget {
  const AiInfoCard({required this.title, required this.value, super.key});

  final String title;
  final String value;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Text(title, style: Theme.of(context).textTheme.bodyMedium)),
          const SizedBox(width: 12),
          Flexible(child: Text(value, textAlign: TextAlign.end, style: Theme.of(context).textTheme.titleSmall)),
        ],
      ),
    ),
  );
}

class AiNotice extends StatelessWidget {
  const AiNotice({required this.message, this.icon = Icons.info_outline, super.key});

  final String message;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Card(
    color: Theme.of(context).colorScheme.secondaryContainer,
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: Theme.of(context).colorScheme.onSecondaryContainer),
          const SizedBox(width: 12),
          Expanded(child: Text(message, style: TextStyle(color: Theme.of(context).colorScheme.onSecondaryContainer))),
        ],
      ),
    ),
  );
}

class AiErrorPanel extends StatelessWidget {
  const AiErrorPanel({required this.message, required this.onRetry, super.key});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      AiNotice(message: message, icon: Icons.wifi_off_outlined),
      const SizedBox(height: 8),
      OutlinedButton.icon(onPressed: onRetry, icon: const Icon(Icons.refresh), label: const Text('Try again')),
    ],
  );
}

class AiLoading extends StatelessWidget {
  const AiLoading({super.key});

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.symmetric(vertical: 36),
    child: Center(child: CircularProgressIndicator()),
  );
}

class AiLanguage {
  const AiLanguage(this.code, this.label);
  final String code;
  final String label;

  static const supported = <AiLanguage>[
    AiLanguage('en', 'English'),
    AiLanguage('hi', 'Hindi'),
    AiLanguage('ta', 'Tamil'),
  ];
}

String languageName(String code) {
  for (final language in AiLanguage.supported) {
    if (language.code == code) return language.label;
  }
  return code;
}

String humanizeStatus(String value) {
  if (value.isEmpty) return 'Unknown';
  return value.replaceAll('_', ' ').split(' ').map((word) {
    if (word.isEmpty) return word;
    return '${word[0].toUpperCase()}${word.substring(1)}';
  }).join(' ');
}
