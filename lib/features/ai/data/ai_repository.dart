import '../models/emergency_summary.dart';

abstract interface class AiRepository {
  Future<EmergencySummary> generateEmergencySummary({
    required String incidentId,
    required String locale,
  });
}
