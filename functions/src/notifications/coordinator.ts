import { getAuth } from "firebase-admin/auth";
import { FieldValue, getFirestore, Timestamp } from "firebase-admin/firestore";
import { logger } from "firebase-functions";
import { createHash } from "node:crypto";
import { decideEscalation, validateEscalationPolicy, type EscalationPolicy } from "./escalation.js";
import type { NotificationService } from "./service.js";

const COORDINATION = "notification_coordination";
const MAX_ALERTS_PER_OWNER_WINDOW = 3;
const OWNER_RATE_WINDOW_MS = 10 * 60_000;
const MAX_INCIDENT_RECIPIENTS = 30;
const LEASE_MS = 90_000;

export interface SosCoordinationResult {
  started: boolean;
  reason?: "invalid_incident" | "owner_not_found" | "rate_limited" | "already_started";
}

export class NotificationCoordinator {
  private readonly policy: EscalationPolicy;
  private readonly now: () => number;
  private readonly notifications: NotificationService;

  constructor(notifications: NotificationService, policy: EscalationPolicy, now: () => number = Date.now) {
    if (!validateEscalationPolicy(policy)) throw new Error("Invalid SOS escalation configuration");
    this.notifications = notifications;
    this.policy = policy;
    this.now = now;
  }

  /** Validates the server-created incident and account, persists its escalation plan, then sends the first wave. */
  async start(incidentId: string): Promise<SosCoordinationResult> {
    const firestore = getFirestore();
    const incidentRef = firestore.collection("incidents").doc(incidentId);
    const coordinationRef = firestore.collection(COORDINATION).doc(incidentId);
    const incidentSnapshot = await incidentRef.get();
    const incident = incidentSnapshot.data();
    if (!incidentSnapshot.exists || !incident || !isValidSosIncident(incident)) return { started: false, reason: "invalid_incident" };
    try {
      await getAuth().getUser(incident.userId);
    } catch (error) {
      if (isAuthUserNotFound(error)) return { started: false, reason: "owner_not_found" };
      throw error;
    }

    const rateRef = firestore.collection("notification_rate_limits").doc(incident.userId);
    const result = await firestore.runTransaction(async (transaction) => {
      const [existing, currentIncident, rate] = await Promise.all([
        transaction.get(coordinationRef), transaction.get(incidentRef), transaction.get(rateRef),
      ]);
      if (existing.exists) {
        return existing.data()?.initialDispatchComplete === true
          ? { started: false as const, reason: "already_started" as const }
          : { started: true as const };
      }
      const current = currentIncident.data();
      if (!current || current.status !== "open" || current.acknowledgedBy) return { started: false as const, reason: "invalid_incident" as const };
      const nowMs = this.now();
      const previousWindow = rate.data()?.windowStartedAt;
      const windowStartMs = previousWindow instanceof Timestamp ? previousWindow.toMillis() : 0;
      const insideWindow = windowStartMs > 0 && nowMs - windowStartMs < OWNER_RATE_WINDOW_MS;
      const count = insideWindow && typeof rate.data()?.count === "number" ? rate.data()!.count as number : 0;
      if (count >= MAX_ALERTS_PER_OWNER_WINDOW) {
        transaction.create(coordinationRef, {
          incidentId, ownerId: incident.userId, active: false, stopReason: "rate_limited",
          escalationStep: 0, maxSteps: this.policy.maxSteps, createdAt: FieldValue.serverTimestamp(), updatedAt: FieldValue.serverTimestamp(),
        });
        return { started: false as const, reason: "rate_limited" as const };
      }
      transaction.create(coordinationRef, {
        incidentId,
        ownerId: incident.userId,
        active: this.policy.maxSteps > 0,
        escalationStep: 0,
        maxSteps: this.policy.maxSteps,
        intervalSeconds: this.policy.intervalSeconds,
        nextEscalationAt: Timestamp.fromMillis(nowMs + this.policy.intervalSeconds * 1000),
        initialDispatchComplete: false,
        createdAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      });
      transaction.set(rateRef, {
        ownerId: incident.userId,
        windowStartedAt: Timestamp.fromMillis(insideWindow ? windowStartMs : nowMs),
        count: count + 1,
        updatedAt: FieldValue.serverTimestamp(),
      });
      return { started: true as const };
    });
    if (!result.started) return result;

    const dispatch = await this.notifications.dispatchIncidentCreated(incidentId);
    if (dispatch.retryableFailures > 0) throw new Error("Temporary notification failure; coordinator will retry.");
    await coordinationRef.update({ initialDispatchComplete: true, updatedAt: FieldValue.serverTimestamp() });
    return result;
  }

