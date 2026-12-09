# API contracts

Use the Dart interfaces below to build screens and fakes. These are the proposed integration contracts. The starter backend exports only `health`, an HTTP endpoint that responds with `{ "status": "ok" }`.

| Feature | Dart interface | Integration surface |
| --- | --- | --- |
| Auth | [`AuthRepository`](../lib/features/auth/data/auth_repository.dart) | Firebase Auth for `getCurrentUser`, `watchAuthState`, `login`, `register`, `sendPasswordReset` and `logout`. |
| Profile | [`ProfileRepository`](../lib/features/profile/data/profile_repository.dart) | Current user's profile and emergency contacts in Firestore. |
| SOS and responder | [`EmergencyRepository`](../lib/features/emergency/data/emergency_repository.dart) | Cloud Functions for mutations. Use a Firestore listener for `watchIncident` once server writes and read rules are in place. |
| Location | [`LocationService`](../lib/features/location/services/location_service.dart) | Device location for `getCurrentLocation` and `watchLocation`. Report permission and service failures to the caller. |
| Journey | [`JourneyRepository`](../lib/features/journey/data/journey_repository.dart) | Authenticated calls to start, check in or end. Read the current user's active journey through a listener. |
| Safe places | [`SafePlacesRepository`](../lib/features/safe_places/data/safe_places_repository.dart) | `getNearbySafePlaces` callable returns approved places near the provided origin. |
| AI | [`AiRepository`](../lib/features/ai/data/ai_repository.dart) | `generateEmergencySummary` callable returns editable text for review. |
| Notifications | [`NotificationService`](../lib/core/services/notifications/notification_service.dart) | Client requests permission and manages its device token. `sendNotification` is an internal backend operation triggered by an authorized event. |

## Callable payloads

| Callable | Request data | Response data |
| --- | --- | --- |
| `createIncident` | `{ requestId, location }` | An `Incident` with `id`, `userId`, `status`, `location`, `createdAt` and optional `acknowledgedBy`. Retry the same submission with the same `requestId`. |
| `acknowledgeIncident` | `{ incidentId }` | `{}`. An assigned responder may acknowledge. Repeating the same successful acknowledgement is safe. |
| `resolveIncident` | `{ incidentId }` | `{}`. The incident owner or an authorized assigned responder may resolve. Repeating the same successful resolution is safe. |
| `startJourney` | `{ destinationLatitude, destinationLongitude, checkInIntervalSeconds }` | A `Journey` with `id`, `userId`, `destinationLatitude`, `destinationLongitude`, `status`, `startedAt`, `checkInDueAt` and optional `lastCheckInAt`. |
| `checkIn` | `{ journeyId }` | `{}`. Server records the check-in and calculates the next due time for an active journey. |
| `endJourney` | `{ journeyId }` | `{}`. Server marks the active journey ended. |
| `getNearbySafePlaces` | `{ origin, radiusMeters }` | `{ places }` with entries containing `id`, `name`, `address`, `latitude` and `longitude`. |
| `generateEmergencySummary` | `{ incidentId, locale }` | `{ incidentId, text, locale }`. Scope access to a caller authorized for that incident. |

For callable JSON, use ISO 8601 UTC strings for dates. `location` and `origin` have `latitude`, `longitude`, `capturedAt` and optional `accuracyMeters`. The server derives the caller UID from the auth context. Use `unauthenticated`, `permission-denied`, `invalid-argument`, `not-found` or `failed-precondition` for the corresponding callable failures and map them to user-facing feedback inside the feature.
