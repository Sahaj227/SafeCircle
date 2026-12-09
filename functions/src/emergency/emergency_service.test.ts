import assert from "node:assert/strict";
import { describe, it } from "node:test";

import { EmergencyService } from "./emergency_service.js";
import {
  AuthenticatedCaller,
  Clock,
  EmergencyNotificationRequest,
  IdGenerator,
  IdentityServicePort,
  IncidentMutationTransaction,
  IncidentRepository,
  LocationServicePort,
  NearbyEligibleResponder,
  NearbyResponderQuery,
  NotificationDispatchResult,
  NotificationServicePort,
  ResponderEligibility,
} from "./ports.js";
import {
  CallerAuthContext,
  EmergencyIncident,
  EmergencyServiceError,
  IncidentEvent,
  IncidentWithHistory,
  LocationData,
} from "./types.js";

class InMemoryIncidentRepository implements IncidentRepository {
  private readonly incidents = new Map<string, EmergencyIncident>();
  private readonly eventsByIncident = new Map<string, IncidentEvent[]>();

  async runTransaction<T>(
    operation: (tx: IncidentMutationTransaction) => Promise<T>
  ): Promise<T> {
    const stagedIncidents = new Map(
      Array.from(this.incidents.entries()).map(([id, inc]) => [
        id,
        structuredClone(inc),
      ])
    );
    const stagedEvents = new Map(
      Array.from(this.eventsByIncident.entries()).map(([id, evts]) => [
        id,
        structuredClone(evts),
      ])
    );

    const tx: IncidentMutationTransaction = {
      async getIncidentById(incidentId: string) {
        const inc = stagedIncidents.get(incidentId);
        return inc ? structuredClone(inc) : null;
      },
      async findIncidentByRequestId(userId: string, requestId: string) {
        for (const inc of stagedIncidents.values()) {
          if (inc.userId === userId && inc.requestId === requestId) {
            return structuredClone(inc);
          }
        }
        return null;
      },
      async getIncidentEvents(incidentId: string) {
        return structuredClone(stagedEvents.get(incidentId) ?? []);
      },
      async saveIncident(incident: EmergencyIncident) {
        stagedIncidents.set(incident.id, structuredClone(incident));
      },
      async appendEvent(event: IncidentEvent) {
        const existing = stagedEvents.get(event.incidentId) ?? [];
        existing.push(structuredClone(event));
        stagedEvents.set(event.incidentId, existing);
      },
    };

    const result = await operation(tx);

    this.incidents.clear();
    for (const [id, inc] of stagedIncidents.entries()) {
      this.incidents.set(id, inc);
    }
    this.eventsByIncident.clear();
    for (const [id, evts] of stagedEvents.entries()) {
      this.eventsByIncident.set(id, evts);
    }

    return result;
  }

  async getIncidentWithHistory(
    incidentId: string
  ): Promise<IncidentWithHistory | null> {
    const incident = this.incidents.get(incidentId);
    if (!incident) {
      return null;
    }
    return {
      incident: structuredClone(incident),
      events: structuredClone(this.eventsByIncident.get(incidentId) ?? []),
    };
  }
}

class FakeIdentityService implements IdentityServicePort {
  private readonly users = new Map<string, AuthenticatedCaller>();
  private readonly eligibility = new Map<string, ResponderEligibility>();
  private readonly contacts = new Map<string, string[]>();

  registerUser(user: AuthenticatedCaller, eligible?: ResponderEligibility): void {
    this.users.set(user.userId, user);
    if (eligible) {
      this.eligibility.set(user.userId, eligible);
    } else {
      this.eligibility.set(user.userId, {
        userId: user.userId,
        eligible: user.isVerifiedResponder,
      });
    }
  }

  setEmergencyContacts(userId: string, contactIds: string[]): void {
    this.contacts.set(userId, contactIds);
  }

  async authenticateCaller(
    authContext: CallerAuthContext
  ): Promise<AuthenticatedCaller> {
    if (!authContext.uid) {
      throw new EmergencyServiceError(
        "unauthenticated",
        "Missing authentication UID."
      );
    }
    const user = this.users.get(authContext.uid);
    if (!user) {
      throw new EmergencyServiceError("unauthenticated", "Unknown user.");
    }
    return user;
  }

