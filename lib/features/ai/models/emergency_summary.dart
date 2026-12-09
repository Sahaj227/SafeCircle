class EmergencySummary {
  const EmergencySummary({
    required this.incidentReference,
    required this.incidentStatus,
    required this.summary,
    required this.createdAt,
    required this.locationSharingStatus,
    required this.notificationStatus,
    required this.responderAcknowledgementStatus,
    required this.selectedLanguage,
    required this.translatedMessage,
    required this.translationStatus,
    required this.source,
    this.latitude,
    this.longitude,
    this.locationAccuracy,
  });

  final String incidentReference;
  final String incidentStatus;
  final String summary;
  final DateTime createdAt;
  final String locationSharingStatus;
  final double? latitude;
  final double? longitude;
  final double? locationAccuracy;
  final EmergencyNotificationStatus notificationStatus;
  final String responderAcknowledgementStatus;
  final String selectedLanguage;
  final String translatedMessage;
  final String translationStatus;
  final String source;
}

class EmergencyNotificationStatus {
  const EmergencyNotificationStatus({required this.sent, required this.delivered});

  final String sent;
  final String delivered;
}
