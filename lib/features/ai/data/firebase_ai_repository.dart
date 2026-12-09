import 'package:cloud_functions/cloud_functions.dart';

import '../models/emergency_message_translation.dart';
import '../models/emergency_summary.dart';
import '../models/formatted_emergency_message.dart';
import 'ai_repository.dart';
import 'ai_repository_errors.dart';

/// Callable adapter. Firebase is initialized once by the existing FirebaseConfig.
class FirebaseAiRepository implements AiRepository {
  FirebaseAiRepository({FirebaseFunctions? functions})
    : _functions = functions ?? FirebaseFunctions.instance;

  final FirebaseFunctions _functions;

  @override
  Future<EmergencySummary> generateEmergencySummary({
    required String incidentId,
    required String locale,
    bool includeLocation = false,
    bool translate = false,
  }) async {
    final data = await _call('generateEmergencySummary', {
      'incidentId': incidentId,
      'locale': locale,
      'includeLocation': includeLocation,
      'translate': translate,
    });
    final notification = _asMap(data['notificationStatus']);
    final location = _optionalMap(data['location']);
    return EmergencySummary(
      incidentReference: _requiredString(data, 'incidentReference'),
      incidentStatus: _requiredString(data, 'incidentStatus'),
      summary: _requiredString(data, 'summary'),
      createdAt: _dateTime(data['createdAt']),
      locationSharingStatus: _requiredString(data, 'locationSharingStatus'),
      latitude: _optionalDouble(location['latitude']),
      longitude: _optionalDouble(location['longitude']),
      locationAccuracy: _optionalDouble(location['accuracy']),
      notificationStatus: EmergencyNotificationStatus(
        sent: _requiredString(notification, 'sent'),
        delivered: _requiredString(notification, 'delivered'),
      ),
      responderAcknowledgementStatus: _requiredString(data, 'responderAcknowledgementStatus'),
      selectedLanguage: _requiredString(data, 'selectedLanguage'),
      translatedMessage: _optionalString(data['translatedMessage']) ?? '',
      translationStatus: _requiredString(data, 'translationStatus'),
      source: _requiredString(data, 'source'),
    );
  }

  @override
  Future<EmergencyMessageTranslation> translateEmergencyMessage({
    required String messageId,
    required String sourceLanguage,
    required String targetLanguage,
  }) async {
    final data = await _call('translateEmergencyMessage', {
      'messageId': messageId,
      'sourceLanguage': sourceLanguage,
      'targetLanguage': targetLanguage,
    }, invalidArgumentMeansUnsupportedLanguage: true);
    return EmergencyMessageTranslation(
      messageId: _requiredString(data, 'messageId'),
      originalMessage: _requiredString(data, 'originalMessage'),
      translatedMessage: _requiredString(data, 'translatedMessage'),
      sourceLanguage: _requiredString(data, 'sourceLanguage'),
      targetLanguage: _requiredString(data, 'targetLanguage'),
      requiresUserReview: data['requiresUserReview'] == true,
      translationStatus: _requiredString(data, 'translationStatus'),
    );
  }

  @override
  Future<FormattedEmergencyMessage> formatEmergencyMessage({
    required String message,
    required String language,
    String? selectedEmergencyCategory,
  }) async {
    final data = await _call('formatEmergencyMessage', {
      'message': message,
      'language': language,
      if (selectedEmergencyCategory != null)
        'selectedEmergencyCategory': selectedEmergencyCategory,
    });
    return FormattedEmergencyMessage(
      originalMessage: _requiredString(data, 'originalMessage'),
      formattedMessage: _requiredString(data, 'formattedMessage'),
      language: _requiredString(data, 'language'),
      selectedEmergencyCategory: _optionalString(data['selectedEmergencyCategory']),
      requiresUserReview: data['requiresUserReview'] == true,
      source: _requiredString(data, 'source'),
    );
  }

  Future<Map<String, dynamic>> _call(
    String name,
    Map<String, Object?> request, {
    bool invalidArgumentMeansUnsupportedLanguage = false,
  }) async {
    try {
      final result = await _functions.httpsCallable(name).call<Object?>(request);
      return _asMap(result.data);
    } on FirebaseFunctionsException catch (error) {
      if (invalidArgumentMeansUnsupportedLanguage && error.code == 'invalid-argument') {
        throw const AiUnsupportedLanguageException();
      }
      if (const {'unavailable', 'deadline-exceeded', 'cancelled'}.contains(error.code)) {
        throw const AiNetworkException();
      }
      if (error.code == 'unauthenticated') throw const AiAuthenticationException();
      if (error.code == 'permission-denied') throw const AiPermissionException();
      if (error.code == 'resource-exhausted') throw const AiRateLimitException();
      throw const AiServiceException();
    } catch (error) {
      if (error is AiNetworkException || error is AiUnsupportedLanguageException ||
          error is AiAuthenticationException || error is AiPermissionException ||
          error is AiRateLimitException || error is AiServiceException) rethrow;
      throw const AiNetworkException();
    }
  }
}

Map<String, dynamic> _asMap(Object? value) {
  if (value is Map) return Map<String, dynamic>.from(value);
  throw const AiServiceException('The server returned an unexpected response.');
}

Map<String, dynamic> _optionalMap(Object? value) {
  if (value == null) return <String, dynamic>{};
  return _asMap(value);
}

String _requiredString(Map<String, dynamic> data, String key) {
  final value = data[key];
  if (value is String) return value;
  throw const AiServiceException('The server response is missing required details.');
}

String? _optionalString(Object? value) => value is String ? value : null;

double? _optionalDouble(Object? value) => value is num ? value.toDouble() : null;

DateTime _dateTime(Object? value) {
  if (value is DateTime) return value;
  if (value is String) {
    final parsed = DateTime.tryParse(value);
    if (parsed != null) return parsed.toLocal();
  }
  throw const AiServiceException('The server response has an invalid timestamp.');
}