  async verifyResponderEligibility(
    userId: string
  ): Promise<ResponderEligibility> {
    return (
      this.eligibility.get(userId) ?? {
        userId,
        eligible: false,
        reason: "Not registered as a responder.",
      }
    );
  }

  async getEmergencyContactIds(userId: string): Promise<string[]> {
    return [...(this.contacts.get(userId) ?? [])];
  }
}

class FakeLocationService implements LocationServicePort {
  readonly queries: NearbyResponderQuery[] = [];
  private respondersByMinRadius: Array<{
    responder: NearbyEligibleResponder;
    minRadiusMeters: number;
  }> = [];

  setResponders(
    entries: Array<{ userId: string; distanceMeters: number }>
  ): void {
    this.respondersByMinRadius = entries.map((entry) => ({
      responder: { userId: entry.userId, distanceMeters: entry.distanceMeters },
      minRadiusMeters: entry.distanceMeters,
    }));
  }

  async findNearbyEligibleResponders(
    query: NearbyResponderQuery
  ): Promise<NearbyEligibleResponder[]> {
    this.queries.push(structuredClone(query));
    const excluded = new Set(query.excludeUserIds ?? []);
    const matches = this.respondersByMinRadius
      .filter(
        (item) =>
          item.minRadiusMeters <= query.radiusMeters &&
          !excluded.has(item.responder.userId)
      )
      .map((item) => item.responder);

    return query.limit ? matches.slice(0, query.limit) : matches;
  }
}

class FakeNotificationService implements NotificationServicePort {
  readonly requests: EmergencyNotificationRequest[] = [];
  mode: "DELIVERED" | "PENDING" | "FAILED" | "THROW" = "DELIVERED";

  async sendEmergencyNotifications(
    request: EmergencyNotificationRequest
  ): Promise<NotificationDispatchResult> {
    this.requests.push(structuredClone(request));

    if (this.mode === "THROW") {
      throw new Error("Push gateway unavailable");
    }

    if (this.mode === "PENDING") {
      return {
        status: "PENDING",
        deliveredRecipientIds: [],
        failedRecipientIds: [],
      };
    }

    if (this.mode === "FAILED") {
      return {
        status: "FAILED",
        deliveredRecipientIds: [],
        failedRecipientIds: [...request.recipientIds],
        failureReason: "No active push tokens",
      };
    }

    return {
      status: "DELIVERED",
      deliveredRecipientIds: [...request.recipientIds],
      failedRecipientIds: [],
    };
  }
}

class SequentialClock implements Clock {
  private tick = 0;

  nowIso(): string {
    const ms = Date.parse("2026-12-09T10:00:00.000Z") + this.tick * 1000;
    this.tick += 1;
    return new Date(ms).toISOString();
  }
}

class SequentialIdGenerator implements IdGenerator {
  private counter = 0;

  nextId(prefix = "id"): string {
    this.counter += 1;
    return `${prefix}_${this.counter}`;
  }
}

const SAMPLE_LOCATION: LocationData = {
  latitude: 12.9716,
  longitude: 77.5946,
  capturedAt: "2026-12-09T09:59:55.000Z",
  accuracyMeters: 8,
};

