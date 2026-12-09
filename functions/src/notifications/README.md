# FCM notification backend

## Processing

- `onIncidentCreatedSendNotifications` resolves the incident owner's saved emergency contacts and server-assigned responders when an incident is created.
- `onIncidentAssignmentUpdatedSendNotifications` notifies newly assigned responders after an assignment update.
- `processSosNotificationEscalations` checks active SOS coordination records every minute. It stops after responder acknowledgement, incident closure/resolution, or the configured maximum number of steps.
- Coordination is stored in server-only `notification_coordination/{incidentId}` documents. The scheduled worker re-resolves recipients; deterministic incident/recipient notification IDs prevent duplicate sends. It can reach newly added trusted contacts during an active incident. The shared schema currently has no additional responder pool; new assignments are handled by the existing assignment trigger.
- Recipient settings are stored at `users/{uid}/notification_preferences/sos` and updated with `updateNotificationPreferences`. Settings are `sosAlertsEnabled`, `trustedContactAlertsEnabled`, `responderAlertsEnabled`, and `escalationAlertsEnabled`. Explicit `false` opts out; absent legacy settings default to enabled. Existing `responders/{uid}.isAvailable` and server assignment remain required for responders.
- New incident coordination is limited to 3 starts per owner per 10-minute bucket, 30 assigned responder IDs per incident, and at most 5 escalation steps. Per-recipient deduplication applies across initial and escalation waves.
- Trusted contacts are resolved from their E.164 phone number to a Firebase Auth account. FCM can reach them only if they have a registered SafeCircle app token.
- Responders must be in the server-written `incidents/{id}.assignedResponderIds` set and currently have `responders/{uid}.isAvailable == true`. **Person 2 must keep the assignment set limited to responders whose verification and explicit opt-in have already been confirmed.** This change does not alter the shared incident model or assignment interface.
- Each recipient gets a deterministic notification record ID based on the incident and recipient. A Firestore transaction claims `PENDING` work before FCM sends. Duplicate triggers skip `SENT`/`DELIVERED` and terminal `FAILED` records; transient failures are retried by the Firestore trigger.

## Status meanings

| Status | Meaning |
| --- | --- |
| `PENDING` | Server created and claimed the notification for processing. |
| `SENT` | FCM accepted a send for at least one recipient device. This does not prove delivery. |
| `DELIVERED` | Reserved for a future trusted FCM delivery receipt integration. No current code sets this status. |
| `FAILED` | No send was accepted. Invalid/expired tokens are removed; retryable provider failures are retried. |

Responder acknowledgement remains the incident's separate `acknowledgedBy`/status data. Notification processing does not write or infer responder acknowledgement.

## Token registration

After the user grants notification permission, the Flutter notification adapter should call the authenticated callable `registerNotificationToken` with `{ token, platform: "android" | "ios" }`. Register the current token at sign-in and each token refresh. Call `unregisterNotificationToken` before sign-out. The server stores the token in `users/{uid}/notification_tokens/{sha256(token)}` and uses a server-only hash index so a token belongs to one account. The user can register up to 10 devices. Firestore client rules deny direct token access.

## Example FCM payload

The backend sends an Android/iOS notification like this. There is deliberately no coordinate, address, contact name, incident status, or acknowledgement in the preview.

```json
{
  "notification": {
    "title": "SafeCircle alert",
    "body": "Someone you trust requested help through SafeCircle. Open the app to review."
  },
  "data": {
    "notificationId": "<stable-hash>",
    "incidentId": "<incident-id>",
    "screen": "incident",
    "kind": "safety_incident"
  }
}
```

The app uses `screen` and `incidentId` to route to the relevant incident after the user taps. The route is only a navigation hint; the incident screen must still load data through the existing authorized incident access path. The starter app currently has no incident-detail route, so Person 2/integration needs to connect that route and access check.

## Emulator and test instructions

Run the Functions unit tests and build from the repository root:

```sh
npm --prefix functions ci
npm --prefix functions run build
npm --prefix functions test
```

Start local Auth, Firestore, and Functions emulators:

```sh
firebase emulators:start --only auth,firestore,functions --project demo-safecircle
```

Create test Auth users, seed an open incident with `userId`, server `createdAt`, `assignedResponderIds`, trusted contact docs, `responders/{uid}.isAvailable`, and test device token documents in the Firestore emulator. Creating an incident exercises initial notification coordination; adding a new ID to `assignedResponderIds` exercises the assignment trigger. The Local Emulator Suite does not provide a Cloud Scheduler emulator, so test escalation timing and stop decisions with the unit tests; use a non-production staging deployment to verify the scheduled invocation. Update the incident to `status: "acknowledged"` and `acknowledgedBy: "<assigned-responder-uid>"` to verify escalation stops and the responder notification record receives a separate acknowledgement timestamp. Call `updateNotificationPreferences` with a false role/escalation setting to verify that recipient is skipped. Avoid registering personal or production device tokens in emulator tests.

For local timing, put these non-secret values in `functions/.env.demo-safecircle` (or use the defaults):

```dotenv
SOS_ESCALATION_INTERVAL_SECONDS=120
SOS_ESCALATION_MAX_STEPS=2
```

The schedule runs every minute; use an interval of at least 30 seconds. A schedule may be invoked more than once or overlap, so the Firestore lease and stable notification IDs are intentional. Firebase's Functions emulator supports background Firestore triggers; scheduled functions use Cloud Scheduler in deployed projects. Unit tests exercise due-time, max-step, acknowledgement, and closure policy without waiting.

Firebase Local Emulator Suite emulates Auth, Firestore, and Functions, but not FCM. Unit tests use a fake messaging adapter and require no FCM project credentials. To test actual pushes, use a separate non-production Firebase project, test app tokens, and server credentials for that project; the Admin FCM call reaches the real FCM service even when the other Firebase services are emulated. See [Firebase Emulator Suite services](https://firebase.google.com/docs/emulator-suite).

## Configuration and response safety

Set the non-secret deployment parameters `SOS_ESCALATION_INTERVAL_SECONDS` (default 120, range 30–86400) and `SOS_ESCALATION_MAX_STEPS` (default 2, range 0–5) in the Functions environment. The implementation does not contact emergency services. It does not include precise location in notification previews or escalation records. FCM acceptance is recorded as `SENT`, never as proof of delivery or acknowledgement.

## Known integration boundary

The starter contact model stores only a name and phone number. This backend maps the saved phone to an Auth phone account and sends to that account's registered SafeCircle token. Contacts without a matching app account/token cannot receive FCM. The responder schema has only `isAvailable`; its assigned ID is therefore treated as the server authorization gate for prior verification and opt-in, and Person 2 must preserve that rule when assigning responders.
