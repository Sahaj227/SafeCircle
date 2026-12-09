export const INCIDENT_STATES = [
  "ACTIVE",
  "NOTIFICATION_PENDING",
  "NOTIFIED",
  "ACKNOWLEDGED",
  "RESOLVED",
  "CLOSED",
] as const;

export type IncidentState = (typeof INCIDENT_STATES)[number];

/**
 * Legacy/shared coarse status used by the starter Flutter model
 * (`lib/data/models/incident.dart`: `open`, `acknowledged`, `resolved`).
 */
export type SharedIncidentStatus = "open" | "acknowledged" | "resolved";

export const INCIDENT_EVENT_TYPES = [
  "CREATED",
  "NOTIFICATION_PENDING",
  "NOTIFICATION_DELIVERY_FAILED",
  "NOTIFIED",
  "ESCALATED",
  "ACKNOWLEDGED",
  "RESOLVED",
  "CLOSED",
] as const;

export type IncidentEventType = (typeof INCIDENT_EVENT_TYPES)[number];

export interface LocationData {
  latitude: number;
  longitude: number;
  capturedAt: string;
  accuracyMeters?: number;
}

export interface EmergencyIncident {
  id: string;
  userId: string;
  requestId: string;
  status: IncidentState;
  location: LocationData;
  assignedResponderIds: string[];
  notifiedRecipientIds: string[];
  escalationLevel: number;
  createdAt: string;
  updatedAt: string;
  lastEscalatedAt?: string;
  acknowledgedBy?: string;
  acknowledgedAt?: string;
  resolvedBy?: string;
  resolvedAt?: string;
  closedBy?: string;
  closedAt?: string;
  closureReason?: string;
}

export interface IncidentEvent {
  id: string;
  incidentId: string;
  type: IncidentEventType;
  actorUserId: string;
  createdAt: string;
  metadata?: Record<string, unknown>;
}

export interface IncidentWithHistory {
  incident: EmergencyIncident;
  events: IncidentEvent[];
}

export interface CallerAuthContext {
  uid?: string;
  tokenClaims?: Record<string, unknown>;
}

export interface CreateIncidentInput {
  requestId: string;
  location: LocationData;
  /** Initial search radius in meters; defaults to service configuration. */
  searchRadiusMeters?: number;
  /** Optional BCP-47 locale hint passed through to notification delivery. */
  localeHint?: string;
}

export interface GetIncidentInput {
  incidentId: string;
}

export interface TriggerEscalationInput {
  incidentId: string;
  reason?: string;
  /** Optional expanded search radius in meters. */
  expandedRadiusMeters?: number;
  localeHint?: string;
}

export interface ConfirmNotificationDeliveryInput {
  incidentId: string;
  transitionEventId: string;
  deliveredRecipientIds: string[];
}

export interface AcknowledgeIncidentInput {
  incidentId: string;
}

export interface ResolveIncidentInput {
  incidentId: string;
  resolutionNote?: string;
}

export interface CloseIncidentInput {
  incidentId: string;
  closureReason?: string;
}

export interface EmergencyServiceConfig {
  defaultSearchRadiusMeters: number;
  escalationRadiusStepMeters: number;
  maxEscalationLevel: number;
  maxRespondersPerDispatch: number;
}

export const DEFAULT_EMERGENCY_SERVICE_CONFIG: EmergencyServiceConfig = {
  defaultSearchRadiusMeters: 2000,
  escalationRadiusStepMeters: 3000,
  maxEscalationLevel: 3,
  maxRespondersPerDispatch: 10,
};

export type EmergencyErrorCode =
  | "unauthenticated"
  | "permission-denied"
  | "invalid-argument"
  | "not-found"
  | "failed-precondition"
  | "internal";

export class EmergencyServiceError extends Error {
  readonly code: EmergencyErrorCode;

  constructor(code: EmergencyErrorCode, message: string) {
    super(message);
    this.name = "EmergencyServiceError";
    this.code = code;
  }
}
