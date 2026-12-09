import 'package:flutter/material.dart';

import '../models/responder_incident_summary.dart';

class ResponderStatusHeader extends StatelessWidget {
  const ResponderStatusHeader({
    super.key,
    required this.profile,
    required this.isUpdating,
    required this.onOptInChanged,
    required this.onAvailabilityChanged,
  });

  final ResponderProfile profile;
  final bool isUpdating;
  final ValueChanged<bool> onOptInChanged;
  final ValueChanged<bool> onAvailabilityChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final verificationLabel = _verificationLabel(profile.verificationStatus);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  profile.isVerified
                      ? Icons.verified_user
                      : Icons.shield_outlined,
                  color: profile.isVerified
                      ? theme.colorScheme.primary
                      : theme.colorScheme.outline,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    profile.displayName ?? 'Responder Account',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Chip(
                  key: const Key('responder-verification-chip'),
                  label: Text(verificationLabel),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (!profile.isVerified)
              Text(
                'Verification is required before you can accept or view emergency assignments.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            SwitchListTile.adaptive(
              key: const Key('responder-optin-switch'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Opt in as emergency responder'),
              subtitle: const Text(
                'Explicitly choose whether to receive nearby SOS assignments.',
              ),
              value: profile.optedIn,
              onChanged: isUpdating ? null : onOptInChanged,
            ),
            SwitchListTile.adaptive(
              key: const Key('responder-availability-switch'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Available for dispatch'),
              subtitle: Text(
                profile.canGoAvailable
                    ? 'You can receive nearby verified SOS alerts.'
                    : 'Requires verified status and explicit opt-in.',
              ),
              value: profile.responder.isAvailable,
              onChanged: (!isUpdating && profile.canGoAvailable)
                  ? onAvailabilityChanged
                  : null,
            ),
          ],
        ),
      ),
    );
  }

  String _verificationLabel(ResponderVerificationStatus status) {
    switch (status) {
      case ResponderVerificationStatus.unverified:
        return 'Unverified';
      case ResponderVerificationStatus.pendingApproval:
        return 'Pending Approval';
      case ResponderVerificationStatus.verified:
        return 'Verified';
      case ResponderVerificationStatus.suspended:
        return 'Suspended';
    }
  }
}
