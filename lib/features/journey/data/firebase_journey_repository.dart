import 'dart:async';

import '../../../data/datasources/firebase_api.dart';
import '../../../data/models/journey.dart';
import '../../../data/models/location_data.dart';
import 'journey_repository.dart';

class FirebaseJourneyRepository implements JourneyRepository {
  FirebaseJourneyRepository(this.api, this.uid);
  final FirebaseApi api;
  final String uid;

  @override
  Stream<Journey?> watchActiveJourney() {
    StreamSubscription<Journey?>? detail;
    String? current;
    return Stream.multi((controller) {
      final active = api.firestore
          .doc('active_journeys/$uid')
          .snapshots()
          .listen((record) {
            final id = record.data()?['id'] as String?;
            if (id == current && detail != null) return;
            detail?.cancel();
            detail = null;
            current = id;
            if (id == null) {
              controller.add(null);
            } else {
              detail = api.firestore
                  .doc('journeys/$id')
                  .snapshots()
                  .map(
                    (row) =>
                        row.exists ? Journey.fromJson(id, row.data()!) : null,
                  )
                  .listen(controller.add, onError: controller.addError);
            }
          }, onError: controller.addError);
      controller.onCancel = () async {
        await active.cancel();
        await detail?.cancel();
      };
    });
  }

  @override
  Future<String> startJourney({
    required String destination,
    required int expectedMinutes,
    required Duration checkInInterval,
    bool locationConsent = false,
    bool autoEscalate = false,
  }) async {
    final row = await api.map('startJourney', {
      'destination': destination,
      'expectedMinutes': expectedMinutes,
      'checkInIntervalSeconds': checkInInterval.inSeconds,
      'locationConsent': locationConsent,
      'autoEscalate': autoEscalate,
    });
    return row['id'] as String;
  }

  @override
  Future<void> checkIn(String journeyId) async {
    await api.call('checkIn', {'journeyId': journeyId});
  }

  @override
  Future<void> endJourney(String journeyId) async {
    await api.call('endJourney', {'journeyId': journeyId});
  }

  @override
  Future<void> updateLocation(String journeyId, LocationData location) async {
    await api.call('updateJourneyLocation', {
      'journeyId': journeyId,
      'location': location.toJson(),
    });
  }
}
