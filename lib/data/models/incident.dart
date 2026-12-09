import 'location_data.dart';

enum IncidentStatus { open, acknowledged, resolved }

class Incident {
  const Incident({
    required this.id,
    required this.userId,
    required this.status,
    required this.location,
    required this.createdAt,
    this.acknowledgedBy,
  });

  final String id;
  final String userId;
  final IncidentStatus status;
  final LocationData location;
  final DateTime createdAt;
  final String? acknowledgedBy;
}
