# Firestore schema

This is the proposed schema for the four workstreams. Document IDs named in a path map to the corresponding Dart `id` or `userId` field. Store server-managed times as Firestore timestamps. Optional values may be absent or null and adapters should handle both.

| Collection and document | Starter fields | Access design |
| --- | --- | --- |
| `users/{uid}` | `displayName`, `preferredLocale?` | Owner reads and changes allowed profile fields. The UID comes from Firebase Auth. |
| `users/{uid}/emergency_contacts/{contactId}` | `name`, `phoneNumber` | Owner access. Authorized backend code can read contacts for notification delivery. |
| `users/{uid}/notification_tokens/{tokenHash}` | `token`, `platform`, `createdAt`, `updatedAt` | Server-only. Cloud Functions write/remove tokens; client cannot read token documents. |
| `users/{uid}/notification_preferences/sos` | `sosAlertsEnabled`, `trustedContactAlertsEnabled`, `responderAlertsEnabled`, `escalationAlertsEnabled`, `updatedAt` | User updates only their own settings through `updateNotificationPreferences`; backend reads settings while resolving recipients. Missing settings default to enabled for backward compatibility. |
| `responders/{uid}` | `isAvailable` | Responder can change their availability after approval. Backend manages eligibility and assignments. |
| `incidents/{incidentId}` | `userId`, `status`, `location`, `createdAt`, `acknowledgedBy?`, `assignedResponderIds`, `requestId` | Owner and assigned responders may read. Cloud Functions own creation, status changes and assignments. |
| `incidents/{incidentId}/incident_events/{eventId}` | `type`, `actorUserId`, `createdAt` | Same read scope as the incident. Backend appends history. |
| `journeys/{journeyId}` | `userId`, `destinationLatitude`, `destinationLongitude`, `status`, `startedAt`, `checkInDueAt`, `lastCheckInAt?` | Owner may read. Backend validates state transitions and updates deadlines. |
| `safe_places/{safePlaceId}` | `name`, `address`, `latitude`, `longitude` | Lookup returns approved locations. Backend manages listings and verification. |
| `notifications/{notificationId}` | `recipientId`, `incidentId`, `type`, `status`, `createdAt`, `sentAt?`, `deliveredAt?`, `failedAt?`, `fcmMessageId?`, `errorCode?` | Server-only. Backend creates and updates processing records. Do not expose raw tokens or delivery records through broad client reads. `DELIVERED` requires a provider delivery receipt. |
| `notification_coordination/{incidentId}` | `ownerId`, `active`, `escalationStep`, `maxSteps`, `intervalSeconds`, `nextEscalationAt`, `leaseUntilMs?`, `stopReason?`, `createdAt`, `updatedAt` | Server-only escalation cursor/lease. Never stores precise location. |
| `notification_rate_limits/{ownerUid}` | `ownerId`, `windowStartedAt`, `count`, `updatedAt` | Server-only rolling-window cap for new SOS notification coordination starts. One record per owner is reset in place as its 10-minute window expires. |
| `fcm_token_owners/{tokenHash}` | `userId`, `updatedAt` | Server-only index ensuring an FCM token is registered to one account. |
| `safety_reports/{reportId}` | Reserved for the community reporting feature | Keep access closed until that feature defines its fields and rules. |

The incident `location` map contains `latitude`, `longitude`, `capturedAt` and optional `accuracyMeters`. Status strings match the Dart enum names. An incident starts `open`, may become `acknowledged`, and may be `resolved` from either earlier state. A journey is `active` or `ended`.

For a retried SOS, enforce uniqueness of `requestId` per authenticated user in the backend. Each permitted transition writes an event and updates the incident in one transaction. Keep push tokens and other delivery data private to the owning account and delivery service.