function createTestHarness() {
  const repository = new InMemoryIncidentRepository();
  const identity = new FakeIdentityService();
  const location = new FakeLocationService();
  const notifications = new FakeNotificationService();

  identity.registerUser({
    userId: "user_1",
    isActive: true,
    isVerifiedResponder: false,
  });
  identity.registerUser({
    userId: "user_2",
    isActive: true,
    isVerifiedResponder: false,
  });
  identity.registerUser({
    userId: "resp_1",
    isActive: true,
    isVerifiedResponder: true,
  });
  identity.registerUser({
    userId: "resp_2",
    isActive: true,
    isVerifiedResponder: true,
  });
  identity.registerUser({
    userId: "resp_unassigned",
    isActive: true,
    isVerifiedResponder: true,
  });
  identity.registerUser(
    {
      userId: "resp_unverified",
      isActive: true,
      isVerifiedResponder: false,
    },
    {
      userId: "resp_unverified",
      eligible: false,
      reason: "Verification revoked",
    }
  );
  identity.registerUser({
    userId: "operator_1",
    isActive: true,
    isVerifiedResponder: false,
    isSafetyOperator: true,
  });

  identity.setEmergencyContacts("user_1", ["contact_1"]);
  location.setResponders([
    { userId: "resp_1", distanceMeters: 450 },
    { userId: "resp_2", distanceMeters: 3500 },
  ]);

  const service = new EmergencyService({
    identityService: identity,
    locationService: location,
    notificationService: notifications,
    incidentRepository: repository,
    clock: new SequentialClock(),
    idGenerator: new SequentialIdGenerator(),
  });

  return { service, repository, identity, location, notifications };
}

