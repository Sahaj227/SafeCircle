import '../../../data/datasources/firebase_api.dart';
import '../../../data/models/location_data.dart';

class SafetyReportsRepository {
  SafetyReportsRepository(this.api);
  final FirebaseApi api;

  Future<List<Json>> list() async {
    final result = await api.map('listSafetyReports');
    return (result['reports'] as List).map(json).toList();
  }

  Future<void> submit(
    String requestId,
    String category,
    String description,
    LocationData? area,
  ) async {
    await api.call('createSafetyReport', {
      'requestId': requestId,
      'category': category,
      'description': description,
      if (area != null) ...{
        'locationSharingConsented': true,
        'location': area.toJson(),
      },
    });
  }
}
