import { createHash } from "node:crypto";
import { getAuth } from "firebase-admin/auth";
import { FieldValue, getFirestore } from "firebase-admin/firestore";
import type { AuthorizedNotificationRecipient, DeviceToken, NotificationRecipientRole } from "./models.js";

const INCIDENT_NOTIFICATIONS = "notifications";
const TOKEN_SUBCOLLECTION = "notification_tokens";

export interface NotificationRepository {
  resolveIncidentRecipients(incidentId: string, escalation?: boolean): Promise<AuthorizedNotificationRecipient[]>;
  resolveNewResponderRecipients(incidentId: string, responderIds: string[]): Promise<AuthorizedNotificationRecipient[]>;
  claim(notificationId: string, incidentId: string, recipientId: string, roles: NotificationRecipientRole[], attemptId: string, nowMs: number): Promise<"claimed" | "duplicate" | "in_progress">;
  markSent(notificationId: string, attemptId: string, fcmMessageId: string): Promise<void>;
  markFailed(notificationId: string, attemptId: string, errorCode: string, retryable: boolean): Promise<void>;
  removeInvalidToken(userId: string, tokenHash: string): Promise<void>;
}

export class FirestoreNotificationRepository implements NotificationRepository {
  async resolveIncidentRecipients(incidentId: string, escalation = false): Promise<AuthorizedNotificationRecipient[]> {
    const incidentSnapshot = await getFirestore().collection("incidents").doc(incidentId).get();
    if (!incidentSnapshot.exists) return [];
    const incident = incidentSnapshot.data();
    if (!incident || typeof incident.userId !== "string" || incident.status !== "open" || incident.acknowledgedBy) return [];

    const ownerId = incident.userId;
    const contactSnapshot = await getFirestore().collection("users").doc(ownerId).collection("emergency_contacts").get();
    const contactIds = new Set<string>();
    for (const contactDoc of contactSnapshot.docs) {
      const phoneNumber = contactDoc.data().phoneNumber;
      if (typeof phoneNumber !== "string" || !/^\+[1-9]\d{7,14}$/.test(phoneNumber)) continue;
      try {
        // Firebase Auth phone accounts are verified numbers; this maps the trusted
        // contact's stored number to the account that owns its FCM token.
        const contactUser = await getAuth().getUserByPhoneNumber(phoneNumber);
        if (contactUser.uid !== ownerId) contactIds.add(contactUser.uid);
      } catch (error) {
        if (!isAuthUserNotFound(error)) throw error;
      }
    }

    const assignedResponderIds = uniqueStrings(incident.assignedResponderIds).filter((uid) => uid !== ownerId);
    const responderIds = await this.getAvailableAssignedResponders(assignedResponderIds);
    const recipientRoles = new Map<string, Set<NotificationRecipientRole>>();
    for (const uid of contactIds) addRole(recipientRoles, uid, "trusted_contact");
    for (const uid of responderIds) addRole(recipientRoles, uid, "responder");
    return this.loadTokensForRecipients(recipientRoles, escalation);
  }

  async resolveNewResponderRecipients(incidentId: string, responderIds: string[]): Promise<AuthorizedNotificationRecipient[]> {
    const incidentSnapshot = await getFirestore().collection("incidents").doc(incidentId).get();
    if (!incidentSnapshot.exists) return [];
    const incident = incidentSnapshot.data();
    if (!incident || typeof incident.userId !== "string" || incident.status !== "open" || incident.acknowledgedBy) return [];
    const assigned = new Set(uniqueStrings(incident.assignedResponderIds));
    const ownerId = incident.userId;
    const candidates = [...new Set(responderIds)].filter((uid) => uid !== ownerId && assigned.has(uid));
    const active = await this.getAvailableAssignedResponders(candidates);
    const roles = new Map<string, Set<NotificationRecipientRole>>();
    for (const uid of active) addRole(roles, uid, "responder");
    return this.loadTokensForRecipients(roles);
  }

  async claim(notificationId: string, incidentId: string, recipientId: string, roles: NotificationRecipientRole[], attemptId: string, nowMs: number): Promise<"claimed" | "duplicate" | "in_progress"> {
    const reference = getFirestore().collection(INCIDENT_NOTIFICATIONS).doc(notificationId);
    return getFirestore().runTransaction(async (transaction) => {
      const snapshot = await transaction.get(reference);
      const previous = snapshot.data();
      if (previous?.status === "SENT" || previous?.status === "DELIVERED") return "duplicate";
      if (previous?.status === "FAILED" && previous.retryable === false) return "duplicate";
      if (previous?.status === "PENDING" && typeof previous.leaseUntilMs === "number" && previous.leaseUntilMs > nowMs) return "in_progress";

      transaction.set(reference, {
        incidentId,
        recipientId,
        type: "incident_alert",
        recipientRoles: roles,
        status: "PENDING",
        createdAt: previous?.createdAt ?? FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
        attemptId,
        leaseUntilMs: nowMs + 30_000,
        retryable: false,
      }, { merge: true });
      return "claimed";
    });
  }

