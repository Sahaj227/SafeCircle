import '../models/responder_incident_summary.dart';

abstract interface class ResponderRepository {
  Future<ResponderProfile> getResponderProfile();

  Stream<ResponderProfile> watchResponderProfile();

  Future<ResponderProfile> setOptIn({required bool optedIn});

  Future<ResponderProfile> setAvailability({required bool isAvailable});

  Stream<List<ResponderAssignment>> watchAssignedIncidents();

  Future<void> acknowledgeIncident(String incidentId);

  Future<void> resolveIncident(String incidentId);
}
