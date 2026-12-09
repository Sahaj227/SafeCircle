import 'package:flutter/material.dart';

import '../models/emergency_incident_details.dart';

class IncidentStatusBanner extends StatelessWidget {
  const IncidentStatusBanner({
    super.key,
    required this.details,
    this.escalationSecondsRemaining,
  });

  final EmergencyIncidentDetails details;
  final int? escalationSecondsRemaining;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final info = _describeState(details, theme.colorScheme);

    return Card(
      color: info.containerColor,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(info.icon, color: info.foregroundColor),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    info.title,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: info.foregroundColor,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Chip(
                  label: Text(info.badgeLabel),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              info.subtitle,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: info.foregroundColor,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 6,
              children: [
                Text(
                  'Assigned responders: ${details.assignedResponderIds.length}',
                  style: theme.textTheme.labelMedium,
                ),
                Text(
                  'Confirmed notified: ${details.notifiedRecipientIds.length}',
                  style: theme.textTheme.labelMedium,
                ),
                Text(
                  'Escalation level: ${details.escalationLevel}',
                  style: theme.textTheme.labelMedium,
                ),
                if (escalationSecondsRemaining != null &&
                    details.lifecycleState.isEscalatable)
                  Text(
                    'Next escalation in: ${escalationSecondsRemaining}s',
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  _StatusPresentation _describeState(
    EmergencyIncidentDetails details,
    ColorScheme colors,
  ) {
    switch (details.lifecycleState) {
      case EmergencyLifecycleState.active:
        return _StatusPresentation(
          title: 'SOS Created (Active)',
          subtitle:
              'Alert recorded by backend. Preparing responder lookup and dispatch.',
          badgeLabel: 'ACTIVE',
          icon: Icons.sos,
          containerColor: colors.errorContainer,
          foregroundColor: colors.onErrorContainer,
        );
      case EmergencyLifecycleState.notificationPending:
        return _StatusPresentation(
          title: 'Dispatching Alerts (Delivery Pending)',
          subtitle:
              'Notification requested, but delivery has not yet been confirmed by backend.',
          badgeLabel: 'NOTIFICATION_PENDING',
          icon: Icons.hourglass_top,
          containerColor: colors.tertiaryContainer,
          foregroundColor: colors.onTertiaryContainer,
        );
      case EmergencyLifecycleState.notified:
        return _StatusPresentation(
          title: 'Responders Notified',
          subtitle:
              'Delivery confirmed to ${details.notifiedRecipientIds.length} recipient(s). Waiting for responder acknowledgement.',
          badgeLabel: 'NOTIFIED',
          icon: Icons.notifications_active,
          containerColor: colors.secondaryContainer,
          foregroundColor: colors.onSecondaryContainer,
        );
      case EmergencyLifecycleState.acknowledged:
        return _StatusPresentation(
          title: 'Responder Acknowledged',
          subtitle:
              'Confirmed acknowledgement by responder ${details.incident.acknowledgedBy ?? "assigned responder"}.',
          badgeLabel: 'ACKNOWLEDGED',
          icon: Icons.verified_user,
          containerColor: colors.primaryContainer,
          foregroundColor: colors.onPrimaryContainer,
        );
      case EmergencyLifecycleState.resolved:
        return _StatusPresentation(
          title: 'Incident Resolved',
          subtitle:
              'Marked resolved${details.resolvedBy != null ? " by ${details.resolvedBy}" : ""}. You may close this incident when ready.',
          badgeLabel: 'RESOLVED',
          icon: Icons.check_circle_outline,
          containerColor: colors.surfaceContainerHighest,
          foregroundColor: colors.onSurface,
        );
      case EmergencyLifecycleState.closed:
        return _StatusPresentation(
          title: 'Incident Closed',
          subtitle:
              details.closureReason ??
              'This emergency incident has been formally closed.',
          badgeLabel: 'CLOSED',
          icon: Icons.lock_outline,
          containerColor: colors.surfaceContainer,
          foregroundColor: colors.onSurfaceVariant,
        );
    }
  }
}

class _StatusPresentation {
  const _StatusPresentation({
    required this.title,
    required this.subtitle,
    required this.badgeLabel,
    required this.icon,
    required this.containerColor,
    required this.foregroundColor,
  });

  final String title;
  final String subtitle;
  final String badgeLabel;
  final IconData icon;
  final Color containerColor;
  final Color foregroundColor;
}