  /** Evaluates due active coordination records. Stable recipient IDs make a retried tick idempotent. */
  async runDue(limit = 100): Promise<{ escalated: number; stopped: number; waiting: number }> {
    const firestore = getFirestore();
    const candidates = await firestore.collection(COORDINATION).where("active", "==", true).limit(limit).get();
    const outcome = { escalated: 0, stopped: 0, waiting: 0 };
    for (const candidate of candidates.docs) {
      const step = await this.claimDue(candidate.id);
      if (step === "wait") { outcome.waiting += 1; continue; }
      if (step === "stop") { outcome.stopped += 1; continue; }
      try {
        // Re-resolves current authorized contacts/responders and stable notification IDs skip everyone already notified.
        const dispatch = await this.notifications.dispatchIncidentCreated(candidate.id, true);
        if (dispatch.retryableFailures > 0) throw new Error("Transient notification failure");
        await this.completeStep(candidate.id);
        outcome.escalated += 1;
      } catch (error) {
        await this.releaseLease(candidate.id);
        logger.warn("SOS notification escalation will retry", { incidentId: candidate.id });
        throw error;
      }
    }
    return outcome;
  }

  /** Mirrors the responder acknowledgement from the existing incident contract; never inferred from FCM state. */
  async recordAcknowledgement(incidentId: string, responderId: string): Promise<void> {
    const firestore = getFirestore();
    const incident = (await firestore.collection("incidents").doc(incidentId).get()).data();
    if (!incident || incident.acknowledgedBy !== responderId || !Array.isArray(incident.assignedResponderIds) || !incident.assignedResponderIds.includes(responderId)) return;
    const notificationRef = firestore.collection("notifications").doc(notificationIdFor(incidentId, responderId));
    await firestore.runTransaction(async (transaction) => {
      const [notification, coordination] = await Promise.all([
        transaction.get(notificationRef), transaction.get(firestore.collection(COORDINATION).doc(incidentId)),
      ]);
      if (notification.exists && Array.isArray(notification.data()?.recipientRoles) && notification.data()!.recipientRoles.includes("responder")) {
        transaction.update(notificationRef, { responderAcknowledgedBy: responderId, responderAcknowledgedAt: FieldValue.serverTimestamp(), updatedAt: FieldValue.serverTimestamp() });
      }
      if (coordination.exists && coordination.data()?.active === true) {
        transaction.update(coordination.ref, { active: false, stopReason: "responder_acknowledged", stoppedAt: FieldValue.serverTimestamp(), updatedAt: FieldValue.serverTimestamp(), leaseUntilMs: 0 });
      }
    });
  }

  async stopIfIncidentClosed(incidentId: string, status: string): Promise<void> {
    if (status === "open") return;
    await getFirestore().collection(COORDINATION).doc(incidentId).set({
      active: false, stopReason: status === "resolved" ? "incident_resolved" : status === "acknowledged" ? "responder_acknowledged" : "incident_closed",
      stoppedAt: FieldValue.serverTimestamp(), updatedAt: FieldValue.serverTimestamp(), leaseUntilMs: 0,
    }, { merge: true });
  }

