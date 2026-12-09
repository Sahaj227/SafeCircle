import 'package:flutter/material.dart';

import '../../emergency/models/emergency_incident_details.dart';
import '../models/responder_incident_summary.dart';

class AssignedIncidentCard extends StatelessWidget {
  const AssignedIncidentCard({
    super.key,
    required this.assignment,
    required this.onTap,
  });

  final ResponderAssignment assignment;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final distanceLabel = assignment.distanceMeters != null
        ? '${assignment.distanceMeters!.round()} m away'
        : 'Assigned responder';

    return Card(
      child: ListTile(
        key: Key('assigned-incident-${assignment.incident.id}'),
        onTap: onTap,
        leading: CircleAvatar(
          child: Icon(
            assignment.lifecycleState == EmergencyLifecycleState.acknowledged
                ? Icons.verified_user
                : Icons.sos,
          ),
        ),
        title: Text('Incident ${assignment.incident.id}'),
        subtitle: Text(
          '$distanceLabel • Escalation level ${assignment.escalationLevel}',
        ),
        trailing: Chip(
          label: Text(_stateLabel(assignment.lifecycleState)),
          visualDensity: VisualDensity.compact,
        ),
      ),
    );
  }

  String _stateLabel(EmergencyLifecycleState state) {
    switch (state) {
      case EmergencyLifecycleState.active:
        return 'ACTIVE';
      case EmergencyLifecycleState.notificationPending:
        return 'PENDING';
      case EmergencyLifecycleState.notified:
        return 'NOTIFIED';
      case EmergencyLifecycleState.acknowledged:
        return 'ACKNOWLEDGED';
      case EmergencyLifecycleState.resolved:
        return 'RESOLVED';
      case EmergencyLifecycleState.closed:
        return 'CLOSED';
    }
  }
}
