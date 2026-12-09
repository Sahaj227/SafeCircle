import 'dart:async';

import 'package:geolocator/geolocator.dart';

import '../../../data/models/location_data.dart';
import 'location_service.dart';

class DeviceLocationService implements LocationService {
  const DeviceLocationService();

  Future<void> _requirePermission() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw StateError('Turn on device location and try again.');
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.deniedForever) {
      throw StateError(
        'Allow location in your phone settings to share a location.',
      );
    }
    if (permission != LocationPermission.whileInUse &&
        permission != LocationPermission.always) {
      throw StateError('Location permission was denied.');
    }
  }

  static LocationData _point(Position position) => LocationData(
    latitude: position.latitude,
    longitude: position.longitude,
    capturedAt: position.timestamp,
    accuracyMeters: position.accuracy,
  );

  @override
  Future<LocationData> getCurrentLocation() async {
    await _requirePermission();
    try {
      return _point(
        await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
            timeLimit: Duration(seconds: 10),
          ),
        ),
      );
    } on TimeoutException {
      final cached = await Geolocator.getLastKnownPosition();
      if (cached != null &&
          DateTime.now().difference(cached.timestamp) <=
              const Duration(minutes: 5)) {
        return _point(cached);
      }
      throw StateError('A recent location fix is unavailable.');
    }
  }

  @override
  Stream<LocationData> watchLocation() async* {
    await _requirePermission();
    yield* Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 50,
      ),
    ).map(_point);
  }
}