describe("EmergencyService", () => {
  it("Normal SOS: creates incident, requests responders & notifications, transitions ACTIVE -> NOTIFICATION_PENDING -> NOTIFIED, and enforces read privacy", async () => {
    const { service, location, notifications } = createTestHarness();

    const incident = await service.createIncident(
      { uid: "user_1" },
      { requestId: "req-sos-1", location: SAMPLE_LOCATION }
    );

    assert.equal(incident.status, "NOTIFIED");
    assert.deepEqual(incident.assignedResponderIds, ["resp_1"]);
    assert.deepEqual(incident.notifiedRecipientIds, ["resp_1", "contact_1"]);
    assert.equal(incident.escalationLevel, 0);

    assert.equal(location.queries.length, 1);
    assert.equal(location.queries[0].radiusMeters, 2000);
    assert.equal(notifications.requests.length, 1);
    assert.ok(notifications.requests[0].transitionEventId.startsWith("evt_"));

    const ownerView = await service.getIncident(
      { uid: "user_1" },
      { incidentId: incident.id }
    );
    assert.deepEqual(
      ownerView.events.map((e) => e.type),
      ["CREATED", "NOTIFICATION_PENDING", "NOTIFIED"]
    );

    const responderView = await service.getIncident(
      { uid: "resp_1" },
      { incidentId: incident.id }
    );
    assert.equal(responderView.incident.id, incident.id);

    await assert.rejects(
      () =>
        service.getIncident({ uid: "user_2" }, { incidentId: incident.id }),
      (err: unknown) =>
        err instanceof EmergencyServiceError &&
        err.code === "permission-denied"
    );
  });

  it("keeps incident in NOTIFICATION_PENDING until delivery is confirmed", async () => {
    const { service, notifications } = createTestHarness();
    notifications.mode = "PENDING";

    const created = await service.createIncident(
      { uid: "user_1" },
      { requestId: "req-pending-1", location: SAMPLE_LOCATION }
    );
    assert.equal(created.status, "NOTIFICATION_PENDING");
    assert.deepEqual(created.notifiedRecipientIds, []);

    const confirmed = await service.confirmNotificationDelivery(
      { uid: "operator_1" },
      {
        incidentId: created.id,
        transitionEventId: notifications.requests[0].transitionEventId,
        deliveredRecipientIds: ["resp_1"],
      }
    );
    assert.equal(confirmed.status, "NOTIFIED");
    assert.deepEqual(confirmed.notifiedRecipientIds, ["resp_1"]);
  });

  it("Duplicate SOS: returns existing incident for same userId and requestId without duplicating events or notifications", async () => {
    const { service, notifications } = createTestHarness();

    const first = await service.createIncident(
      { uid: "user_1" },
      { requestId: "req-dup-1", location: SAMPLE_LOCATION }
    );
    const second = await service.createIncident(
      { uid: "user_1" },
      { requestId: "req-dup-1", location: SAMPLE_LOCATION }
    );

    assert.equal(second.id, first.id);
    assert.equal(notifications.requests.length, 1);

    const history = await service.getIncident(
      { uid: "user_1" },
      { incidentId: first.id }
    );
    assert.equal(history.events.length, 3);

    // Same requestId for a different user must still create a separate incident.
    const otherUserIncident = await service.createIncident(
      { uid: "user_2" },
      { requestId: "req-dup-1", location: SAMPLE_LOCATION }
    );
    assert.notEqual(otherUserIncident.id, first.id);
  });

  it("Unauthorized acknowledgement: rejects unassigned, unverified, non-responder, and unauthenticated callers", async () => {
    const { service } = createTestHarness();

    const incident = await service.createIncident(
      { uid: "user_1" },
      { requestId: "req-unauth-ack", location: SAMPLE_LOCATION }
    );

    await assert.rejects(
      () =>
        service.acknowledgeIncident(
          { uid: undefined },
          { incidentId: incident.id }
        ),
      (err: unknown) =>
        err instanceof EmergencyServiceError && err.code === "unauthenticated"
    );

    await assert.rejects(
      () =>
        service.acknowledgeIncident(
          { uid: "user_1" },
          { incidentId: incident.id }
        ),
      (err: unknown) =>
        err instanceof EmergencyServiceError &&
        err.code === "permission-denied"
    );

    await assert.rejects(
      () =>
        service.acknowledgeIncident(
          { uid: "resp_unverified" },
          { incidentId: incident.id }
        ),
      (err: unknown) =>
        err instanceof EmergencyServiceError &&
        err.code === "permission-denied"
    );

    await assert.rejects(
      () =>
        service.acknowledgeIncident(
          { uid: "resp_unassigned" },
          { incidentId: incident.id }
        ),
      (err: unknown) =>
        err instanceof EmergencyServiceError &&
        err.code === "permission-denied"
    );

    const unchanged = await service.getIncident(
      { uid: "user_1" },
      { incidentId: incident.id }
    );
    assert.equal(unchanged.incident.status, "NOTIFIED");
    assert.equal(unchanged.incident.acknowledgedBy, undefined);
  });

  it("Escalation: expands responder search radius, notifies new responders & contacts, and records ESCALATED event", async () => {
    const { service, location, notifications } = createTestHarness();

    const incident = await service.createIncident(
      { uid: "user_1" },
      { requestId: "req-esc-1", location: SAMPLE_LOCATION }
    );
    assert.deepEqual(incident.assignedResponderIds, ["resp_1"]);

    const escalated = await service.triggerEscalation(
      { uid: "user_1" },
      { incidentId: incident.id, reason: "No acknowledgement after 60s" }
    );

    assert.equal(escalated.escalationLevel, 1);
    assert.equal(escalated.status, "NOTIFIED");
    assert.deepEqual(escalated.assignedResponderIds, ["resp_1", "resp_2"]);
    assert.ok(escalated.lastEscalatedAt);

    assert.equal(location.queries.length, 2);
    assert.equal(location.queries[1].radiusMeters, 5000);
    assert.deepEqual(location.queries[1].excludeUserIds, ["user_1", "resp_1"]);
    assert.equal(notifications.requests.length, 2);
    assert.equal(notifications.requests[1].escalationLevel, 1);

    const history = await service.getIncident(
      { uid: "user_1" },
      { incidentId: incident.id }
    );
    assert.ok(history.events.some((e) => e.type === "ESCALATED"));
  });

  it("Acknowledgement: transitions to ACKNOWLEDGED idempotently for assigned responder and blocks conflicting responder", async () => {
    const { service } = createTestHarness();

    const incident = await service.createIncident(
      { uid: "user_1" },
      { requestId: "req-ack-1", location: SAMPLE_LOCATION }
    );
    const escalated = await service.triggerEscalation(
      { uid: "user_1" },
      { incidentId: incident.id }
    );
    assert.deepEqual(escalated.assignedResponderIds, ["resp_1", "resp_2"]);

    const acked = await service.acknowledgeIncident(
      { uid: "resp_1" },
      { incidentId: incident.id }
    );
    assert.equal(acked.status, "ACKNOWLEDGED");
    assert.equal(acked.acknowledgedBy, "resp_1");
    assert.ok(acked.acknowledgedAt);

    // Repeating same acknowledgement is safe and idempotent.
    const repeated = await service.acknowledgeIncident(
      { uid: "resp_1" },
      { incidentId: incident.id }
    );
    assert.equal(repeated.status, "ACKNOWLEDGED");

    // Different responder cannot steal acknowledgement.
    await assert.rejects(
      () =>
        service.acknowledgeIncident(
          { uid: "resp_2" },
          { incidentId: incident.id }
        ),
      (err: unknown) =>
        err instanceof EmergencyServiceError &&
        err.code === "failed-precondition"
    );

    // Escalation is blocked once acknowledged.
    await assert.rejects(
      () =>
        service.triggerEscalation(
          { uid: "user_1" },
          { incidentId: incident.id }
        ),
      (err: unknown) =>
        err instanceof EmergencyServiceError &&
        err.code === "failed-precondition"
    );
  });

  it("Resolution: allows owner or assigned responder to resolve idempotently and rejects unauthorized callers", async () => {
    const { service } = createTestHarness();

    const incident = await service.createIncident(
      { uid: "user_1" },
      { requestId: "req-res-1", location: SAMPLE_LOCATION }
    );
    await service.acknowledgeIncident(
      { uid: "resp_1" },
      { incidentId: incident.id }
    );

    await assert.rejects(
      () =>
        service.resolveIncident(
          { uid: "user_2" },
          { incidentId: incident.id }
        ),
      (err: unknown) =>
        err instanceof EmergencyServiceError &&
        err.code === "permission-denied"
    );

    const resolved = await service.resolveIncident(
      { uid: "resp_1" },
      { incidentId: incident.id, resolutionNote: "User reached safe place" }
    );
    assert.equal(resolved.status, "RESOLVED");
    assert.equal(resolved.resolvedBy, "resp_1");
    assert.ok(resolved.resolvedAt);

    const repeated = await service.resolveIncident(
      { uid: "user_1" },
      { incidentId: incident.id }
    );
    assert.equal(repeated.status, "RESOLVED");
  });

  it("Closure: enforces RESOLVED -> CLOSED lifecycle, owner/operator authorization, and blocks post-closure mutations", async () => {
    const { service } = createTestHarness();

    const incident = await service.createIncident(
      { uid: "user_1" },
      { requestId: "req-close-1", location: SAMPLE_LOCATION }
    );

    // Cannot close before resolution.
    await assert.rejects(
      () =>
        service.closeIncident({ uid: "user_1" }, { incidentId: incident.id }),
      (err: unknown) =>
        err instanceof EmergencyServiceError &&
        err.code === "failed-precondition"
    );

    await service.acknowledgeIncident(
      { uid: "resp_1" },
      { incidentId: incident.id }
    );
    await service.resolveIncident(
      { uid: "resp_1" },
      { incidentId: incident.id }
    );

    // Responder cannot close an incident on behalf of the owner.
    await assert.rejects(
      () =>
        service.closeIncident({ uid: "resp_1" }, { incidentId: incident.id }),
      (err: unknown) =>
        err instanceof EmergencyServiceError &&
        err.code === "permission-denied"
    );

    const closed = await service.closeIncident(
      { uid: "user_1" },
      { incidentId: incident.id, closureReason: "Confirmed safe at home" }
    );
    assert.equal(closed.status, "CLOSED");
    assert.equal(closed.closedBy, "user_1");
    assert.equal(closed.closureReason, "Confirmed safe at home");
    assert.ok(closed.closedAt);

    // Cannot resolve or acknowledge after closure.
    await assert.rejects(
      () =>
        service.resolveIncident(
          { uid: "user_1" },
          { incidentId: incident.id }
        ),
      (err: unknown) =>
        err instanceof EmergencyServiceError &&
        err.code === "failed-precondition"
    );

    const history = await service.getIncident(
      { uid: "user_1" },
      { incidentId: incident.id }
    );
    assert.deepEqual(
      history.events.map((e) => e.type),
      [
        "CREATED",
        "NOTIFICATION_PENDING",
        "NOTIFIED",
        "ACKNOWLEDGED",
        "RESOLVED",
        "CLOSED",
      ]
    );
  });
});
