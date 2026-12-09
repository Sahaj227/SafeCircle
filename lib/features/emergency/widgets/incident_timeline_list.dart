import 'package:flutter/material.dart';

import '../models/emergency_incident_details.dart';

class IncidentTimelineList extends StatelessWidget {
  const IncidentTimelineList({super.key, required this.events});

  final List<EmergencyTimelineEvent> events;

  @override
  Widget build(BuildContext context) {
    if (events.isEmpty) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text('No incident events recorded yet.'),
        ),
      );
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Incident Timeline',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            for (final event in events)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(_iconFor(event.type), size: 18),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _labelFor(event.type),
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(fontWeight: FontWeight.w600),
                          ),
                          Text(
                            'Actor: ${event.actorUserId} • ${_formatUtcTime(event.createdAt)}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  IconData _iconFor(EmergencyTimelineEventType type) {
    switch (type) {
      case EmergencyTimelineEventType.created:
        return Icons.sos;
      case EmergencyTimelineEventType.notificationPending:
        return Icons.schedule_send;
      case EmergencyTimelineEventType.notificationDeliveryFailed:
        return Icons.warning_amber;
      case EmergencyTimelineEventType.notified:
        return Icons.mark_email_read;
      case EmergencyTimelineEventType.escalated:
        return Icons.trending_up;
      case EmergencyTimelineEventType.acknowledged:
        return Icons.verified_user;
      case EmergencyTimelineEventType.resolved:
        return Icons.check_circle;
      case EmergencyTimelineEventType.closed:
        return Icons.lock;
    }
  }

  String _labelFor(EmergencyTimelineEventType type) {
    switch (type) {
      case EmergencyTimelineEventType.created:
        return 'SOS Created';
      case EmergencyTimelineEventType.notificationPending:
        return 'Notification Queued';
      case EmergencyTimelineEventType.notificationDeliveryFailed:
        return 'Notification Delivery Failed';
      case EmergencyTimelineEventType.notified:
        return 'Notification Confirmed';
      case EmergencyTimelineEventType.escalated:
        return 'Alert Escalated';
      case EmergencyTimelineEventType.acknowledged:
        return 'Responder Acknowledged';
      case EmergencyTimelineEventType.resolved:
        return 'Incident Resolved';
      case EmergencyTimelineEventType.closed:
        return 'Incident Closed';
    }
  }

  String _formatUtcTime(DateTime timestamp) {
    final utc = timestamp.toUtc();
    String two(int value) => value.toString().padLeft(2, '0');
    return '${two(utc.hour)}:${two(utc.minute)}:${two(utc.second)} UTC';
  }
}
