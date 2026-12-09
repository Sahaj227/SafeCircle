enum IncidentEventType { created, acknowledged, resolved }

class IncidentEvent {
  const IncidentEvent({
    required this.id,
    required this.incidentId,
    required this.type,
    required this.actorUserId,
    required this.createdAt,
  });

  final String id;
  final String incidentId;
  final IncidentEventType type;
  final String actorUserId;
  final DateTime createdAt;
}
