import {
  EmergencyServiceError,
  IncidentState,
  SharedIncidentStatus,
} from "./types.js";

const ALLOWED_TRANSITIONS: Record<IncidentState, readonly IncidentState[]> = {
  ACTIVE: ["NOTIFICATION_PENDING", "ACKNOWLEDGED", "RESOLVED"],
  NOTIFICATION_PENDING: ["NOTIFIED", "ACKNOWLEDGED", "RESOLVED"],
  NOTIFIED: ["ACKNOWLEDGED", "RESOLVED"],
  ACKNOWLEDGED: ["RESOLVED"],
  RESOLVED: ["CLOSED"],
  CLOSED: [],
};

export const ESCALATABLE_STATES: readonly IncidentState[] = [
  "ACTIVE",
  "NOTIFICATION_PENDING",
  "NOTIFIED",
];

export function canTransitionIncidentState(
  from: IncidentState,
  to: IncidentState
): boolean {
  return ALLOWED_TRANSITIONS[from].includes(to);
}

export function assertValidIncidentTransition(
  from: IncidentState,
  to: IncidentState
): void {
  if (!canTransitionIncidentState(from, to)) {
    throw new EmergencyServiceError(
      "failed-precondition",
      `Cannot transition incident from ${from} to ${to}.`
    );
  }
}

export function isIncidentEscalatable(state: IncidentState): boolean {
  return ESCALATABLE_STATES.includes(state);
}

/**
 * Maps fine-grained backend incident states to the coarse 3-state enum
 * currently used in `lib/data/models/incident.dart`.
 */
export function toSharedIncidentStatus(
  state: IncidentState
): SharedIncidentStatus {
  switch (state) {
    case "ACTIVE":
    case "NOTIFICATION_PENDING":
    case "NOTIFIED":
      return "open";
    case "ACKNOWLEDGED":
      return "acknowledged";
    case "RESOLVED":
    case "CLOSED":
      return "resolved";
  }
}
