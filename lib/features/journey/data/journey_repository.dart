import '../../../data/models/journey.dart';
import '../../../data/models/location_data.dart';

abstract interface class JourneyRepository {
  Stream<Journey?> watchActiveJourney();
  Future<String> startJourney({
    required String destination,
    required int expectedMinutes,
    required Duration checkInInterval,
    bool locationConsent = false,
    bool autoEscalate = false,
  });
  Future<void> checkIn(String journeyId);
  Future<void> endJourney(String journeyId);
  Future<void> updateLocation(String journeyId, LocationData location);
}
