import { onDocumentCreated, onDocumentUpdated } from "firebase-functions/v2/firestore";
import { onSchedule } from "firebase-functions/v2/scheduler";
import { HttpsError, onCall } from "firebase-functions/v2/https";
import { defineInt } from "firebase-functions/params";
import { NotificationCoordinator } from "./coordinator.js";
import { saveNotificationPreferences, validateNotificationPreferences } from "./preferences.js";
import { FirestoreNotificationRepository } from "./repository.js";
import { FirebaseCloudMessaging } from "./firebase_messaging.js";
import { NotificationService } from "./service.js";
import { registerDeviceToken, unregisterDeviceToken, validateDeviceTokenRequest } from "./token_management.js";

const repository = new FirestoreNotificationRepository();
const messaging = new FirebaseCloudMessaging();
const notificationService = new NotificationService(repository, messaging);
const sosEscalationIntervalSeconds = defineInt("SOS_ESCALATION_INTERVAL_SECONDS", { default: 120 });
const sosEscalationMaxSteps = defineInt("SOS_ESCALATION_MAX_STEPS", { default: 2 });

function getCoordinator(): NotificationCoordinator {
  return new NotificationCoordinator(notificationService, {
    intervalSeconds: sosEscalationIntervalSeconds.value(),
    maxSteps: sosEscalationMaxSteps.value(),
  });
}

export const registerNotificationToken = onCall(async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Sign in required.");
  if (!validateDeviceTokenRequest(request.data)) {
    throw new HttpsError("invalid-argument", "A valid Android or iOS FCM token is required.");
  }
  await registerDeviceToken(request.auth.uid, request.data);
  return {};
});

export const unregisterNotificationToken = onCall(async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Sign in required.");
  const token = request.data?.token;
  if (typeof token !== "string") throw new HttpsError("invalid-argument", "A device token is required.");
  await unregisterDeviceToken(request.auth.uid, token);
  return {};
});

export const updateNotificationPreferences = onCall(async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Sign in required.");
  if (!validateNotificationPreferences(request.data)) {
    throw new HttpsError("invalid-argument", "Valid SOS notification preferences are required.");
  }
  await saveNotificationPreferences(request.auth.uid, request.data);
  return {};
});

export const onIncidentCreatedSendNotifications = onDocumentCreated(
  { document: "incidents/{incidentId}", retry: true, maxInstances: 10 },
  async (event) => {
    const incidentId = event.params.incidentId;
    if (!event.data?.exists) return;
    const result = await getCoordinator().start(incidentId);
    if (!result.started && result.reason !== "already_started") return;
  },
);

export const onIncidentAssignmentUpdatedSendNotifications = onDocumentUpdated(
  { document: "incidents/{incidentId}", retry: true, maxInstances: 10 },
  async (event) => {
    const incidentId = event.params.incidentId;
    const before = event.data?.before.data();
    const after = event.data?.after.data();
    if (!before || !after) return;
    const coordinator = getCoordinator();
    if (typeof after.acknowledgedBy === "string" && after.acknowledgedBy !== before.acknowledgedBy) {
      await coordinator.recordAcknowledgement(incidentId, after.acknowledgedBy);
    }
    if (after.status !== before.status && typeof after.status === "string") {
      await coordinator.stopIfIncidentClosed(incidentId, after.status);
    }
    const prior = new Set(stringArray(before.assignedResponderIds));
    const newlyAssigned = stringArray(after.assignedResponderIds).filter((uid) => !prior.has(uid));
    if (newlyAssigned.length === 0) return;
    if (after.status !== "open" || after.acknowledgedBy) return;
    const result = await notificationService.dispatchNewResponders(incidentId, newlyAssigned);
    if (result.retryableFailures > 0) throw new Error("Temporary FCM failure; retrying responder notifications.");
  },
);

/** Scheduled re-check makes escalation independent from the SOS creator's device connection. */
export const processSosNotificationEscalations = onSchedule(
  { schedule: "every 1 minutes", timeoutSeconds: 120, memory: "256MiB", maxInstances: 1 },
  async () => { await getCoordinator().runDue(); },
);

function stringArray(value: unknown): string[] {
  return Array.isArray(value) ? value.filter((item): item is string => typeof item === "string") : [];
}
