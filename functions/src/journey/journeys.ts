import { FieldValue, Timestamp } from "firebase-admin/firestore";
import type { Firestore, Transaction } from "firebase-admin/firestore";
import { HttpsError } from "firebase-functions/v2/https";
import { documentId, iso, limitPerMinute } from "../data";
import type { EmergencyService } from "../emergency/emergency";
import type { Principal } from "../identity/access";
import { authenticated } from "../identity/access";
import type { IdentityService } from "../identity/identity";
import { coordinates, object, requiredText, validateLocation } from "../location/validation";
import type { NotificationService } from "../notifications/notifications";
import { onSchedule } from "firebase-functions/v2/scheduler";

const graceMs = 120_000;
const millis = (value: unknown) => value instanceof Timestamp ? value.toMillis() : 0;

export class JourneyService {
  constructor(private readonly db: Firestore, private readonly identity: IdentityService,
    private readonly alerts: NotificationService, private readonly emergency: EmergencyService) {}

  private journey(id: string) { return this.db.collection("journeys").doc(id); }
  private active(uid: string) { return this.db.collection("active_journeys").doc(uid); }

  async startJourney(user: Principal, data: unknown) {
    await this.identity.requireProfile(user);
    await limitPerMinute(this.db, user.uid, "journey-start", 5);
    const payload = object(data);
    const destination = requiredText(payload.destination, "Destination", 120);
    const duration = payload.expectedMinutes;
    const interval = payload.checkInIntervalSeconds;
    if (typeof duration !== "number" || !Number.isInteger(duration) || duration < 5 || duration > 1440 ||
        typeof interval !== "number" || !Number.isInteger(interval) || interval < 60 || interval > 3600) {
      throw new HttpsError("invalid-argument", "Enter a valid arrival time and check-in interval.");
    }
    const point = payload.destinationLatitude == null && payload.destinationLongitude == null ? null :
      coordinates(payload.destinationLatitude, payload.destinationLongitude);
    const ref = this.db.collection("journeys").doc();
    const lock = this.active(user.uid);
    const now = Date.now();
    const checkInDueAt = Timestamp.fromMillis(now + interval * 1000);
    const expectedArrivalAt = Timestamp.fromMillis(now + duration * 60_000);
    return this.db.runTransaction(async (tx) => {
      const running = await tx.get(lock);
      if (running.exists) throw new HttpsError("failed-precondition", "A journey is already active.");
      tx.create(ref, {
        userId: user.uid, destination, destinationLatitude: point?.latitude ?? null,
        destinationLongitude: point?.longitude ?? null,
        status: "active", checkInStatus: "ON_TIME", startedAt: FieldValue.serverTimestamp(),
        checkInDueAt, expectedArrivalAt, checkInIntervalSeconds: interval, nextActionAt: checkInDueAt,
        shareLocation: payload.locationConsent === true, autoEscalate: payload.autoEscalate === true,
      });
      tx.create(lock, { id: ref.id });
      return { id: ref.id, expectedArrivalAt: iso(expectedArrivalAt), checkInDueAt: iso(checkInDueAt) };
    });
  }

  async changeJourney(user: Principal, data: unknown, action: "check-in" | "end" | "location") {
    const payload = object(data);
    const ref = this.journey(documentId(payload.journeyId));
    const fix = action === "location" ? validateLocation(payload.location) : null;
    if (fix) await limitPerMinute(this.db, user.uid, "journey-location", 6);
    await this.db.runTransaction(async (tx) => {
      const journey = await tx.get(ref);
      if (journey.get("userId") !== user.uid) throw new HttpsError("permission-denied", "Journey access denied.");
      if (journey.get("status") !== "active") {
        if (action === "end") return;
        throw new HttpsError("failed-precondition", "The journey has ended.");
      }
      if (action === "end") {
        tx.update(ref, { status: "ended", endedAt: FieldValue.serverTimestamp(),
          nextActionAt: FieldValue.delete(), lastLocation: FieldValue.delete() });
        tx.delete(this.active(user.uid));
      } else if (action === "check-in") {
        const due = Timestamp.fromMillis(Date.now() + Number(journey.get("checkInIntervalSeconds")) * 1000);
        tx.update(ref, { checkInDueAt: due, nextActionAt: due, lastCheckInAt: FieldValue.serverTimestamp(),
          checkInStatus: "ON_TIME" });
      } else {
        if (journey.get("shareLocation") !== true) throw new HttpsError("permission-denied", "Location consent is required.");
        tx.update(ref, { lastLocation: fix });
      }
    });
    return {};
  }

  async runReminders() {
    const now = Date.now();
    const records = await this.db.collection("journeys").where("nextActionAt", "<=", Timestamp.fromMillis(now)).limit(40).get();
    for (const record of records.docs) {
      const due = millis(record.get("nextActionAt"));
      const escalationGuard = async (tx: Transaction) => {
        const current = await tx.get(record.ref);
        return current.get("status") === "active" && current.get("checkInStatus") === "GRACE" &&
          current.get("autoEscalate") === true && millis(current.get("nextActionAt")) === due;
      };
      if (record.get("checkInStatus") === "GRACE" && record.get("autoEscalate") === true) {
        const uid = record.get("userId") as string;
        const owner: Principal = { uid, email: "", admin: false };
        try {
          const incident = await this.emergency.createIncident(owner, {
            requestId: "journey-" + record.id + "-" + due,
            location: record.get("shareLocation") === true ? record.get("lastLocation") : null, consent: true,
          }, "JOURNEY", escalationGuard);
          await this.db.runTransaction(async (tx) => {
            if (await escalationGuard(tx)) tx.update(record.ref, { checkInStatus: "ESCALATED",
              incidentId: incident.id, nextActionAt: FieldValue.delete() });
          });
        } catch (error) {
          if (!(error instanceof HttpsError) || error.code !== "failed-precondition") throw error;
        }
        continue;
      }
      await this.db.runTransaction(async (tx) => {
        const current = await tx.get(record.ref);
        if (current.get("status") !== "active" || millis(current.get("nextActionAt")) !== due) return;
        if (current.get("checkInStatus") === "ON_TIME") {
          tx.update(record.ref, { checkInStatus: "GRACE", nextActionAt: Timestamp.fromMillis(now + graceMs) });
          this.alerts.enqueue(tx, "JOURNEY_REMINDER", record.id + "-" + due, [current.get("userId")]);
        } else {
          tx.update(record.ref, { checkInStatus: "MISSED", nextActionAt: FieldValue.delete() });
        }
      });
    }
  }
}

export function journeyFunctions(service: JourneyService) {
  return {
    startJourney: authenticated((user, data) => service.startJourney(user, data)),
    checkIn: authenticated((user, data) => service.changeJourney(user, data, "check-in")),
    endJourney: authenticated((user, data) => service.changeJourney(user, data, "end")),
    updateJourneyLocation: authenticated((user, data) => service.changeJourney(user, data, "location")),
    remindJourneys: onSchedule("every 1 minutes", () => service.runReminders()),
  };
}
