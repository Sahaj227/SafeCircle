# Emergency Incident & Escalation Module — Interface Contracts

This document specifies the exact interfaces that `functions/src/emergency/` provides and requires from the other SafeCircle backend modules.

## 1. Interfaces Provided by `functions/src/emergency/`

`EmergencyService` exposes:

- `createIncident(authContext, { requestId, location, searchRadiusMeters?, localeHint? }): Promise<EmergencyIncident>`
- `getIncident(authContext, { incidentId }): Promise<IncidentWithHistory>`
- `confirmNotificationDelivery(authContext, { incidentId, transitionEventId, deliveredRecipientIds }): Promise<EmergencyIncident>`
- `triggerEscalation(authContext, { incidentId, reason?, expandedRadiusMeters?, localeHint? }): Promise<EmergencyIncident>`
- `acknowledgeIncident(authContext, { incidentId }): Promise<EmergencyIncident>`
- `resolveIncident(authContext, { incidentId, resolutionNote? }): Promise<EmergencyIncident>`
- `closeIncident(authContext, { incidentId, closureReason? }): Promise<EmergencyIncident>`

### Required Incident States
- `ACTIVE`
- `NOTIFICATION_PENDING`
- `NOTIFIED`
- `ACKNOWLEDGED`
- `RESOLVED`
- `CLOSED`

Allowed transitions:
- `ACTIVE` → `NOTIFICATION_PENDING` | `ACKNOWLEDGED` | `RESOLVED`
- `NOTIFICATION_PENDING` → `NOTIFIED` | `ACKNOWLEDGED` | `RESOLVED`
- `NOTIFIED` → `ACKNOWLEDGED` | `RESOLVED`
- `ACKNOWLEDGED` → `RESOLVED`
- `RESOLVED` → `CLOSED`

> Note for shared Flutter model (`lib/data/models/incident.dart` & `docs/database-schema.md`): `toSharedIncidentStatus()` maps `ACTIVE`/`NOTIFICATION_PENDING`/`NOTIFIED` → `open`, `ACKNOWLEDGED` → `acknowledged`, and `RESOLVED`/`CLOSED` → `resolved` until the team agrees on expanding the shared Dart enum.

---

## 2. Interface Required from Identity (`functions/src/identity/`, Person 1)

Interface: `IdentityServicePort` (defined in `ports.ts`)

```ts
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
  authenticateCaller(authContext: CallerAuthContext): Promise<AuthenticatedCaller>;
  verifyResponderEligibility(userId: string): Promise<ResponderEligibility>;
  getEmergencyContactIds(userId: string): Promise<string[]>;
}
```

**Expectations:**
- `authenticateCaller`: Verifies Firebase Auth UID/claims and account status; throws `EmergencyServiceError("unauthenticated", ...)` when missing/invalid.
- `verifyResponderEligibility`: Confirms the responder is explicitly opted in, verified/approved, and eligible to acknowledge incidents.
- `getEmergencyContactIds`: Returns consented emergency contact recipient IDs for the SOS owner.

---

## 3. Interface Required from Location (`functions/src/location/`, Person 3)

Interface: `LocationServicePort` (defined in `ports.ts`)

```ts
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
  findNearbyEligibleResponders(
    query: NearbyResponderQuery
  ): Promise<NearbyEligibleResponder[]>;
}
```

**Expectations:**
- Encapsulates all geospatial lookup, distance calculation, and responder availability filtering.
- Excludes any IDs in `excludeUserIds` (including the incident owner and already-assigned responders during escalation).

---

## 4. Interface Required from Notification Service (`functions/src/notifications/`, Person 4)

Interface: `NotificationServicePort` (defined in `ports.ts`)

```ts
export type NotificationDeliveryStatus = "PENDING" | "DELIVERED" | "FAILED";

export interface EmergencyNotificationRequest {
  incidentId: string;
  transitionEventId: string;
  recipientIds: string[];
  escalationLevel: number;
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
  sendEmergencyNotifications(
    request: EmergencyNotificationRequest
  ): Promise<NotificationDispatchResult>;
}
```

**Expectations:**
- Uses `transitionEventId` for idempotent deduplication across retries.
- Returns `"DELIVERED"` **only** when delivery to at least one recipient is confirmed by the delivery backend.
- Returns `"PENDING"` when dispatch is queued asynchronously; later confirmation calls `EmergencyService.confirmNotificationDelivery(...)`.
- Ensures `location` is only delivered to authorized recipients.

---

## 5. Integration Notes for Person 4 (`functions/src/index.ts`)

Use `createEmergencyCallableHandlers(emergencyService)` from `functions/src/emergency/handlers.ts` to wire and export `createIncident`, `getIncident`, `acknowledgeIncident`, `resolveIncident`, `closeIncident`, and `triggerEscalation` once the concrete `IdentityServicePort`, `LocationServicePort`, and `NotificationServicePort` implementations are ready.
