import {
  CallerAuthContext,
  EmergencyIncident,
  IncidentEvent,
  IncidentState,
  IncidentWithHistory,
  LocationData,
} from "./types.js";

/**
 * Identity & authorization contract required from `functions/src/identity/`.
 */
export interface AuthenticatedCaller {
  userId: string;
  isActive: boolean;
  isVerifiedResponder: boolean;
  isSafetyOperator?: boolean;
}

export interface ResponderEligibility {
  userId: string;
  eligible: boolean;
  reason?: string;
}

export interface IdentityServicePort {
  /**
   * Validates the incoming auth context and resolves caller identity.
   * Should reject or throw when caller is unauthenticated or disabled.
   */
  authenticateCaller(authContext: CallerAuthContext): Promise<AuthenticatedCaller>;

  /**
   * Checks whether a responder is explicitly opted in, verified, and eligible
   * to accept emergency assignments.
   */
  verifyResponderEligibility(userId: string): Promise<ResponderEligibility>;

  /**
   * Returns consented emergency contact user/recipient IDs for the given user.
   */
  getEmergencyContactIds(userId: string): Promise<string[]>;
}

/**
 * Nearby responder lookup contract required from `functions/src/location/`.
 */
export interface NearbyResponderQuery {
  origin: LocationData;
  radiusMeters: number;
  excludeUserIds?: string[];
  limit?: number;
}

export interface NearbyEligibleResponder {
  userId: string;
  distanceMeters?: number;
}

export interface LocationServicePort {
  /**
   * Discovers verified, available nearby responders around `origin` within `radiusMeters`.
   * Location algorithms and responder availability filtering belong to the Location module.
   */
  findNearbyEligibleResponders(
    query: NearbyResponderQuery
  ): Promise<NearbyEligibleResponder[]>;
}

/**
 * Notification delivery contract required from `functions/src/notifications/`.
 */
export type NotificationDeliveryStatus = "PENDING" | "DELIVERED" | "FAILED";

export interface EmergencyNotificationRequest {
  incidentId: string;
  /** Committed event ID used for idempotent notification deduplication. */
  transitionEventId: string;
  recipientIds: string[];
  escalationLevel: number;
  /** Precise location is only shared with authorized recipients by the backend. */
  location: LocationData;
  localeHint?: string;
}

export interface NotificationDispatchResult {
  status: NotificationDeliveryStatus;
  deliveredRecipientIds: string[];
  failedRecipientIds: string[];
  failureReason?: string;
}

export interface NotificationServicePort {
  /**
   * Requests delivery of an emergency notification batch.
   * Must never report `DELIVERED` unless delivery to at least one recipient is confirmed.
   */
  sendEmergencyNotifications(
    request: EmergencyNotificationRequest
  ): Promise<NotificationDispatchResult>;
}

/**
 * Persistence contract for atomic incident & event-history operations.
 */
export interface IncidentMutationTransaction {
  getIncidentById(incidentId: string): Promise<EmergencyIncident | null>;
  findIncidentByRequestId(
    userId: string,
    requestId: string
  ): Promise<EmergencyIncident | null>;
  getIncidentEvents(incidentId: string): Promise<IncidentEvent[]>;
  saveIncident(incident: EmergencyIncident): Promise<void>;
  appendEvent(event: IncidentEvent): Promise<void>;
}

export interface IncidentRepository {
  runTransaction<T>(
    operation: (tx: IncidentMutationTransaction) => Promise<T>
  ): Promise<T>;
  getIncidentWithHistory(incidentId: string): Promise<IncidentWithHistory | null>;
}

export interface Clock {
  nowIso(): string;
}

export interface IdGenerator {
  nextId(prefix?: string): string;
}

export interface StateTransitionRule {
  from: IncidentState[];
  to: IncidentState;
}
