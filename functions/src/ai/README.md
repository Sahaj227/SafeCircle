# Emergency summary callable

`generateEmergencySummary` uses the existing callable contract `{ incidentId, locale, includeLocation?, translate? }`. It loads the incident from Firestore, allows the owner or assigned responder, and derives status, creation time, location and acknowledgement from server data. Only the owner can request location in the response. The callable does not accept status, notification or coordinate claims from the Flutter client.

The pure `EmergencySummaryInput` interface in `summary.ts` contains the validated facts passed to the summary generator. The prompt excludes incident ID, latitude, longitude and accuracy. The model is told to use only the verified fields and not infer an emergency type or claim that help arrived. The backend constructs structured fields from verified input and returns a deterministic fallback on model, JSON or output validation failure.

Notification states are independently represented as `sent`, `delivered`, and responder acknowledgement. The current shared Firestore schema has no authoritative delivery receipt fields, so sent and delivered are returned as `unknown` until the notifications workstream adds a backend-owned source. Acknowledgement comes from the incident status and `acknowledgedBy`.

## Gemini configuration

For deployment, set the key as a Firebase Secret Manager secret:

```sh
firebase functions:secrets:set GEMINI_API_KEY
```

The deployed function binds this secret; the key must never be placed in Flutter configuration. The model defaults to `gemini-2.5-flash`. To override it for the Functions runtime, set `GEMINI_MODEL` in the Functions environment configuration.

