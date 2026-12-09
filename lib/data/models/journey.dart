import '../datasources/firebase_api.dart';

enum JourneyStatus { active, ended }

class Journey {
  const Journey({
    required this.id,
    required this.userId,
    required this.destination,
    required this.status,
    required this.startedAt,
    required this.checkInDueAt,
    required this.expectedArrivalAt,
    this.destinationLatitude,
    this.destinationLongitude,
    this.lastCheckInAt,
    this.checkInStatus = 'ON_TIME',
    this.shareLocation = false,
    this.incidentId,
  });

  factory Journey.fromJson(String id, Json row) => Journey(
    id: id,
    userId: row['userId'] as String,
    destination: row['destination'] as String? ?? 'Journey',
    destinationLatitude: (row['destinationLatitude'] as num?)?.toDouble(),
    destinationLongitude: (row['destinationLongitude'] as num?)?.toDouble(),
    status: row['status'] == 'active'
        ? JourneyStatus.active
        : JourneyStatus.ended,
    startedAt: date(row['startedAt']),
    checkInDueAt: date(row['checkInDueAt']),
    expectedArrivalAt: date(row['expectedArrivalAt']),
    lastCheckInAt: date(row['lastCheckInAt']),
    checkInStatus: row['checkInStatus'] as String? ?? 'ON_TIME',
    shareLocation: row['shareLocation'] == true,
    incidentId: row['incidentId'] as String?,
  );

  final String id;
  final String userId;
  final String destination;
  final double? destinationLatitude;
  final double? destinationLongitude;
  final JourneyStatus status;
  final DateTime? startedAt;
  final DateTime? checkInDueAt;
  final DateTime? expectedArrivalAt;
  final DateTime? lastCheckInAt;
  final String checkInStatus;
  final bool shareLocation;
  final String? incidentId;
}
