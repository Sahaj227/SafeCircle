import { FieldValue } from "firebase-admin/firestore";
import type { Firestore, Transaction } from "firebase-admin/firestore";
import type { Messaging } from "firebase-admin/messaging";
import { HttpsError } from "firebase-functions/v2/https";
import { documentId, key, limitPerMinute } from "../data";
import { isDemo } from "../identity/access";
import { object, requiredText } from "../location/validation";

export type NotificationType =
  "TRUSTED_CONTACT" | "RESPONDER_ALERT" | "RESPONDER_ACKNOWLEDGED" | "INCIDENT_RESOLVED" | "JOURNEY_REMINDER";

export function notificationId(reference: string, type: NotificationType, recipient: string): string {
  return key(reference, type, recipient);
}

export class NotificationService {
  constructor(private readonly db: Firestore, private readonly messaging: Messaging) {}

  enqueue(tx: Transaction, type: NotificationType, reference: string, recipients: string[]) {
    for (const uid of new Set(recipients)) {
      tx.create(this.db.collection("notifications").doc(notificationId(reference, type, uid)), {
        recipientId: uid, reference, type, status: "PENDING",
        channel: isDemo() ? "DEMO" : "FCM", createdAt: FieldValue.serverTimestamp(),
      });
    }
  }

  async registerDevice(uid: string, data: unknown) {
    await limitPerMinute(this.db, uid, "push-token", 12);
    const { token } = object(data);
    const ref = this.db.collection("notification_devices").doc(uid);
    if (token === null) await ref.delete();
    else await ref.set({ token: requiredText(token, "Device token", 4096) });
    return {};
  }

  async getNotificationStatus(uid: string, data: unknown) {
    const ref = this.db.collection("notifications").doc(documentId(object(data).notificationId));
    const record = await ref.get();
    if (record.get("recipientId") !== uid) throw new HttpsError("permission-denied", "Alert access denied.");
    return { status: record.get("status"), acknowledgement: record.get("acknowledgedAt") ? "ACKNOWLEDGED" : "WAITING" };
  }

  async sendNotification(id: string) {
    const ref = this.db.collection("notifications").doc(id);
    const claimed = await this.db.runTransaction(async (tx) => {
      const record = await tx.get(ref);
      if (record.get("status") !== "PENDING" || record.get("dispatchStartedAt")) return null;
      if (record.get("type") === "RESPONDER_ALERT") {
        const uid = record.get("recipientId");
        const [incident, responder] = await tx.getAll(
          this.db.collection("incidents").doc(record.get("reference")),
          this.db.collection("responders").doc(uid),
        );
        if (!incident.exists || ["ACKNOWLEDGED", "RESOLVED", "CLOSED"].includes(incident.get("status")) ||
            responder.get("isVerified") !== true || responder.get("isOptedIn") !== true ||
            responder.get("isAvailable") !== true) {
          tx.update(ref, { status: "CANCELED" });
          return null;
        }
      }
      tx.update(ref, { dispatchStartedAt: FieldValue.serverTimestamp() });
      return record.data() ?? null;
    });
    if (!claimed) return;

    let sent = false;
    try {
      if (isDemo()) {
        sent = true;
      } else {
        const device = await this.db.collection("notification_devices").doc(claimed.recipientId).get();
        const token = device.get("token");
        if (typeof token === "string") {
          await this.messaging.send({
            token, notification: { title: "SafeCircle", body: "Open SafeCircle to view a new alert." },
            data: { notificationId: id,
              ...(claimed.type === "RESPONDER_ALERT" ? { incidentId: claimed.reference } : {}) },
          });
          sent = true;
        }
      }
    } catch {
      // A failed provider call leaves the in-app inbox available.
    }
    await this.setOutcome(id, sent ? "SENT" : "FAILED");
  }

  async recordDelivery(uid: string, data: unknown) {
    await this.setOutcome(documentId(object(data).notificationId), "DELIVERED", uid);
    return {};
  }

  private async setOutcome(id: string, outcome: "SENT" | "FAILED" | "DELIVERED", uid?: string) {
    const ref = this.db.collection("notifications").doc(id);
    await this.db.runTransaction(async (tx) => {
      const record = await tx.get(ref);
      if (uid && record.get("recipientId") !== uid) throw new HttpsError("permission-denied", "Alert access denied.");
      const status = record.get("status");
      if (!record.exists || status === "CANCELED" || status === outcome ||
          (status === "DELIVERED" && outcome !== "SENT") ||
          (outcome === "SENT" && record.get("sentAt")) ||
          (outcome !== "DELIVERED" && status !== "PENDING" && status !== "DELIVERED")) return;
      const type = record.get("type") as NotificationType;
      const isDispatch = type === "TRUSTED_CONTACT" || type === "RESPONDER_ALERT";
      const incident = isDispatch ? await tx.get(this.db.collection("incidents").doc(record.get("reference"))) : null;
      const timestamps = outcome === "SENT" ? { sentAt: FieldValue.serverTimestamp() } :
        outcome === "DELIVERED" ? { deliveredAt: FieldValue.serverTimestamp() } : {};
      tx.update(ref, { status: status === "DELIVERED" ? status : outcome, ...timestamps });

      if (!incident?.exists) return;
      const counts = {
        sentCount: Number(incident.get("sentCount") ?? 0) + Number(outcome === "SENT"),
        deliveredCount: Number(incident.get("deliveredCount") ?? 0) + Number(outcome === "DELIVERED"),
        failedCount: Number(incident.get("failedCount") ?? 0) + Number(outcome === "FAILED") - Number(status === "FAILED"),
      };
      const totals = Number(incident.get("contactCount")) + Number(incident.get("responderCount"));
      const notificationStatus = counts.deliveredCount ? "DELIVERED" : counts.sentCount ? "SENT" :
        totals > 0 && counts.failedCount >= totals ? "FAILED" : "PENDING";
      const notified = incident.get("status") === "NOTIFICATION_PENDING" && (outcome === "SENT" || outcome === "DELIVERED");
      const fields: Record<string, unknown> = { ...counts, notificationStatus, updatedAt: FieldValue.serverTimestamp() };
      if (outcome !== "FAILED" && status !== "DELIVERED" && (outcome === "SENT" || !record.get("sentAt"))) {
        fields[type === "TRUSTED_CONTACT" ? "contactsReached" : "respondersReached"] = FieldValue.increment(1);
      }
      if (notified) {
        fields.status = "NOTIFIED";
        tx.create(incident.ref.collection("incident_events").doc(), {
          type: "NOTIFIED", actorUserId: "system", createdAt: FieldValue.serverTimestamp(),
        });
      }
      tx.update(incident.ref, fields);
    });
  }
}