For emulator use, create `functions/.secret.local` with `GEMINI_API_KEY=your-local-key` and optionally set `GEMINI_MODEL` in `functions/.env.demo-safecircle`. Keep both local files out of version control. The emulator can also exercise the deterministic fallback when the Gemini secret is unavailable. Firebase documents `.secret.local` as the emulator override for Secret Manager values: [Configure environment and secrets](https://firebase.google.com/docs/functions/config-env).

## Example

Callable request data:

```json
{
  "incidentId": "incident-demo-123",
  "locale": "en",
  "includeLocation": true,
  "translate": false
}
```

Example response (the incident, timestamp and location values are read from Firestore):

```json
{
  "incidentReference": "incident-demo-123",
  "incidentStatus": "open",
  "summary": "An incident is open. Notification sent: unknown; delivered: unknown. Responder acknowledgement: not acknowledged.",
  "createdAt": "2026-12-09T10:00:00.000Z",
  "locationSharingStatus": "shared",
  "location": {
    "latitude": 12.9716,
    "longitude": 77.5946,
    "accuracy": 18
  },
  "notificationStatus": {
    "sent": "unknown",
    "delivered": "unknown"
  },
  "responderAcknowledgementStatus": "not_acknowledged",
  "selectedLanguage": "en",
  "translatedMessage": "",
  "translationStatus": "not_requested",
  "source": "gemini"
}
```

## Run tests and emulator

From the repository root, install the Functions dependencies and run the checks:

```sh
npm --prefix functions ci
npm --prefix functions run build
npm --prefix functions test
```

Start the local services using the existing Firebase configuration:

```sh
firebase emulators:start --only auth,firestore,functions --project demo-safecircle
```

The callable endpoint is `http://localhost:5001/demo-safecircle/us-central1/generateEmergencySummary`. Call it through the Firebase callable SDK while connected to the Auth and Functions emulators. Seed an incident document using the existing `docs/database-schema.md` fields and authenticate as its `userId` or an assigned responder. Exercise the fallback by omitting the local Gemini secret; use a local-only key to exercise Gemini.

## Multilingual emergency language bridge

`translateEmergencyMessage` accepts only a catalog `messageId` and source/target language codes. The initial language set is English (`en`), Hindi (`hi`), and Tamil (`ta`). Tamil is selected as the additional regional language because Google's Gemini model language documentation includes Tamil and Hindi among its supported languages ([supported languages](https://docs.cloud.google.com/gemini/platform/models/google-models)). The built-in short phrase catalog also provides a deterministic fallback for every supported phrase/language pair.

Callable request data:

```json
{
  "messageId": "need_help",
  "sourceLanguage": "en",
  "targetLanguage": "hi"
}
```

Response:

```json
{
  "messageId": "need_help",
  "originalMessage": "I need help now. Please contact me.",
  "translatedMessage": "मुझे अभी मदद चाहिए। कृपया मुझसे संपर्क करें।",
  "sourceLanguage": "en",
  "targetLanguage": "hi",
  "requiresUserReview": true,
  "translationStatus": "translated"
}
```

Catalog keys are `need_help`, `call_me`, and `unsafe`. The translated text is a draft: Person 1's Flutter screen should show both the original and translated text, let the user edit or reject the draft, and only share it after the user confirms. The callable has no notification side effect, so a successful translation must never be displayed as delivered. The catalog's Hindi and Tamil phrases should receive native-speaker review before production use.

The endpoint URL under the Functions emulator is `http://localhost:5001/demo-safecircle/us-central1/translateEmergencyMessage`. Use the same `firebase emulators:start --only auth,firestore,functions --project demo-safecircle` command above. Sign in through the Auth emulator and invoke the callable via the Firebase callable SDK; no incident document is required for these predefined messages.

Person 1 can integrate this through `AiRepository.translateEmergencyMessage`. The concrete adapter should call `FirebaseFunctions.instance.httpsCallable('translateEmergencyMessage')` with the three request fields, then map the response to `EmergencyMessageTranslation`. The UI should show both original and translated text, allow editing or rejection, and wait for user confirmation before passing the draft to a notification flow. A successful translation response is not a send or delivery receipt.

## AI Emergency Message Formatter

The `formatEmergencyMessage` callable accepts `{ message, language, selectedEmergencyCategory? }`. It supports `en`, `hi`, and `ta`, requires Firebase Auth, rejects blank or control-character input, limits messages to 500 characters, and allows at most five calls per authenticated UID in a fixed 60-second window. A global `maxInstances` cap limits concurrency. Rate-limit records store only a SHA-256 hash of the UID, the window start, and a request count; message text is never stored. Gemini credentials remain in the existing `GEMINI_API_KEY` Secret Manager binding.

Before sending text to Gemini, the formatter masks common personal literals such as phone numbers, emails, URLs, quoted spans, numeric IDs, address patterns, and capitalized names. It restores each placeholder only if Gemini returns it exactly once; otherwise it returns the original text. The selected category is never included in the prompt and is echoed unchanged. This reduces personal data exposure while keeping input short. User text is always treated as untrusted content; the prompt forbids adding facts, interpreting danger, or claiming help was contacted or arrived.

Example request:

```json
{
  "message": "I need help. I don't know this area and I feel unsafe.",
  "language": "en",
  "selectedEmergencyCategory": "personal_safety"
}
```

Example response:

```json
{
  "originalMessage": "I need help. I don't know this area and I feel unsafe.",
  "formattedMessage": "I need help. I feel unsafe in an unfamiliar area.",
  "language": "en",
  "selectedEmergencyCategory": "personal_safety",
  "requiresUserReview": true,
  "source": "gemini"
}
```

On model/network/JSON/validation failure, `formattedMessage` is exactly the original text and `source` is `fallback`. Person 1 can call `AiRepository.formatEmergencyMessage`, show original and generated versions together, then require a distinct user approval action before allowing the message into any send flow. Never send directly from the formatter response handler.

## Community Safety Pulse categorization

`community_report_categorizer.ts` contains the pure validation, PII masking, approved category list, fixed public-description templates, and deterministic fallback. `community_report_callable.ts` defines the authenticated `categorizeCommunitySafetyReport` callable. The caller supplies only report text; location fields and client-selected categories are rejected. Reports are limited to 2,000 characters and the hashed-UID rate limiter permits five calls per 60-second window.

Callable request:

```json
{
  "report": "A streetlight near the park is not working."
}
```

Response:

```json
{
  "originalReport": "A streetlight near the park is not working.",
  "category": "broken_streetlight",
  "shortDescription": "A streetlight issue was reported. This report is unverified.",
  "verificationStatus": "unverified",
  "requiresModeration": true,
  "source": "gemini"
}
```

Approved categories are `broken_streetlight`, `poorly_maintained_walkway`, `closed_participating_help_location`, `accessibility_issue`, `other_infrastructure_issue`, and `insufficient_information`. Public descriptions are fixed templates, never model-generated text, so names, contact details, exact addresses, and other report text cannot leak into those descriptions. The `originalReport` response field is private submission content and must never be published as the community summary.

If Gemini fails or returns an invalid category, the service uses a deterministic keyword fallback. The category set contains no danger, credibility, severity, or safety-rating outcome. Every result stays `unverified` and requires moderation. This callable only categorizes a draft; it does not write `safety_reports`, choose a location, set a safety rating, or publish anything.

The module declares the `GEMINI_API_KEY` secret server-side and uses the existing `GEMINI_MODEL` setting. To make the callable deployable, the Functions entry point must re-export it:

```ts
export { categorizeCommunitySafetyReport } from "./ai/community_report_callable.js";
```

This entry-point edit is intentionally left to the integration owner because the requested write scope is the AI module. No location model or Firestore schema was changed. Person 3 can connect moderation/persistence later using the category and `verificationStatus` fields without treating an unverified draft as a confirmed report.

Categorizer unit tests are in `functions/tests/community_report_categorizer.test.mjs`; run them after the TypeScript build with:

```sh
npm --prefix functions run build
node --test functions/tests/community_report_categorizer.test.mjs
```
