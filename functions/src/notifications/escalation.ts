import type { Timestamp } from "firebase-admin/firestore";

export interface EscalationPolicy {
  intervalSeconds: number;
  maxSteps: number;
}

export interface EscalationSnapshot {
  active: boolean;
  incidentStatus: string;
  acknowledgedBy?: string | null;
  nextEscalationAt: Timestamp | number;
  escalationStep: number;
  maxSteps: number;
}

export type EscalationDecision = "stop" | "wait" | "escalate";

/** Pure policy used by the scheduled coordinator and unit tests. */
export function decideEscalation(snapshot: EscalationSnapshot, nowMs: number): EscalationDecision {
  if (!snapshot.active || snapshot.incidentStatus !== "open" || !!snapshot.acknowledgedBy || snapshot.escalationStep >= snapshot.maxSteps) {
    return "stop";
  }
  const dueAt = typeof snapshot.nextEscalationAt === "number" ? snapshot.nextEscalationAt : snapshot.nextEscalationAt.toMillis();
  return nowMs >= dueAt ? "escalate" : "wait";
}

export function validateEscalationPolicy(policy: EscalationPolicy): boolean {
  return Number.isInteger(policy.intervalSeconds) && policy.intervalSeconds >= 30 && policy.intervalSeconds <= 86_400 &&
    Number.isInteger(policy.maxSteps) && policy.maxSteps >= 0 && policy.maxSteps <= 5;
}
