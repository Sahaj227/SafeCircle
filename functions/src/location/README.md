# Location service contracts

This server module owns location validation, responder candidate selection, safe places, QR verification and the submission of pending community reports. The Android interfaces use the existing Flutter [LocationData](../../../lib/data/models/location_data.dart) and [SafePlace](../../../lib/data/models/safe_place.dart) shapes.

## Location and distance

| Field | JSON type | Validation |
| --- | --- | --- |
| latitude | number | Finite and within [-90, 90] |
| longitude | number | Finite and within [-180, 180] |
| capturedAt | string | ISO 8601 UTC with Z and up to six fractional digits. Up to 60 seconds ahead of the server clock is accepted for clock skew. Older last-known fixes are accepted. |
| accuracyMeters | number, optional | Finite and at least zero. Omit or send null when unavailable. |

~~~json
{
  "latitude": 19.076,
  "longitude": 72.8777,
  "capturedAt": "2026-12-09T09:59:10.123456Z",
  "accuracyMeters": 12
}
~~~

Use the backend helper **validateLocation(input)** to get this same shape with capturedAt normalized to millisecond UTC precision. Validation failure throws LocationError with code invalid-argument. Emergency can use capturedAt and accuracyMeters to decide whether a last-known fix meets its needs.

Both nearby methods require radiusMeters to be an integer from 1 to 50000. The Firestore adapter limits candidate reads to a latitude band. The service uses Haversine distance to enforce the inclusive radius, including searches across the antimeridian, and returns matches nearest first. If the latitude query exceeds 500 candidate documents, it fails with resource-exhausted so the caller can try a smaller radius.

## Emergency team

**findNearbyResponders** is a server-only method. Pass the verified incident owner's UID from the Emergency workflow, that user's consent for this use of their location, and a single incident location.

~~~json
{
  "requesterUserId": "recorded-incident-owner-uid",
  "locationSharingConsented": true,
  "origin": {
    "latitude": 19.076,
    "longitude": 72.8777,
    "capturedAt": "2026-12-09T09:59:10.123Z",
    "accuracyMeters": 12
  },
  "radiusMeters": 3000
}
~~~

~~~json
{"responders":[{"userId":"verified-responder-uid"}]}
~~~

At most 10 IDs are returned. No eligible matches yields {"responders":[]}. A match must have verified, opted-in and available flags alongside an active consented duty point captured in the last 15 minutes. The incident owner is excluded. Missing consent yields permission-denied before any candidate reads. The method returns identifiers only. Responder coordinates and distances stay inside the lookup.

A selected ID is a candidate for assignment. Recheck current eligibility before contacting the responder and use the separate, confirmed Emergency and Notifications states for assignment, send, delivery and acknowledgement.

## Android team

Use Firebase callable request data and read the response from the SDK result's data property. All three calls require an authenticated Firebase session. Wait for the returned Future to settle before showing the success, empty or error state. Acquire device permission and user consent before transmitting an origin. Origin coordinates for nearby places are used for the lookup and discarded by this service.

### getNearbySafePlaces

The callable keeps the spelling used by SafePlacesRepository. Its backend method is **getSafePlacesNearby**.

~~~json
{
  "origin": {
    "latitude": 19.076,
    "longitude": 72.8777,
    "capturedAt": "2026-12-09T09:59:10.123Z"
  },
  "radiusMeters": 1500
}
~~~

~~~json
{
  "places": [
    {
      "id": "library-1",
      "name": "Public library",
      "address": "100 Example Road",
      "latitude": 19.08,
      "longitude": 72.881
    }
  ]
}
~~~

Returns up to 20 approved listings with map coordinates and the display fields already used by Flutter. An empty result is {"places":[]}.

### verifySafePlaceQR

Pass the entire scanned text as payload, a nonblank string of at most 200 characters. Registered codes use the format `safecircle:v1:<safePlaceId>:<43-character base64url token>`.

~~~json
{"payload":"safecircle:v1:library-1:ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopq"}
~~~

~~~json
{"verified":true,"safePlaceId":"library-1"}
~~~

An unknown, invalid, expired or revoked code returns {"verified":false}. A missing, non-string, empty or oversized payload produces invalid-argument. Verification confirms a valid QR for an approved listing. Physical presence requires a separate check. Save and share the raw code only with the venue that displays it.

