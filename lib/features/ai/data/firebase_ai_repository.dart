import '../../../data/datasources/firebase_api.dart';
import '../models/emergency_summary.dart';
import 'ai_repository.dart';

class FirebaseAiRepository implements AiRepository {
  FirebaseAiRepository(this.api);
  final FirebaseApi api;

  Future<String> nextSituationQuestion(
    String id,
    String locale,
    int step,
    String topic,
  ) async {
    final result = await api.map('nextSituationQuestion', {
      'incidentId': id,
      'locale': locale,
      'step': step,
      'topic': topic,
    });
    return result['question'] as String;
  }

  @override
  Future<EmergencySummary> generateEmergencySummary({
    required String incidentId,
    required String locale,
  }) async {
    final row = await api.map('generateEmergencySummary', {
      'incidentId': incidentId,
      'locale': locale,
    });
    return EmergencySummary(
      incidentId: row['incidentId'] as String,
      text: row['text'] as String,
      locale: row['locale'] as String,
      usedFallback: row['usedFallback'] as bool,
    );
  }

  Future<Json> format(String message, String language, String category) =>
      api.map('formatEmergencyMessage', {
        'message': message,
        'language': language,
        'emergencyCategory': category,
      });

  Future<Json> translate(String message, String source, String target) =>
      api.map('translateEmergencyMessage', {
        'message': message,
        'sourceLanguage': source,
        'targetLanguage': target,
      });
}
