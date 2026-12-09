import '../models/emergency_message_translation.dart';
import '../models/emergency_summary.dart';
import '../models/formatted_emergency_message.dart';
import 'ai_repository.dart';
import 'ai_repository_errors.dart';

/// Local-only deterministic repository for screen development and previews.
class MockAiRepository implements AiRepository {
  const MockAiRepository();

  @override
  Future<EmergencySummary> generateEmergencySummary({
    required String incidentId,
    required String locale,
    bool includeLocation = false,
    bool translate = false,
  }) async => EmergencySummary(
    incidentReference: incidentId,
    incidentStatus: 'open',
    summary: 'An incident is open. Notification sent: unknown; delivered: unknown. Responder acknowledgement: not acknowledged.',
    createdAt: DateTime.utc(2026, 1, 1, 12).toLocal(),
    locationSharingStatus: includeLocation ? 'shared' : 'not_shared',
    notificationStatus: const EmergencyNotificationStatus(sent: 'unknown', delivered: 'unknown'),
    responderAcknowledgementStatus: 'not_acknowledged',
    selectedLanguage: locale,
    translatedMessage: '',
    translationStatus: translate ? 'fallback' : 'not_requested',
    source: 'mock',
  );

  @override
  Future<FormattedEmergencyMessage> formatEmergencyMessage({
    required String message,
    required String language,
    String? selectedEmergencyCategory,
  }) async => FormattedEmergencyMessage(
    originalMessage: message,
    formattedMessage: message.trim(),
    language: language,
    selectedEmergencyCategory: selectedEmergencyCategory,
    requiresUserReview: true,
    source: 'fallback',
  );

  @override
  Future<EmergencyMessageTranslation> translateEmergencyMessage({
    required String messageId,
    required String sourceLanguage,
    required String targetLanguage,
  }) async {
    const phrases = <String, Map<String, String>>{
      'need_help': {
        'en': 'I need help now. Please contact me.',
        'hi': 'मुझे अभी मदद चाहिए। कृपया मुझसे संपर्क करें।',
        'ta': 'எனக்கு இப்போது உதவி தேவை. தயவுசெய்து என்னைத் தொடர்பு கொள்ளுங்கள்.',
      },
      'call_me': {
        'en': 'Please call me as soon as possible.',
        'hi': 'कृपया मुझे जल्द से जल्द कॉल करें।',
        'ta': 'தயவுசெய்து என்னை விரைவில் அழைக்கவும்.',
      },
      'unsafe': {
        'en': 'I do not feel safe. Please stay with me.',
        'hi': 'मुझे सुरक्षित महसूस नहीं हो रहा है। कृपया मेरे साथ रहें।',
        'ta': 'நான் பாதுகாப்பாக உணரவில்லை. தயவுசெய்து என்னுடன் இருங்கள்.',
      },
    };
    final phrase = phrases[messageId];
    final original = phrase?[sourceLanguage];
    final translated = phrase?[targetLanguage];
    if (original == null || translated == null) throw const AiUnsupportedLanguageException();
    return EmergencyMessageTranslation(
      messageId: messageId,
      originalMessage: original,
      translatedMessage: translated,
      sourceLanguage: sourceLanguage,
      targetLanguage: targetLanguage,
      requiresUserReview: true,
      translationStatus: sourceLanguage == targetLanguage ? 'unchanged' : 'fallback',
    );
  }
}
