import 'package:flutter/material.dart';

import '../data/ai_repository.dart';
import 'emergency_message_formatter_screen.dart';
import 'emergency_summary_screen.dart';
import 'language_bridge_screen.dart';

/// Optional feature entry screen. The app shell can push individual screens instead.
class AiToolsScreen extends StatelessWidget {
  const AiToolsScreen({required this.repository, this.incidentId, super.key});

  final AiRepository repository;
  final String? incidentId;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Emergency communication')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text('Review clear, factual drafts before sharing.', style: Theme.of(context).textTheme.bodyLarge),
          const SizedBox(height: 16),
          if (incidentId != null)
            _ToolTile(
              icon: Icons.assignment_outlined,
              title: 'Emergency summary',
              subtitle: 'View current incident and notification status',
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => EmergencySummaryScreen(repository: repository, incidentId: incidentId!),
              )),
            ),
          _ToolTile(
            icon: Icons.edit_note,
            title: 'Clearer emergency message',
            subtitle: 'Turn your own words into a concise draft',
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => EmergencyMessageFormatterScreen(repository: repository),
            )),
          ),
          _ToolTile(
            icon: Icons.translate,
            title: 'Language bridge',
            subtitle: 'Review a predefined phrase in another language',
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => LanguageBridgeScreen(repository: repository),
            )),
          ),
        ],
      ),
    ),
  );
}

class _ToolTile extends StatelessWidget {
  const _ToolTile({required this.icon, required this.title, required this.subtitle, required this.onTap});
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Card(
    child: ListTile(
      leading: Icon(icon, color: Theme.of(context).colorScheme.primary),
      title: Text(title),
      subtitle: Text(subtitle),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    ),
  );
}
