import { FieldValue, Timestamp } from "firebase-admin/firestore";
import type { DocumentSnapshot, Firestore, Transaction } from "firebase-admin/firestore";
import { HttpsError } from "firebase-functions/v2/https";
import { documentId, key, limitPerMinute } from "../data";
import type { Principal } from "../identity/access";
import type { IdentityService } from "../identity/identity";
import type { LocationData, LocationService } from "../location";
import { LocationError, object, validateLocation } from "../location/validation";
import type { NotificationService } from "../notifications/notifications";
import { notificationId } from "../notifications/notifications";
import { dispatchable, publicIncident } from "./contracts";

const initialLimit = 2;
const additionalLimit = 3;
const radiusMeters = 5_000;

export class EmergencyService {
  constructor(
    private readonly db: Firestore,
    private readonly identity: IdentityService,
    private readonly locations: LocationService,
    private readonly alerts: NotificationService,
    private readonly escalationMs: () => number,
  ) {}

  private incident(id: string) { return this.db.collection("incidents").doc(id); }
  private active(uid: string) { return this.db.collection("active_incidents").doc(uid); }

  private event(tx: Transaction, record: DocumentSnapshot, type: string, actorUserId: string, count?: number) {
    tx.create(record.ref.collection("incident_events").doc(), {
      type, actorUserId, createdAt: FieldValue.serverTimestamp(), ...(count === undefined ? {} : { count }),
    });
  }

  private async candidates(uid: string, origin: LocationData | null) {
    if (!origin) return [];
    try {
      const match = await this.locations.findNearbyResponders({
        requesterUserId: uid, locationSharingConsented: true, origin, radiusMeters,
      });
      return match.responders.map(({ userId }) => userId);
    } catch (error) {
      if (error instanceof LocationError && error.code === "resource-exhausted") return [];
      throw error;
    }
  }

  private async assertAccess(tx: Transaction, user: Principal, record: DocumentSnapshot) {
    if (!record.exists) throw new HttpsError("not-found", "Incident unavailable.");
    if (record.get("userId") === user.uid) return "owner";
    if ((record.get("assignedResponderIds") as string[]).includes(user.uid)) {
      const responder = await tx.get(this.db.collection("responders").doc(user.uid));
      if (responder.get("isVerified") === true && responder.get("isOptedIn") === true) return "responder";
    }
    throw new HttpsError("permission-denied", "Incident access denied.");
  }

  async getIncident(user: Principal, id: string) {
    return this.db.runTransaction(async (tx) => {
      const record = await tx.get(this.incident(id));
      await this.assertAccess(tx, user, record);
      return publicIncident(record);
    }, { readOnly: true });
  }

  async createIncident(user: Principal, data: unknown, type: "SOS" | "JOURNEY" = "SOS",
    stillAuthorized?: (tx: Transaction) => Promise<boolean>) {
    const { requestId, location, consent, reporter } = object(data);
    let localReporter: { displayName: string; phoneNumber: string } | undefined;
    if (type === "SOS" && reporter !== undefined) {
      const details = object(reporter);
      const displayName = typeof details.displayName === "string" ? details.displayName.trim() : "";
      const phoneNumber = typeof details.phoneNumber === "string" ? details.phoneNumber.trim() : "";
      if (!displayName || displayName.length > 80 || !/^\+?[0-9 ()-]{7,24}$/.test(phoneNumber)) {
        throw new HttpsError("invalid-argument", "Enter your name and a valid callback number.");
      }
      localReporter = { displayName, phoneNumber };
    } else {
      await this.identity.requireProfile(user);
    }
    const request = documentId(requestId);
    const ref = this.incident(key(user.uid, request));
    const same = await ref.get();
    if (same.exists) return publicIncident(same);
    const origin = location == null ? null : validateLocation(location);
    if (origin && consent !== true) throw new HttpsError("permission-denied", "Location consent is required.");
    await limitPerMinute(this.db, user.uid, "sos", 5);
    const [contacts, matches, profile] = await Promise.all([
      this.identity.trustedRecipients(user.uid),
      this.candidates(user.uid, origin),
      this.identity.getCurrentUser(user),
    ]);
    const responders = matches.slice(0, initialLimit);
    const active = this.active(user.uid);
    const id = await this.db.runTransaction(async (tx) => {
      const [sameRequest, existing] = await tx.getAll(ref, active);
      if (stillAuthorized && !await stillAuthorized(tx)) {
        throw new HttpsError("failed-precondition", "The journey no longer requires escalation.");
      }
      if (sameRequest.exists) return sameRequest.id;
      if (existing.exists) return existing.get("id") as string;

      const escalationMs = this.escalationMs();
      const fields = {
        userId: user.uid, type, requestId: request,
        reporterName: localReporter?.displayName ?? (profile?.displayName || "SafeCircle user"),
        reporterPhone: localReporter?.phoneNumber ?? profile?.phoneNumber ?? "",
        status: "NOTIFICATION_PENDING",
        notificationStatus: "PENDING", responderAcknowledgementStatus: "WAITING",
        location: origin, locationAccuracy: origin?.accuracyMeters ?? null,
        locationSharingStatus: origin ? "SHARED" : "NOT_SHARED",
        assignedResponderIds: responders, contactCount: contacts.length, responderCount: responders.length,
        createdAt: FieldValue.serverTimestamp(), updatedAt: FieldValue.serverTimestamp(),
        ...(origin ? { escalateAt: Timestamp.fromMillis(Date.now() + escalationMs) } : {}),
      };
      tx.create(ref, fields);
      tx.create(active, { id: ref.id });
      this.event(tx, sameRequest, "ACTIVE", user.uid);
      this.event(tx, sameRequest, "NOTIFICATION_PENDING", "system", responders.length + contacts.length);
      this.alerts.enqueue(tx, "TRUSTED_CONTACT", ref.id, contacts);
      this.alerts.enqueue(tx, "RESPONDER_ALERT", ref.id, responders);
      return ref.id;
    });
    return this.getIncident(user, id);
  }

