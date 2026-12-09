import '../../../data/models/location_data.dart';
import '../../../data/models/safe_place.dart';

abstract interface class SafePlacesRepository {
  Future<List<SafePlace>> getNearbySafePlaces({
    required LocationData origin,
    required int radiusMeters,
  });
}
