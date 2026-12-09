import '../../../data/datasources/firebase_api.dart';
import '../../../data/models/location_data.dart';

class ResponderRepository {
  ResponderRepository(this.api, this.uid);
  final FirebaseApi api;
  final String uid;

  Stream<Json?> watchStatus() =>
      api.firestore.doc('responders/$uid').snapshots().map((row) => row.data());

  Future<void> optIn(bool value) async {
    await api.call('registerAsResponder', {'optedIn': value});
  }

  Future<void> setAvailability(LocationData? location) async {
    await api.call('setResponderAvailability', {
      'available': location != null,
      'consent': location != null,
      if (location != null) 'location': location.toJson(),
    });
  }
}
