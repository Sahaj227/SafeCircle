import '../../../data/datasources/firebase_api.dart';
import '../../../data/models/location_data.dart';
import '../../../data/models/safe_place.dart';
import 'safe_places_repository.dart';

class FirebaseSafePlacesRepository implements SafePlacesRepository {
  FirebaseSafePlacesRepository(this.api);
  final FirebaseApi api;

  @override
  Future<List<SafePlace>> getNearbySafePlaces({
    required LocationData origin,
    required int radiusMeters,
  }) async {
    final row = await api.map('getNearbySafePlaces', {
      'origin': origin.toJson(),
      'radiusMeters': radiusMeters,
    });
    return (row['places'] as List)
        .map((value) => SafePlace.fromJson(json(value)))
        .toList();
  }

  Future<String?> verifyQr(String payload) async {
    final row = await api.map('verifySafePlaceQR', {'payload': payload});
    return row['verified'] == true ? row['safePlaceId'] as String : null;
  }
}
