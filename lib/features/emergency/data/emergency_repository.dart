import '../../../data/models/incident.dart';
import '../../../data/models/location_data.dart';

abstract interface class EmergencyRepository {
  Future<Incident> createIncident({
    required String requestId,
    LocationData? location,
    bool consent = false,
  });
  Stream<Incident> watchIncident(String incidentId);
  Future<void> acknowledgeIncident(String incidentId);
  Future<void> resolveIncident(String incidentId);
  Future<void> closeIncident(String incidentId);
}