  async acknowledgeIncident(user: Principal, id: string) {
    await this.db.runTransaction(async (tx) => {
      const record = await tx.get(this.incident(id));
      const role = await this.assertAccess(tx, user, record);
      if (role !== "responder") throw new HttpsError("permission-denied", "An assigned responder is required.");
      if (record.get("acknowledgedBy") === user.uid) return;
      if (!dispatchable(record.get("status"))) throw new HttpsError("failed-precondition", "This incident cannot be acknowledged.");
      const notice = await tx.get(this.db.collection("notifications").doc(notificationId(id, "RESPONDER_ALERT", user.uid)));
      tx.update(record.ref, {
        status: "ACKNOWLEDGED", responderAcknowledgementStatus: "ACKNOWLEDGED",
        acknowledgedBy: user.uid, updatedAt: FieldValue.serverTimestamp(), escalateAt: FieldValue.delete(),
      });
      if (notice.exists) tx.update(notice.ref, { acknowledgedAt: FieldValue.serverTimestamp() });
      this.event(tx, record, "ACKNOWLEDGED", user.uid);
      this.alerts.enqueue(tx, "RESPONDER_ACKNOWLEDGED", id, [record.get("userId")]);
    });
    return {};
  }

  async resolveIncident(user: Principal, id: string) {
    await this.db.runTransaction(async (tx) => {
      const record = await tx.get(this.incident(id));
      await this.assertAccess(tx, user, record);
      const status = record.get("status");
      if (status === "RESOLVED") return;
      if (!dispatchable(status) && status !== "ACKNOWLEDGED") {
        throw new HttpsError("failed-precondition", "This incident cannot be resolved.");
      }
      tx.update(record.ref, {
        status: "RESOLVED", resolvedAt: FieldValue.serverTimestamp(), updatedAt: FieldValue.serverTimestamp(),
        location: null, locationAccuracy: null,
        reporterPhone: FieldValue.delete(), userContext: FieldValue.delete(),
        locationSharingStatus: record.get("locationSharingStatus") === "SHARED" ? "ENDED" : record.get("locationSharingStatus"),
        escalateAt: FieldValue.delete(),
      });
      this.event(tx, record, "RESOLVED", user.uid);
      this.alerts.enqueue(tx, "INCIDENT_RESOLVED", id, [record.get("userId"), ...record.get("assignedResponderIds")]);
    });
    return {};
  }

  async closeIncident(user: Principal, id: string) {
    await this.db.runTransaction(async (tx) => {
      const record = await tx.get(this.incident(id));
      if (await this.assertAccess(tx, user, record) !== "owner") {
        throw new HttpsError("permission-denied", "Only the incident owner can close it.");
      }
      if (record.get("status") === "CLOSED") return;
      if (record.get("status") !== "RESOLVED") throw new HttpsError("failed-precondition", "Resolve the incident first.");
      tx.update(record.ref, { status: "CLOSED", closedAt: FieldValue.serverTimestamp(), updatedAt: FieldValue.serverTimestamp() });
      tx.delete(this.active(user.uid));
      this.event(tx, record, "CLOSED", user.uid);
    });
    return {};
  }

  async stopSharingLocation(user: Principal, id: string) {
    await this.db.runTransaction(async (tx) => {
      const record = await tx.get(this.incident(id));
      if (await this.assertAccess(tx, user, record) !== "owner") {
        throw new HttpsError("permission-denied", "Only the incident owner can stop sharing.");
      }
      if (record.get("locationSharingStatus") !== "SHARED") return;
      tx.update(record.ref, {
        location: null, locationAccuracy: null, locationSharingStatus: "WITHDRAWN",
        escalateAt: FieldValue.delete(), updatedAt: FieldValue.serverTimestamp(),
      });
      this.event(tx, record, "LOCATION_SHARING_STOPPED", user.uid);
    });
    return {};
  }

  async runEscalation() {
    const now = Timestamp.now();
    const due = await this.db.collection("incidents").where("escalateAt", "<=", now).limit(50).get();
    for (const record of due.docs) {
      const matches = await this.candidates(record.get("userId"), record.get("location") ?? null);
      await this.db.runTransaction(async (tx) => {
        const current = await tx.get(record.ref);
        const deadline = current.get("escalateAt");
        if (!(deadline instanceof Timestamp) || deadline.toMillis() > now.toMillis() ||
            !dispatchable(current.get("status")) || current.get("locationSharingStatus") !== "SHARED") return;
        const existing = current.get("assignedResponderIds") as string[];
        const added = matches.filter((uid) => !existing.includes(uid)).slice(0, additionalLimit);
        tx.update(current.ref, {
          escalateAt: FieldValue.delete(), assignedResponderIds: [...existing, ...added],
          responderCount: existing.length + added.length, updatedAt: FieldValue.serverTimestamp(),
        });
        this.event(tx, current, "ESCALATED", "system", added.length);
        this.alerts.enqueue(tx, "RESPONDER_ALERT", current.id, added);
      });
    }
  }
}
