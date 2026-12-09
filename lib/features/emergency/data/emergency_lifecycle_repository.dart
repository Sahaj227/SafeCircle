import '../../../data/models/incident.dart';
import '../models/emergency_incident_details.dart';
import 'emergency_repository.dart';

/// Extended lifecycle interface matching `functions/src/emergency/` while
/// keeping [EmergencyRepository] backward-compatible for all consumers.
abstract interface class EmergencyLifecycleRepository
    implements EmergencyRepository {
  Future<EmergencyIncidentDetails> getIncidentDetails(String incidentId);

  Stream<EmergencyIncidentDetails> watchIncidentDetails(String incidentId);

  Future<EmergencyIncidentDetails> triggerEscalation(
    String incidentId, {
    String? reason,
  });

  Future<void> closeIncident(String incidentId, {String? closureReason});

  /// Helper to convert a coarse [Incident] snapshot when detailed fields
  /// have not loaded yet.
  static EmergencyIncidentDetails fallbackDetails(Incident incident) {
    return EmergencyIncidentDetails(
      incident: incident,
      requestId: '',
      lifecycleState: EmergencyLifecycleState.fromSharedStatus(incident.status),
      assignedResponderIds: const [],
      notifiedRecipientIds: const [],
      escalationLevel: 0,
      updatedAt: incident.createdAt,
      events: const [],
    );
  }
}