  async markSent(notificationId: string, attemptId: string, fcmMessageId: string): Promise<void> {
    const reference = getFirestore().collection(INCIDENT_NOTIFICATIONS).doc(notificationId);
    await getFirestore().runTransaction(async (transaction) => {
      const snapshot = await transaction.get(reference);
      if (snapshot.data()?.attemptId !== attemptId) return;
      transaction.update(reference, {
        status: "SENT",
        fcmMessageId,
        sentAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
        retryable: false,
        leaseUntilMs: 0,
        errorCode: FieldValue.delete(),
        failedAt: FieldValue.delete(),
      });
    });
  }

  async markFailed(notificationId: string, attemptId: string, errorCode: string, retryable: boolean): Promise<void> {
    const reference = getFirestore().collection(INCIDENT_NOTIFICATIONS).doc(notificationId);
    await getFirestore().runTransaction(async (transaction) => {
      const snapshot = await transaction.get(reference);
      if (snapshot.data()?.attemptId !== attemptId) return;
      transaction.update(reference, {
        status: "FAILED",
        errorCode: safeErrorCode(errorCode),
        failedAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
        retryable,
        leaseUntilMs: 0,
      });
    });
  }

  async removeInvalidToken(userId: string, tokenHash: string): Promise<void> {
    const firestore = getFirestore();
    const ownerRef = firestore.collection("fcm_token_owners").doc(tokenHash);
    const tokenRef = firestore.collection("users").doc(userId).collection(TOKEN_SUBCOLLECTION).doc(tokenHash);
    await firestore.runTransaction(async (transaction) => {
      const owner = await transaction.get(ownerRef);
      if (owner.data()?.userId === userId) transaction.delete(ownerRef);
      transaction.delete(tokenRef);
    });
  }

  private async getAvailableAssignedResponders(candidateIds: string[]): Promise<string[]> {
    const validIds = candidateIds.filter((uid) => uid.length > 0 && uid.length <= 128 && !uid.includes("/"));
    if (validIds.length === 0) return [];
    const refs = validIds.map((uid) => getFirestore().collection("responders").doc(uid));
    const snapshots = await getFirestore().getAll(...refs);
    const availableIds = snapshots.filter((snapshot) => snapshot.exists && snapshot.data()?.isAvailable === true).map((snapshot) => snapshot.id);
    const active: string[] = [];
    for (const uid of availableIds) {
      try {
        await getAuth().getUser(uid);
        active.push(uid);
      } catch (error) {
        if (!isAuthUserNotFound(error)) throw error;
      }
    }
    return active;
  }

  private async loadTokensForRecipients(rolesByUid: Map<string, Set<NotificationRecipientRole>>, escalation = false): Promise<AuthorizedNotificationRecipient[]> {
    const recipients: AuthorizedNotificationRecipient[] = [];
    for (const [userId, roles] of rolesByUid) {
      const preferencesSnapshot = await getFirestore().collection("users").doc(userId)
        .collection("notification_preferences").doc("sos").get();
      const preferences = preferencesSnapshot.data() ?? {};
      const enabledRole = [...roles].some((role) => role === "trusted_contact"
        ? preferences.trustedContactAlertsEnabled !== false
        : preferences.responderAlertsEnabled !== false);
      if (!enabledRole || preferences.sosAlertsEnabled === false || (escalation && preferences.escalationAlertsEnabled === false)) continue;
      const tokenSnapshot = await getFirestore().collection("users").doc(userId).collection(TOKEN_SUBCOLLECTION).get();
      const tokens: DeviceToken[] = tokenSnapshot.docs.flatMap((tokenDoc) => {
        const data = tokenDoc.data();
        if (typeof data.token !== "string" || (data.platform !== "android" && data.platform !== "ios")) return [];
        return [{ token: data.token, tokenHash: tokenDoc.id, platform: data.platform }];
      });
      recipients.push({ userId, roles: [...roles], tokens });
    }
    return recipients;
  }
}

export function notificationDocumentId(incidentId: string, recipientId: string): string {
  return createHash("sha256").update(`${incidentId}:${recipientId}:incident_alert`).digest("hex");
}

function uniqueStrings(value: unknown): string[] {
  if (!Array.isArray(value)) return [];
  return [...new Set(value.filter((item): item is string => typeof item === "string" && item.length > 0))];
}

function addRole(map: Map<string, Set<NotificationRecipientRole>>, uid: string, role: NotificationRecipientRole): void {
  if (!map.has(uid)) map.set(uid, new Set());
  map.get(uid)!.add(role);
}

function isAuthUserNotFound(error: unknown): boolean {
  return !!error && typeof error === "object" && "code" in error && (error as { code?: unknown }).code === "auth/user-not-found";
}

function safeErrorCode(value: string): string {
  return value.replace(/[^A-Za-z0-9_/-]/g, "_").slice(0, 100) || "unknown";
}
