import 'package:flutter/material.dart';

class SosTriggerCard extends StatelessWidget {
  const SosTriggerCard({
    super.key,
    required this.hasLocationConsent,
    required this.isSubmitting,
    required this.hasPendingRetry,
    required this.onConsentChanged,
    required this.onTriggerSos,
  });

  final bool hasLocationConsent;
  final bool isSubmitting;
  final bool hasPendingRetry;
  final ValueChanged<bool> onConsentChanged;
  final VoidCallback onTriggerSos;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Emergency Assistance',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'SafeCircle shares your location only after you grant explicit consent and only with authorized responders and trusted contacts.',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 16),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: const Text('Consent to share current location for SOS'),
              subtitle: const Text(
                'Required to create an SOS alert. No background tracking is performed.',
              ),
              value: hasLocationConsent,
              onChanged: isSubmitting ? null : onConsentChanged,
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              key: const Key('sos-trigger-button'),
              style: FilledButton.styleFrom(
                backgroundColor: theme.colorScheme.error,
                foregroundColor: theme.colorScheme.onError,
                padding: const EdgeInsets.symmetric(vertical: 18),
              ),
              onPressed: isSubmitting ? null : onTriggerSos,
              icon: isSubmitting
                  ? SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: theme.colorScheme.onError,
                      ),
                    )
                  : const Icon(Icons.sos),
              label: Text(
                isSubmitting
                    ? 'Sending SOS...'
                    : hasPendingRetry
                    ? 'Retry SOS Alert'
                    : 'Send SOS Alert',
              ),
            ),
          ],
        ),
      ),
    );
  }
}
