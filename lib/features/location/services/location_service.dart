import '../../../data/models/location_data.dart';

abstract interface class LocationService {
  Future<LocationData> getCurrentLocation();
  Stream<LocationData> watchLocation();
}
