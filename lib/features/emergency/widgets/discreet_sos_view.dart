import 'package:flutter/material.dart';

/// Low-profile UI cover for discreet SOS activation.
/// Requires explicit user action (double-tap) and location consent—never covert.
class DiscreetSosView extends StatelessWidget {
  const DiscreetSosView({
    super.key,
    required this.hasLocationConsent,
    required this.isSubmitting,
    required this.hasActiveIncident,
    required this.onTriggerDiscreetSos,
    required this.onExitDiscreetMode,
  });

  final bool hasLocationConsent;
  final bool isSubmitting;
  final bool hasActiveIncident;
  final VoidCallback onTriggerDiscreetSos;
  final VoidCallback onExitDiscreetMode;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.note_alt_outlined),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Daily Check-In Notes',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                TextButton(
                  onPressed: onExitDiscreetMode,
                  child: const Text('Standard View'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            const Text(
              'Double-tap the "Save Check-In" action below if you need to quietly send an SOS alert.',
            ),
            if (!hasLocationConsent) ...[
              const SizedBox(height: 8),
              Text(
                'Note: Location sharing consent is currently off. Switch to Standard View to grant consent before triggering.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ],
            const SizedBox(height: 16),
            GestureDetector(
              key: const Key('discreet-sos-gesture'),
              onDoubleTap: isSubmitting || hasActiveIncident
                  ? null
                  : onTriggerDiscreetSos,
              child: OutlinedButton(
                onPressed: null,
                child: Text(
                  hasActiveIncident
                      ? 'Check-In Recorded'
                      : isSubmitting
                      ? 'Saving...'
                      : 'Save Check-In (Double-Tap for SOS)',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
