import { FieldValue } from "firebase-admin/firestore";
import type { Firestore } from "firebase-admin/firestore";
import { defineSecret } from "firebase-functions/params";
import { HttpsError } from "firebase-functions/v2/https";
import { documentId, limitPerMinute } from "../data";
import { authenticated, isDemo } from "../identity/access";
import { object, requiredText, validateLocation } from "../location/validation";
import type { Coordinates } from "../location";
import { dispatchable } from "./contracts";
import type { EmergencyService } from "./emergency";

const routesSecret = defineSecret("GOOGLE_ROUTES_API_KEY");

export function waypoint(point: Coordinates) {
  return { location: { latLng: { latitude: point.latitude, longitude: point.longitude } } };
}

export function isLiveAlert(status: unknown): boolean {
  return dispatchable(status) || status === "ACKNOWLEDGED";
}

export function isNewerFix(previous: { capturedAt: string } | null, next: { capturedAt: string }) {
  return previous == null || Date.parse(next.capturedAt) > Date.parse(previous.capturedAt);
}

export function liveAlertFunctions(db: Firestore, emergency: EmergencyService) {
  return {
    updateIncidentLocation: authenticated(async (user, data) => {
      const { incidentId, location } = object(data);
      const fix = validateLocation(location);
      const ref = db.collection("incidents").doc(documentId(incidentId));
      await limitPerMinute(db, user.uid, "incident-location", 8);
      await db.runTransaction(async (tx) => {
        const incident = await tx.get(ref);
        if (incident.get("userId") !== user.uid) throw new HttpsError("permission-denied", "Alert access denied.");
        if (!isLiveAlert(incident.get("status")) || incident.get("locationSharingStatus") !== "SHARED") {
          throw new HttpsError("failed-precondition", "Live location sharing has ended.");
        }
        if (isNewerFix(incident.get("location") ?? null, fix)) {
          tx.update(ref, { location: fix, locationAccuracy: fix.accuracyMeters ?? null, updatedAt: FieldValue.serverTimestamp() });
        }
      });
      return {};
    }),
    updateIncidentContext: authenticated(async (user, data) => {
      const { incidentId, context } = object(data);
      const note = requiredText(context, "Situation update", 600);
      const ref = db.collection("incidents").doc(documentId(incidentId));
      await limitPerMinute(db, user.uid, "incident-context", 6);
      await db.runTransaction(async (tx) => {
        const record = await tx.get(ref);
        if (record.get("userId") !== user.uid) throw new HttpsError("permission-denied", "Alert access denied.");
        if (!isLiveAlert(record.get("status"))) throw new HttpsError("failed-precondition", "This alert has ended.");
        tx.update(ref, { userContext: note, contextUpdatedAt: FieldValue.serverTimestamp() });
      });
      return {};
    }),
    routeToIncident: authenticated(async (user, data) => {
      const { incidentId, responderOrigin } = object(data);
      const incident = await emergency.getIncident(user, documentId(incidentId));
      if (incident.userId === user.uid) throw new HttpsError("permission-denied", "A responder assignment is required.");
      if (!isLiveAlert(incident.status) || incident.locationSharingStatus !== "SHARED" || !incident.location) {
        throw new HttpsError("failed-precondition", "The alert has no shared destination.");
      }
      const origin = validateLocation(responderOrigin);
      await limitPerMinute(db, user.uid, "incident-route", 5);
      if (isDemo()) return { encodedPolyline: null, demo: true };
      let key: string | undefined;
      try { key = routesSecret.value(); } catch { /* Secret is configured at deploy time. */ }
      if (!key) throw new HttpsError("failed-precondition", "In-app routing is unavailable. Use Open Google Maps.");
      const response = await fetch("https://routes.googleapis.com/directions/v2:computeRoutes", {
        method: "POST",
        signal: AbortSignal.timeout(7000),
        headers: { "Content-Type": "application/json", "X-Goog-Api-Key": key,
          "X-Goog-FieldMask": "routes.distanceMeters,routes.duration,routes.polyline.encodedPolyline" },
        body: JSON.stringify({ origin: waypoint(origin), destination: waypoint(incident.location),
          travelMode: "DRIVE", routingPreference: "TRAFFIC_UNAWARE" }),
      }).catch(() => undefined);
      if (!response?.ok) throw new HttpsError("unavailable", "Driving route unavailable. Try Open Google Maps.");
      const result = await response.json() as {
        routes?: { distanceMeters?: number; duration?: string; polyline?: { encodedPolyline?: string } }[];
      };
      const route = result.routes?.[0];
      if (!route?.polyline?.encodedPolyline) throw new HttpsError("not-found", "No driving route found.");
      const current = await emergency.getIncident(user, documentId(incidentId));
      if (!isLiveAlert(current.status) || current.locationSharingStatus !== "SHARED" || !current.location) {
        throw new HttpsError("failed-precondition", "Location sharing ended while the route was loading.");
      }
      return { encodedPolyline: route.polyline.encodedPolyline, distanceMeters: route.distanceMeters, duration: route.duration };
    }, { secrets: isDemo() ? [] : [routesSecret] }),
  };
}
