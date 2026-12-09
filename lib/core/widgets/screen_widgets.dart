import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../errors/user_error.dart';

void showNotice(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

Future<void> runAction(
  BuildContext context,
  Future<void> Function() operation,
) async {
  try {
    await operation();
  } catch (error) {
    if (context.mounted) showNotice(context, userError(error));
  }
}

class ScreenList extends StatelessWidget {
  const ScreenList({super.key, required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) => ListView(
      padding: EdgeInsets.fromLTRB(
        bounds.maxWidth > 640 ? (bounds.maxWidth - 600) / 2 : 20,
        16,
        bounds.maxWidth > 640 ? (bounds.maxWidth - 600) / 2 : 20,
        24,
      ),
      children: [
        for (final child in children)
          Padding(padding: const EdgeInsets.only(bottom: 14), child: child),
      ],
    ),
  );
}

class InfoCard extends StatelessWidget {
  const InfoCard({
    super.key,
    required this.title,
    required this.body,
    required this.icon,
  });
  final String title;
  final String body;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Card(
    child: ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
      leading: CircleAvatar(
        backgroundColor: softTeal,
        foregroundColor: teal,
        child: Icon(icon),
      ),
      title: Text(title, style: Theme.of(context).textTheme.titleMedium),
      subtitle: Text(body),
    ),
  );
}

class LoadError extends StatelessWidget {
  const LoadError(this.error, {super.key});
  final Object error;
  @override
  Widget build(BuildContext context) => InfoCard(
    title: 'Could not load',
    body: userError(error),
    icon: Icons.error_outline,
  );
}

String localTime(BuildContext context, DateTime? date) {
  if (date == null) return '—';
  return MaterialLocalizations.of(
    context,
  ).formatTimeOfDay(TimeOfDay.fromDateTime(date.toLocal()));
}
