import '../datasources/firebase_api.dart';

class SafePlace {
  const SafePlace({
    required this.id,
    required this.name,
    required this.address,
    required this.latitude,
    required this.longitude,
    this.type,
  });

  factory SafePlace.fromJson(Json row) => SafePlace(
    id: row['id'] as String,
    name: row['name'] as String,
    address: row['address'] as String,
    latitude: (row['latitude'] as num).toDouble(),
    longitude: (row['longitude'] as num).toDouble(),
    type: row['type'] as String?,
  );

  final String id;
  final String name;
  final String address;
  final double latitude;
  final double longitude;
  final String? type;
}