### createSafetyReport

Pass requestId, a unique 1 to 128 character string using letters, digits, underscores or hyphens, and description, a nonblank string of at most 500 characters. Reuse the requestId for retries of the same submission. A location is optional and requires locationSharingConsented to be true whenever supplied.

~~~json
{
  "requestId": "report-42",
  "description": "Street lighting is out near the library.",
  "locationSharingConsented": true,
  "location": {
    "latitude": 19.076,
    "longitude": 72.8777,
    "capturedAt": "2026-12-09T09:59:10.123Z"
  }
}
~~~

~~~json
{"reportId":"22ac2dd6898d227f5dbe6d4e4f4eabc6662ad23afbbfed225bdb272157793abb"}
~~~

The service records a new report as pending moderation. Reusing the ID preserves the first submission. The optional point is stored on a 0.01° grid as area, with no capture time or accuracy. The response acknowledges receipt. A trusted moderation workflow must approve the report before any verified presentation or use.

### Error codes

| Code | Android or Emergency behavior |
| --- | --- |
| unauthenticated | Sign in or refresh the Firebase session before calling a callable. |
| invalid-argument | Correct the request fields. |
| permission-denied | Obtain explicit consent for the requested use, or continue without the optional report location. |
| resource-exhausted | Try a smaller nearby search radius. |
| internal | Show a service failure and allow retry. Use the same requestId for a report retry. |

## Storage and integration

These are backend-only documents. The starter Firestore rules already deny direct client access. Preserve that protection if rules are expanded.

| Document | Fields and ownership |
| --- | --- |
| responders/{uid} | The Responder owner maintains `isVerified`, `isOptedIn` and `isAvailable`. A trusted reviewer controls verification. Responders control opt-in and availability through an authorized flow. Each flag must be true to match. |
| responder_availability/{uid} | The Responder owner maintains one explicitly shared on-duty point with latitude, longitude, capturedAt (timestamp), locationSharingConsented (boolean), and consentExpiresAt (timestamp). Overwrite the prior point and delete the document on revocation or end of duty. Configure expiry cleanup before real deployment. Use duty points exclusively in this collection. |
| safe_places/{safePlaceId} | Public response fields name, address, latitude and longitude plus backend fields isApproved, qrDigest and qrExpiresAt (timestamp). Store the hash and expiry together with the listing. |
| safety_reports/{reportId} | authorUserId from Firebase Auth, description, moderationStatus, createdAt (server timestamp) and optional coarse area with latitude and longitude. Keep reports private while awaiting moderation. |

An authorized operator can call the server-only **saveSafePlace** method with { place, isApproved, qrExpiresAt? }. The place fields are the same as the lookup response. IDs use letters, digits, underscores or hyphens and are at most 128 characters. A future UTC qrExpiresAt and an approved place issue a new code and invalidate the previous code. Omitting qrExpiresAt removes the previous credential. Set isApproved to false to withdraw a listing. The result is `{ safePlaceId, qrPayload? }`. The operator workflow must authorize and secure access to this method.

The integration owner can wire the existing Admin SDK app into the Functions entry point:

~~~ts
import { getFirestore } from "firebase-admin/firestore";
import { createLocationCallables, FirestoreLocationStore, LocationService } from "./location";

// Initialize Firebase Admin through the shared Functions bootstrap first.
const locationService = new LocationService(new FirestoreLocationStore(getFirestore()));
export const { getNearbySafePlaces, verifySafePlaceQR, createSafetyReport } =
  createLocationCallables(locationService);
~~~

The Emergency integration calls findNearbyResponders through the service instance. Android can develop against the documented payloads and connect to the callable exports when registered. The Responder owner supplies approval, opt-in and duty-point lifecycle. Safe-place operators and report moderators still need authorized workflows.

## Run the tests

From the repository root with Node.js 22:

~~~sh
npm --prefix functions ci
npm --prefix functions run build
node --test functions/src/location/test/service.test.cjs
~~~

The Firestore adapter also has an emulator test with synthetic records. Use a fresh demo emulator run:

~~~sh
firebase emulators:exec --only firestore --project demo-safecircle-location-test "node --test functions/src/location/test/firestore.test.cjs"
~~~
