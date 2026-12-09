import '../models/emergency_summary.dart';
import '../models/emergency_message_translation.dart';
import '../models/formatted_emergency_message.dart';

abstract interface class AiRepository {
  Future<EmergencySummary> generateEmergencySummary({
    required String incidentId,
    required String locale,
    bool includeLocation = false,
    bool translate = false,
  });

  /// Returns a draft translation for the user to review before sharing.
  Future<EmergencyMessageTranslation> translateEmergencyMessage({
    required String messageId,
    required String sourceLanguage,
    required String targetLanguage,
  });

  /// Returns a draft only; the caller must collect user approval before sharing it.
  Future<FormattedEmergencyMessage> formatEmergencyMessage({
    required String message,
    required String language,
    String? selectedEmergencyCategory,
  });
}
