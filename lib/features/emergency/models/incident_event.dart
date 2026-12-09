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
  final String type;
  final String actorUserId;
  final DateTime? createdAt;
}
