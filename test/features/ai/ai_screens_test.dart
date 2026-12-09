import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:safecircle/features/ai/data/ai_repository.dart';
import 'package:safecircle/features/ai/data/ai_repository_errors.dart';
import 'package:safecircle/features/ai/models/emergency_message_translation.dart';
import 'package:safecircle/features/ai/models/emergency_summary.dart';
import 'package:safecircle/features/ai/models/formatted_emergency_message.dart';
import 'package:safecircle/features/ai/presentation/emergency_message_formatter_screen.dart';
import 'package:safecircle/features/ai/presentation/emergency_summary_screen.dart';
import 'package:safecircle/features/ai/presentation/language_bridge_screen.dart';

void main() {
  testWidgets('summary displays incident and keeps sent, delivered, and acknowledgement separate', (tester) async {
    await tester.pumpWidget(MaterialApp(home: EmergencySummaryScreen(
      repository: _FakeAiRepository(), incidentId: 'incident-42',
    )));
    await tester.pumpAndSettle();

    expect(find.text('incident-42'), findsOneWidget);
    expect(find.text('Notification sent'), findsOneWidget);
    expect(find.text('Notification delivered'), findsOneWidget);
    expect(find.text('Responder acknowledgement'), findsOneWidget);
    expect(find.text('Sent'), findsOneWidget);
    expect(find.text('Unknown'), findsOneWidget);
    expect(find.text('Not Acknowledged'), findsOneWidget);
  });

  testWidgets('formatter shows original and draft and approval does not send', (tester) async {
    final repository = _FakeAiRepository();
    await tester.pumpWidget(MaterialApp(home: EmergencyMessageFormatterScreen(repository: repository)));
    await tester.enterText(find.byKey(const Key('formatter-message-input')), 'I need help. I feel unsafe.');
    await tester.ensureVisible(find.byKey(const Key('format-message-button')));
    await tester.tap(find.byKey(const Key('format-message-button')));
    await tester.pumpAndSettle();

    expect(find.text('I need help. I feel unsafe.'), findsOneWidget);
    expect(find.text('I need help in an unfamiliar area.'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('approve-formatted-message')));
    await tester.tap(find.byKey(const Key('approve-formatted-message')));
    await tester.pumpAndSettle();
    expect(find.textContaining('has not been sent'), findsWidgets);
    expect(repository.sendCount, 0);
  });

  testWidgets('formatter reports network errors without replacing the original input', (tester) async {
    final repository = _FakeAiRepository()..formatError = const AiNetworkException();
    await tester.pumpWidget(MaterialApp(home: EmergencyMessageFormatterScreen(repository: repository)));
    await tester.enterText(find.byKey(const Key('formatter-message-input')), 'Please call me.');
    await tester.ensureVisible(find.byKey(const Key('format-message-button')));
    await tester.tap(find.byKey(const Key('format-message-button')));
    await tester.pumpAndSettle();

    expect(find.text('Connection problem. Check your internet and try again.'), findsOneWidget);
    expect(tester.widget<TextField>(find.byKey(const Key('formatter-message-input'))).controller!.text, 'Please call me.');
  });

  testWidgets('language bridge displays fallback and lets the user approve a draft', (tester) async {
    final repository = _FakeAiRepository()..translationStatus = 'fallback';
    await tester.pumpWidget(MaterialApp(home: LanguageBridgeScreen(repository: repository)));
    await tester.tap(find.byKey(const Key('translate-phrase-button')));
    await tester.pumpAndSettle();

    expect(find.text('Original • English'), findsOneWidget);
    expect(find.text('Translation • Hindi'), findsOneWidget);
    expect(find.text('AI translation is unavailable. Showing the deterministic emergency phrase.'), findsOneWidget);
    expect(find.textContaining('has not been sent'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('approve-translation')));
    await tester.tap(find.byKey(const Key('approve-translation')));
    await tester.pumpAndSettle();
    expect(find.text('Translation approved. It is ready for the next step, but has not been sent.'), findsOneWidget);
    expect(repository.sendCount, 0);
  });

  testWidgets('language bridge exposes unsupported language errors', (tester) async {
    final repository = _FakeAiRepository()..translationError = const AiUnsupportedLanguageException();
    await tester.pumpWidget(MaterialApp(home: LanguageBridgeScreen(repository: repository)));
    await tester.tap(find.byKey(const Key('translate-phrase-button')));
    await tester.pumpAndSettle();

    expect(find.text('That language is not supported. Choose English, Hindi, or Tamil.'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('formatter shows a loading indicator while the backend is pending', (tester) async {
    final repository = _FakeAiRepository()..formatCompleter = Completer<FormattedEmergencyMessage>();
    await tester.pumpWidget(MaterialApp(home: EmergencyMessageFormatterScreen(repository: repository)));
    await tester.enterText(find.byKey(const Key('formatter-message-input')), 'Help me.');
    await tester.ensureVisible(find.byKey(const Key('format-message-button')));
    await tester.tap(find.byKey(const Key('format-message-button')));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    repository.formatCompleter!.complete(_formatted());
    await tester.pumpAndSettle();
    expect(find.text('Clearer draft'), findsOneWidget);
  });
}

class _FakeAiRepository implements AiRepository {
  Object? formatError;
  Object? translationError;
  String translationStatus = 'translated';
  Completer<FormattedEmergencyMessage>? formatCompleter;
  int sendCount = 0;

  @override
  Future<EmergencySummary> generateEmergencySummary({required String incidentId, required String locale, bool includeLocation = false, bool translate = false}) async => EmergencySummary(
    incidentReference: incidentId,
    incidentStatus: 'open',
    summary: 'An incident is open.',
    createdAt: DateTime.utc(2026, 1, 1, 12),
    locationSharingStatus: includeLocation ? 'shared' : 'not_shared',
    notificationStatus: const EmergencyNotificationStatus(sent: 'sent', delivered: 'unknown'),
    responderAcknowledgementStatus: 'not_acknowledged',
    selectedLanguage: locale,
    translatedMessage: '',
    translationStatus: 'not_requested',
    source: 'gemini',
  );

  @override
  Future<FormattedEmergencyMessage> formatEmergencyMessage({required String message, required String language, String? selectedEmergencyCategory}) {
    if (formatError != null) return Future.error(formatError!);
    if (formatCompleter != null) return formatCompleter!.future;
    return Future.value(_formatted(original: message));
  }

  @override
  Future<EmergencyMessageTranslation> translateEmergencyMessage({required String messageId, required String sourceLanguage, required String targetLanguage}) {
    if (translationError != null) return Future.error(translationError!);
    return Future.value(EmergencyMessageTranslation(
      messageId: messageId,
      originalMessage: 'I need help now. Please contact me.',
      translatedMessage: 'मुझे अभी मदद चाहिए। कृपया मुझसे संपर्क करें।',
      sourceLanguage: sourceLanguage,
      targetLanguage: targetLanguage,
      requiresUserReview: true,
      translationStatus: translationStatus,
    ));
  }
}

FormattedEmergencyMessage _formatted({String original = 'I need help. I feel unsafe.'}) => FormattedEmergencyMessage(
  originalMessage: original,
  formattedMessage: 'I need help in an unfamiliar area.',
  language: 'en',
  requiresUserReview: true,
  source: 'gemini',
);
