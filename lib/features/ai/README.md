# SafeCircle AI screens

The presentation layer accepts the existing `AiRepository`; no screen initializes Firebase. Use `MockAiRepository` while building UI and `FirebaseAiRepository` after FirebaseConfig has been initialized by the app.

## Screens

- `EmergencySummaryScreen` loads a summary for the provided incident ID and presents notification sent, notification delivered, and responder acknowledgement as separate values.
- `EmergencyMessageFormatterScreen` keeps the user's original text visible, displays the formatter result as a draft, and requires an explicit approve/reject choice. Approval is local UI state only; it does not send anything.
- `LanguageBridgeScreen` requests one of the predefined phrases in English, Hindi, or Tamil, shows both language versions, and requires review. It never sends or reports delivery.
- `AiToolsScreen` is an optional feature entry point that can be pushed from the app shell.

## Main navigation connection

Person 1 can construct one repository at the app composition boundary and push the feature entry screen or any individual screen:

```dart
final AiRepository aiRepository = FirebaseAiRepository();

Navigator.of(context).push(MaterialPageRoute<void>(
  builder: (_) => AiToolsScreen(
    repository: aiRepository,
    incidentId: activeIncident.id,
  ),
));
```

For early UI work, replace `FirebaseAiRepository()` with `const MockAiRepository()`. If routes are preferred, add route builders in `lib/app/router.dart` and provide the repository from the existing app composition; this feature does not modify the router.

## Backend integration

`FirebaseAiRepository` calls the existing callable names and request shapes documented in `docs/api-contracts.md`: `generateEmergencySummary`, `formatEmergencyMessage`, and `translateEmergencyMessage`. It uses `FirebaseFunctions.instance` and depends on the app's existing Firebase setup. It has no API key, Firebase initialization, or direct Firestore access.

The formatter currently accepts a language and optional selected category through the repository interface. The Language Bridge sends only a predefined `messageId`, source language, and target language. Backend fallback results are labeled in the UI. Network or callable errors keep the input intact and provide a retry action.

Run widget tests with `flutter test test/features/ai/ai_screens_test.dart`. The Firebase adapter itself can be exercised against the Functions emulator after signing in through the Auth emulator; widget tests use a fake repository and need no Firebase project.
