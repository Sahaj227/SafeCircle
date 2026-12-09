import '../datasources/firebase_api.dart';
import 'location_data.dart';

enum IncidentStatus {
  active('Active'),
  notificationPending('Notification pending'),
  notified('Notifications processed'),
  acknowledged('Responder acknowledged'),
  resolved('Resolved'),
  closed('Closed');

  const IncidentStatus(this.label);
  final String label;

  static IncidentStatus parse(Object? value) => switch (value) {
    'NOTIFICATION_PENDING' => notificationPending,
    'NOTIFIED' => notified,
    'ACKNOWLEDGED' || 'acknowledged' => acknowledged,
    'RESOLVED' || 'resolved' => resolved,
    'CLOSED' => closed,
    _ => active,
  };
}

class Incident {
  const Incident({
    required this.id,
    required this.userId,
    required this.status,
    required this.createdAt,
    this.location,
    this.acknowledgedBy,
    this.locationSharingStatus = 'NOT_SHARED',
    this.notificationStatus = 'PENDING',
    this.contactCount = 0,
    this.responderCount = 0,
    this.contactsReached = 0,
    this.respondersReached = 0,
    this.deliveredCount = 0,
    this.failedCount = 0,
    this.type = 'SOS',
    this.reporterName = '',
    this.reporterPhone = '',
    this.userContext = '',
  });

  factory Incident.fromJson(String id, Json row) => Incident(
    id: id,
    userId: row['userId'] as String,
    status: IncidentStatus.parse(row['status']),
    createdAt: date(row['createdAt']),
    type: row['type'] as String? ?? 'SOS',
    location: row['location'] == null
        ? null
        : LocationData.fromJson(json(row['location'])),
    acknowledgedBy: row['acknowledgedBy'] as String?,
    locationSharingStatus:
        row['locationSharingStatus'] as String? ?? 'NOT_SHARED',
    notificationStatus: row['notificationStatus'] as String? ?? 'PENDING',
    contactCount: (row['contactCount'] as num?)?.toInt() ?? 0,
    responderCount: (row['responderCount'] as num?)?.toInt() ?? 0,
    contactsReached: (row['contactsReached'] as num?)?.toInt() ?? 0,
    respondersReached: (row['respondersReached'] as num?)?.toInt() ?? 0,
    deliveredCount: (row['deliveredCount'] as num?)?.toInt() ?? 0,
    failedCount: (row['failedCount'] as num?)?.toInt() ?? 0,
    reporterName: row['reporterName'] as String? ?? '',
    reporterPhone: row['reporterPhone'] as String? ?? '',
    userContext: row['userContext'] as String? ?? '',
  );

  final String id;
  final String userId;
  final IncidentStatus status;
  final LocationData? location;
  final DateTime? createdAt;
  final String? acknowledgedBy;
  final String type;
  final String locationSharingStatus;
  final String notificationStatus;
  final int contactCount;
  final int responderCount;
  final int contactsReached;
  final int respondersReached;
  final int deliveredCount;
  final int failedCount;
  final String reporterName;
  final String reporterPhone;
  final String userContext;

  bool get isResponding =>
      status != IncidentStatus.resolved && status != IncidentStatus.closed;
}
