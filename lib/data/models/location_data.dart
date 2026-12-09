import '../datasources/firebase_api.dart';

class LocationData {
  const LocationData({
    required this.latitude,
    required this.longitude,
    required this.capturedAt,
    this.accuracyMeters,
  });

  factory LocationData.fromJson(Json data) => LocationData(
    latitude: (data['latitude'] as num).toDouble(),
    longitude: (data['longitude'] as num).toDouble(),
    capturedAt: date(data['capturedAt'])!,
    accuracyMeters: (data['accuracyMeters'] as num?)?.toDouble(),
  );

  final double latitude;
  final double longitude;
  final DateTime capturedAt;
  final double? accuracyMeters;

  Json toJson() => {
    'latitude': latitude,
    'longitude': longitude,
    'capturedAt': capturedAt.toUtc().toIso8601String(),
    if (accuracyMeters != null) 'accuracyMeters': accuracyMeters,
  };
}
