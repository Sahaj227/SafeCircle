import { initializeApp } from "firebase-admin/app";
import { getAuth } from "firebase-admin/auth";
import { getFirestore } from "firebase-admin/firestore";
import { getMessaging } from "firebase-admin/messaging";
import { onRequest } from "firebase-functions/v2/https";
import { HttpsError } from "firebase-functions/v2/https";
import { aiFunctions } from "./ai";
import { demoFunctions } from "./demo";
import { emergencyFunctions } from "./emergency";
import { EmergencyService } from "./emergency/emergency";
import { liveAlertFunctions } from "./emergency/live-alert";
import { identityCallables } from "./identity";
import { authenticated, isDemo } from "./identity/access";
import { IdentityService } from "./identity/identity";
import { journeyFunctions, JourneyService } from "./journey/journeys";
import { createLocationCallables, FirestoreLocationStore, LocationService } from "./location";
import { notificationFunctions } from "./notifications";
import { NotificationService } from "./notifications/notifications";
import { reportingFunctions } from "./safety_reports";

initializeApp();
const db = getFirestore();
const auth = getAuth();
const identity = new IdentityService(db, auth);
const location = new LocationService(new FirestoreLocationStore(db));
const notifications = new NotificationService(db, getMessaging());
const emergency = new EmergencyService(db, identity, location, notifications, () => {
  const seconds = Number(process.env.SAFECIRCLE_ESCALATION_SECONDS ?? 120);
  return Number.isFinite(seconds) && seconds >= 1 ? Math.min(seconds, 3600) * 1000 : 120_000;
});
const journey = new JourneyService(db, identity, notifications, emergency);

export const health = onRequest((_request, response) => {
  response.status(200).json({ status: "ok" });
});

export const { registerUser, getCurrentUser, updateProfile, addEmergencyContact,
  removeEmergencyContact, registerAsResponder, getResponderVerificationStatus,
  setResponderAvailability, verifyResponder } = identityCallables(identity);

export const { createIncident, getIncident, acknowledgeIncident, resolveIncident, closeIncident,
  stopSharingLocation, escalateIncidents } = emergencyFunctions(emergency);
export const { updateIncidentLocation, updateIncidentContext, routeToIncident } = liveAlertFunctions(db, emergency);

export const { registerNotificationDevice, getNotificationStatus, recordNotificationDelivery,
  dispatchNotification } = notificationFunctions(notifications);

export const { getNearbySafePlaces, verifySafePlaceQR } = createLocationCallables(location);
export const { prepareDemo, demoAcknowledge } = demoFunctions(db, auth, identity, emergency, location);
export const { translateEmergencyMessage, formatEmergencyMessage, generateEmergencySummary,
  nextSituationQuestion } = aiFunctions(db, emergency);
export const { startJourney, checkIn, endJourney, updateJourneyLocation, remindJourneys } = journeyFunctions(journey);
export const { createSafetyReport, listSafetyReports, moderateSafetyReport, manageSafePlace } = reportingFunctions(db, location);

export const runDemoTimers = authenticated(async () => {
  if (!isDemo()) throw new HttpsError("permission-denied", "Demo actions require local emulators.");
  await emergency.runEscalation();
  await journey.runReminders();
  return {};
});
