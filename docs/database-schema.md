# Firestore schema and access

Clients use Firebase callable Functions for mutations. Firestore reads are restricted by owner or recipient. Functions write server timestamps for incident transitions, journey events and notification outcomes.

| Collection | Main fields and access |
| --- | --- |
| users/{uid} | displayName, email, phoneNumber, preferredLocale, emergencyInfo. Owner reads. |
| users/{uid}/emergency_contacts/{id} | name, phoneNumber, optional accountEmail. Owner reads. Identity resolves linked verified Auth accounts for push. |
| responders/{uid} | isOptedIn, isVerified, isAvailable. Only staff can change verification. Owner reads. |
| responder_availability/{uid} | Private duty fix, capturedAt, consentExpiresAt and locationSharingConsented. One current point per responder. |
| incidents/{id} | userId, type, status, requestId, optional location, locationAccuracy, locationSharingStatus, notification status and counts, responderAcknowledgementStatus, acknowledgedBy, assignedResponderIds, escalation deadline, transition timestamps. Owner and verified, opted-in assigned responders can read. |
| incidents/{id}/incident_events/{eventId} | type, actorUserId, createdAt and optional count. Same scope as the incident. |
| active_incidents/{uid} | Active incident ID. Owner reads; Functions enforce one open incident. |
| journeys/{id} and active_journeys/{uid} | Destination, expected arrival, check-in deadlines, consent, state and latest foreground fix when consented. Owner reads. |
| safe_places/{id} | Name, address, coordinates, optional type, approval flag, private QR digest and expiry. Public app reads go through the approved-listing callable. |
| notifications/{id} | recipientId, reference, type, channel, status, createdAt, optional sentAt, deliveredAt and acknowledgedAt. Recipient reads. |
| notification_devices/{uid} | Current FCM registration token. Function-only access. |
| safety_reports/{id} | Author, private description and optional 0.01° coarse area, category, moderation status, moderator-supplied public description and timestamps. Public projections exclude private author and original text. |
| request_limits/{key} | Private, per-user counters for operations such as SOS, report submission and AI requests. |

Incident status progresses through ACTIVE, NOTIFICATION_PENDING, NOTIFIED, ACKNOWLEDGED, RESOLVED and CLOSED. A user can resolve a pending incident before acknowledgement. An alert can also be acknowledged through the in-app inbox while a push is pending. Acknowledgement and confirmed receipt are recorded independently.

Retain the nested contact and incident-event paths from the starter. The SOS lifecycle uses the six uppercase states. Coordinates in the original fix use latitude, longitude, capturedAt and optional accuracyMeters. Location withdrawal and resolution remove the precise incident fix. Ended journeys clear their latest location. For a live Firestore project, configure TTL on responder_availability.consentExpiresAt to clean up expired duty records.