  private async claimDue(incidentId: string): Promise<number | "wait" | "stop"> {
    const firestore = getFirestore();
    const coordinationRef = firestore.collection(COORDINATION).doc(incidentId);
    const incidentRef = firestore.collection("incidents").doc(incidentId);
    const nowMs = this.now();
    return firestore.runTransaction(async (transaction) => {
      const [coordinationSnapshot, incidentSnapshot] = await Promise.all([transaction.get(coordinationRef), transaction.get(incidentRef)]);
      const coordination = coordinationSnapshot.data();
      const incident = incidentSnapshot.data();
      if (!coordinationSnapshot.exists || !coordination || !incident || incident.status !== "open" || incident.acknowledgedBy || coordination.active !== true) {
        if (coordinationSnapshot.exists && coordination?.active === true) transaction.update(coordinationRef, { active: false, stopReason: incident?.acknowledgedBy ? "responder_acknowledged" : "incident_closed", stoppedAt: FieldValue.serverTimestamp(), updatedAt: FieldValue.serverTimestamp(), leaseUntilMs: 0 });
        return "stop";
      }
      const nextAt = coordination.nextEscalationAt instanceof Timestamp ? coordination.nextEscalationAt : Number.MAX_SAFE_INTEGER;
      const decision = decideEscalation({
        active: coordination.active === true,
        incidentStatus: incident.status,
        acknowledgedBy: typeof incident.acknowledgedBy === "string" ? incident.acknowledgedBy : null,
        nextEscalationAt: nextAt,
        escalationStep: typeof coordination.escalationStep === "number" ? coordination.escalationStep : 0,
        maxSteps: typeof coordination.maxSteps === "number" ? coordination.maxSteps : 0,
      }, nowMs);
      if (decision === "wait") return "wait";
      if (decision === "stop") {
        transaction.update(coordinationRef, { active: false, stopReason: "max_escalations", stoppedAt: FieldValue.serverTimestamp(), updatedAt: FieldValue.serverTimestamp() });
        return "stop";
      }
      if (typeof coordination.leaseUntilMs === "number" && coordination.leaseUntilMs > nowMs) return "wait";
      transaction.update(coordinationRef, { leaseUntilMs: nowMs + LEASE_MS, updatedAt: FieldValue.serverTimestamp() });
      return (coordination.escalationStep ?? 0) + 1;
    });
  }

  private async completeStep(incidentId: string): Promise<void> {
    const ref = getFirestore().collection(COORDINATION).doc(incidentId);
    await getFirestore().runTransaction(async (transaction) => {
      const snapshot = await transaction.get(ref);
      const data = snapshot.data();
      if (!data || data.active !== true) return;
      const step = (data.escalationStep ?? 0) + 1;
      const active = step < data.maxSteps;
      transaction.update(ref, {
        escalationStep: step,
        active,
        ...(active ? { nextEscalationAt: Timestamp.fromMillis(this.now() + data.intervalSeconds * 1000) } : { stopReason: "max_escalations", stoppedAt: FieldValue.serverTimestamp() }),
        leaseUntilMs: 0,
        updatedAt: FieldValue.serverTimestamp(),
      });
    });
  }

  private async releaseLease(incidentId: string): Promise<void> {
    await getFirestore().collection(COORDINATION).doc(incidentId).set({ leaseUntilMs: 0, updatedAt: FieldValue.serverTimestamp() }, { merge: true });
  }
}

export function isValidSosIncident(value: Record<string, unknown>): value is Record<string, unknown> & { userId: string; status: "open" } {
  return typeof value.userId === "string" && value.userId.length > 0 && value.userId.length <= 128 &&
    value.status === "open" && value.createdAt instanceof Timestamp &&
    (value.assignedResponderIds === undefined || (Array.isArray(value.assignedResponderIds) && value.assignedResponderIds.length <= MAX_INCIDENT_RECIPIENTS));
}

function notificationIdFor(incidentId: string, responderId: string): string {
  return createHash("sha256").update(`${incidentId}:${responderId}:incident_alert`).digest("hex");
}
function isAuthUserNotFound(error: unknown): boolean {
  return !!error && typeof error === "object" && "code" in error && (error as { code?: unknown }).code === "auth/user-not-found";
}
