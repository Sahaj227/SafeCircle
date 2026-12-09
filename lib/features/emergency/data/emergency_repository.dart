import '../../../data/models/incident.dart';
import '../../../data/models/location_data.dart';

abstract interface class EmergencyRepository {
  /// Uses the same request ID when retrying a single SOS submission.
  Future<Incident> createIncident({
    required String requestId,
    required LocationData location,
  });

  Stream<Incident> watchIncident(String incidentId);
  Future<void> acknowledgeIncident(String incidentId);
  Future<void> resolveIncident(String incidentId);
}
