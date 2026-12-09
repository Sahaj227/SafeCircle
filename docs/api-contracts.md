# Firebase API contracts

Callable requests require a Firebase Auth session. Staff operations require the safeCircleAdmin claim. Backend errors use Firebase callable codes such as invalid-argument, permission-denied and failed-precondition.

## Identity

Flutter uses Auth SDK registration, sign-in, password reset, verification and sign-out. Functions handle the profile and role.

| Callable | Data and result |
| --- | --- |
| registerUser, updateProfile | { displayName, phoneNumber?, preferredLocale?, emergencyInfo? }. Registration is idempotent and returns the profile. Update returns an empty object. |
| getCurrentUser | Empty input. Returns the owner profile or null. |
| addEmergencyContact | { contactId?, name, phoneNumber, accountEmail? }. Returns the contact and id. |
| removeEmergencyContact | { contactId }. Returns an empty object. |
| registerAsResponder | { optedIn }. Returns registered, isOptedIn, isVerified and isAvailable. |
| getResponderVerificationStatus | Empty input. Returns the same flags. |
| verifyResponder | Staff document mutation { responderId, verified }. |
| setResponderAvailability | { available, consent?, location? }. An on-duty fix requires explicit consent and a verified, opted-in responder. |

## Incident lifecycle

- createIncident accepts { requestId, location?, consent? }. Reuse the requestId for retries. Location contains latitude, longitude, capturedAt as UTC ISO 8601 and optional accuracyMeters. A supplied location requires consent: true.
- getIncident takes { incidentId } and returns the authorized incident with id, userId, type, status, server dates, nullable location and locationAccuracy, locationSharingStatus, notificationStatus, counts, responderAcknowledgementStatus and nullable acknowledgedBy.
- acknowledgeIncident, resolveIncident, closeIncident and stopSharingLocation take { incidentId }. Only assigned verified responders can acknowledge. The owner or an assigned verified responder can resolve. The owner controls closure and stopping location sharing.
- updateIncidentLocation takes { incidentId, location }. The owner can replace the latest fix while sharing is active. Out-of-order fixes are ignored.
- updateIncidentContext takes { incidentId, context }. Only the active incident owner can share up to 600 characters of reviewed text. The incident stream includes reporterName, reporterPhone and userContext for authorized accounts. Phone and context are removed on resolution.
- routeToIncident takes { incidentId, responderOrigin }. It checks current assignment and sharing, then returns { encodedPolyline, distanceMeters, duration } from the Google Routes API. Demo calls return { encodedPolyline: null, demo: true }.
- nextSituationQuestion takes { incidentId, locale, step }. The active incident owner receives { question }. The Gemini integration selects from predefined question types and receives only question-selection metadata.
- Flutter watches incidents/{id}, its incident_events subcollection, and active_incidents/{uid}. It uses the opaque incident ID returned by Functions.

## Supporting flows

| Callable | Data and result |
| --- | --- |
| getNearbySafePlaces | { origin, radiusMeters }. Returns { places } with id, name, address, latitude, longitude and optional type for approved places, nearest first. |
| verifySafePlaceQR | { payload }. Returns { verified } and safePlaceId for a valid code. |
| manageSafePlace | Staff-only { place, isApproved, qrExpiresAt? }. See the [location contract](../functions/src/location/README.md) for expiry and rotation. |
| startJourney | { destination, expectedMinutes, checkInIntervalSeconds, locationConsent?, autoEscalate? }. Returns id, expectedArrivalAt and checkInDueAt. |
| checkIn, endJourney | { journeyId }. Returns an empty object. |
| updateJourneyLocation | { journeyId, location }. Requires an active journey with location consent. |
| registerNotificationDevice | { token }. Null removes registration. |
| getNotificationStatus, recordNotificationDelivery | { notificationId }. Recipient-only. Status includes separate acknowledgement. |
| translateEmergencyMessage | { message, sourceLanguage, targetLanguage }. Returns both versions, both languages, and usedFallback. English and Hindi predefined phrases only. |
| formatEmergencyMessage | { message, language, emergencyCategory }. Returns originalMessage, formattedMessage, language, category and usedFallback. Flutter requires explicit review before copying. |
| generateEmergencySummary | { incidentId, locale }. Returns incidentId, text, locale, timestamp, incidentStatus, locationSharingStatus, locationAccuracy, notificationStatus, responderAcknowledgementStatus and usedFallback from authorized backend facts. |
| createSafetyReport | { requestId, description, category?, locationSharingConsented?, location? }. Returns reportId. Starts pending moderation. |
| moderateSafetyReport | Staff-only { reportId, status, publicDescription }. Accepts VERIFIED or RESOLVED. |
| listSafetyReports | Returns public, moderated reports with optional approximate area. |

Server-only responder matching uses the consented single incident point and returns eligible responder IDs. The matching service retains distances and duty-point data within the backend. Demo-only callables prepare the synthetic circle, simulate a seeded responder acknowledgement and process due timers.
