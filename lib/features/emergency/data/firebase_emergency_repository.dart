import '../../../data/datasources/firebase_api.dart';
import '../../../data/models/incident.dart';
import '../../../data/models/location_data.dart';
import '../../profile/models/user_profile.dart';
import '../models/incident_event.dart';
import 'emergency_repository.dart';

class FirebaseEmergencyRepository implements EmergencyRepository {
  FirebaseEmergencyRepository(this.api, this.uid, {this.localProfile});
  final FirebaseApi api;
  final String uid;
  final Future<UserProfile?> Function()? localProfile;

  Stream<String?> watchActiveIncident() => api.firestore
      .doc('active_incidents/$uid')
      .snapshots()
      .map((row) => row.data()?['id'] as String?);

  @override
  Future<Incident> createIncident({
    required String requestId,
    LocationData? location,
    bool consent = false,
  }) async {
    final profile = await localProfile?.call();
    if (localProfile != null && profile == null) {
      throw StateError('Set up your profile before sending an alert.');
    }
    final row = await api.map('createIncident', {
      'requestId': requestId,
      'consent': consent,
      if (location != null) 'location': location.toJson(),
      if (profile != null)
        'reporter': {
          'displayName': profile.displayName,
          'phoneNumber': profile.phoneNumber,
        },
    });
    return Incident.fromJson(row['id'] as String, row);
  }

  @override
  Stream<Incident> watchIncident(String incidentId) =>
      api.firestore.doc('incidents/$incidentId').snapshots().map((row) {
        if (!row.exists) throw StateError('The incident could not be found.');
        return Incident.fromJson(row.id, row.data()!);
      });

  Stream<List<IncidentEvent>> watchHistory(String id) => api.firestore
      .collection('incidents/$id/incident_events')
      .orderBy('createdAt', descending: true)
      .limit(30)
      .snapshots()
      .map(
        (snapshot) => [
          for (final row in snapshot.docs)
            IncidentEvent(
              id: row.id,
              incidentId: id,
              type: row.get('type') as String,
              actorUserId: row.get('actorUserId') as String,
              createdAt: date(row.data()['createdAt']),
            ),
        ],
      );

  Future<void> _change(String verb, String id) async =>
      await api.call(verb, {'incidentId': id});

  @override
  Future<void> acknowledgeIncident(String incidentId) =>
      _change('acknowledgeIncident', incidentId);
  @override
  Future<void> resolveIncident(String incidentId) =>
      _change('resolveIncident', incidentId);
  @override
  Future<void> closeIncident(String incidentId) =>
      _change('closeIncident', incidentId);
  Future<void> stopSharing(String incidentId) =>
      _change('stopSharingLocation', incidentId);
  Future<void> demoAcknowledge(String incidentId) =>
      _change('demoAcknowledge', incidentId);

  Future<void> updateLocation(String id, LocationData fix) async {
    await api.call('updateIncidentLocation', {
      'incidentId': id,
      'location': fix.toJson(),
    });
  }

  Future<void> shareContext(String id, String text) async {
    await api.call('updateIncidentContext', {
      'incidentId': id,
      'context': text,
    });
  }

  Future<Json> drivingRoute(String id, LocationData origin) => api.map(
    'routeToIncident',
    {'incidentId': id, 'responderOrigin': origin.toJson()},
  );
}
