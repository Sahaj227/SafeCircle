import '../../../data/models/journey.dart';

abstract interface class JourneyRepository {
  Stream<Journey?> watchActiveJourney();
  Future<Journey> startJourney({
    required double destinationLatitude,
    required double destinationLongitude,
    required Duration checkInInterval,
  });
  Future<void> checkIn(String journeyId);
  Future<void> endJourney(String journeyId);
}
