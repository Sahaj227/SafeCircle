enum JourneyStatus { active, ended }

class Journey {
  const Journey({
    required this.id,
    required this.userId,
    required this.destinationLatitude,
    required this.destinationLongitude,
    required this.status,
    required this.startedAt,
    required this.checkInDueAt,
    this.lastCheckInAt,
  });

  final String id;
  final String userId;
  final double destinationLatitude;
  final double destinationLongitude;
  final JourneyStatus status;
  final DateTime startedAt;
  final DateTime checkInDueAt;
  final DateTime? lastCheckInAt;
}
