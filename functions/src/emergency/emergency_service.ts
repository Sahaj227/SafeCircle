import {
  AuthenticatedCaller,
  Clock,
  IdGenerator,
  IdentityServicePort,
  IncidentRepository,
  LocationServicePort,
  NotificationDispatchResult,
  NotificationServicePort,
} from "./ports.js";
import {
  assertValidIncidentTransition,
  isIncidentEscalatable,
} from "./state_machine.js";
import {
  AcknowledgeIncidentInput,
  CallerAuthContext,
  CloseIncidentInput,
  ConfirmNotificationDeliveryInput,
  CreateIncidentInput,
  DEFAULT_EMERGENCY_SERVICE_CONFIG,
  EmergencyIncident,
  EmergencyServiceConfig,
  EmergencyServiceError,
  GetIncidentInput,
  IncidentEvent,
  IncidentEventType,
  IncidentWithHistory,
  LocationData,
  ResolveIncidentInput,
  TriggerEscalationInput,
} from "./types.js";

export interface EmergencyServiceDependencies {
  identityService: IdentityServicePort;
  locationService: LocationServicePort;
  notificationService: NotificationServicePort;
  incidentRepository: IncidentRepository;
  clock?: Clock;
  idGenerator?: IdGenerator;
  config?: Partial<EmergencyServiceConfig>;
}

class SystemClock implements Clock {
  nowIso(): string {
    return new Date().toISOString();
  }
}

class RandomIdGenerator implements IdGenerator {
  nextId(prefix = "id"): string {
    const suffix = crypto.randomUUID();
    return `${prefix}_${suffix}`;
  }
}

export class EmergencyService {
  private readonly identity: IdentityServicePort;
  private readonly location: LocationServicePort;
  private readonly notifications: NotificationServicePort;
  private readonly repository: IncidentRepository;
  private readonly clock: Clock;
  private readonly ids: IdGenerator;
  private readonly config: EmergencyServiceConfig;

  constructor(deps: EmergencyServiceDependencies) {
    this.identity = deps.identityService;
    this.location = deps.locationService;
    this.notifications = deps.notificationService;
    this.repository = deps.incidentRepository;
    this.clock = deps.clock ?? new SystemClock();
    this.ids = deps.idGenerator ?? new RandomIdGenerator();
    this.config = {
      ...DEFAULT_EMERGENCY_SERVICE_CONFIG,
      ...deps.config,
    };
  }

  /**
   * Creates an SOS incident (idempotent per caller + requestId), discovers
   * nearby eligible responders via Location, requests notification delivery,
   * and only transitions to `NOTIFIED` once delivery is confirmed.
   */
  async createIncident(
    authContext: CallerAuthContext,
    input: CreateIncidentInput
  ): Promise<EmergencyIncident> {
    const caller = await this.requireActiveCaller(authContext);
    const requestId = normalizeNonEmptyString(input.requestId, "requestId");
    const location = validateLocation(input.location);
    const radiusMeters = validatePositiveNumber(
      input.searchRadiusMeters ?? this.config.defaultSearchRadiusMeters,
      "searchRadiusMeters"
    );

    const creationResult = await this.repository.runTransaction(async (tx) => {
      const existing = await tx.findIncidentByRequestId(
        caller.userId,
        requestId
      );
      if (existing) {
        return { incident: existing, isDuplicate: true as const };
      }

      const now = this.clock.nowIso();
      const incidentId = this.ids.nextId("inc");
      const createdIncident: EmergencyIncident = {
        id: incidentId,
        userId: caller.userId,
        requestId,
        status: "ACTIVE",
        location,
        assignedResponderIds: [],
        notifiedRecipientIds: [],
        escalationLevel: 0,
        createdAt: now,
        updatedAt: now,
      };

      await tx.saveIncident(createdIncident);
      await tx.appendEvent(
        this.buildEvent({
          incidentId,
          type: "CREATED",
          actorUserId: caller.userId,
          createdAt: now,
          metadata: { requestId },
        })
      );

      return { incident: createdIncident, isDuplicate: false as const };
    });

    if (creationResult.isDuplicate) {
      return creationResult.incident;
    }

    const nearbyResponders =
      await this.location.findNearbyEligibleResponders({
        origin: location,
        radiusMeters,
        excludeUserIds: [caller.userId],
        limit: this.config.maxRespondersPerDispatch,
      });

    const emergencyContactIds = await this.identity.getEmergencyContactIds(
      caller.userId
    );

    const responderIds = deduplicateIds(
      nearbyResponders.map((r) => r.userId),
      [caller.userId]
    );
    const recipientIds = deduplicateIds(
      [...responderIds, ...emergencyContactIds],
      [caller.userId]
    );

    const pendingTransition = await this.repository.runTransaction(
      async (tx) => {
        const current = await tx.getIncidentById(creationResult.incident.id);
        if (!current) {
          throw new EmergencyServiceError("not-found", "Incident not found.");
        }
        if (current.status !== "ACTIVE") {
          return { incident: current, eventId: null };
        }

        const now = this.clock.nowIso();
        const eventId = this.ids.nextId("evt");
        const updated: EmergencyIncident = {
          ...current,
          status: "NOTIFICATION_PENDING",
          assignedResponderIds: responderIds,
          updatedAt: now,
        };

        await tx.saveIncident(updated);
        await tx.appendEvent({
          id: eventId,
          incidentId: current.id,
          type: "NOTIFICATION_PENDING",
          actorUserId: caller.userId,
          createdAt: now,
          metadata: {
            assignedResponderIds: responderIds,
            recipientCount: recipientIds.length,
            searchRadiusMeters: radiusMeters,
          },
        });

        return { incident: updated, eventId };
      }
    );

    if (!pendingTransition.eventId || recipientIds.length === 0) {
      return pendingTransition.incident;
    }

    return this.dispatchAndApplyNotificationOutcome({
      incidentId: pendingTransition.incident.id,
      transitionEventId: pendingTransition.eventId,
      actorUserId: caller.userId,
      recipientIds,
      escalationLevel: 0,
      location,
      localeHint: input.localeHint,
    });
  }

  /**
   * Retrieves an incident and its chronological event history for authorized callers.
   */
  async getIncident(
    authContext: CallerAuthContext,
    input: GetIncidentInput
  ): Promise<IncidentWithHistory> {
    const caller = await this.requireActiveCaller(authContext);
    const incidentId = normalizeNonEmptyString(input.incidentId, "incidentId");

    const record = await this.repository.getIncidentWithHistory(incidentId);
    if (!record) {
      throw new EmergencyServiceError("not-found", "Incident not found.");
    }

    if (!this.canReadIncident(caller, record.incident)) {
      throw new EmergencyServiceError(
        "permission-denied",
        "Caller is not authorized to access this incident."
      );
    }

    return record;
  }

  /**
   * Confirms asynchronous notification delivery reported by the Notification module.
   * Advances `NOTIFICATION_PENDING` -> `NOTIFIED` only when recipients were reached.
   */
  async confirmNotificationDelivery(
    authContext: CallerAuthContext,
    input: ConfirmNotificationDeliveryInput
  ): Promise<EmergencyIncident> {
    const caller = await this.requireActiveCaller(authContext);
    const incidentId = normalizeNonEmptyString(input.incidentId, "incidentId");
    const transitionEventId = normalizeNonEmptyString(
      input.transitionEventId,
      "transitionEventId"
    );
    const deliveredRecipientIds = deduplicateIds(input.deliveredRecipientIds);

    if (deliveredRecipientIds.length === 0) {
      throw new EmergencyServiceError(
        "invalid-argument",
        "deliveredRecipientIds must contain at least one recipient."
      );
    }

    return this.repository.runTransaction(async (tx) => {
      const current = await tx.getIncidentById(incidentId);
      if (!current) {
        throw new EmergencyServiceError("not-found", "Incident not found.");
      }
      if (!this.canConfirmDelivery(caller, current)) {
        throw new EmergencyServiceError(
          "permission-denied",
          "Caller is not authorized to confirm notification delivery."
        );
      }

      if (
        current.status === "ACKNOWLEDGED" ||
        current.status === "RESOLVED" ||
        current.status === "CLOSED"
      ) {
        return current;
      }

      const mergedNotified = deduplicateIds([
        ...current.notifiedRecipientIds,
        ...deliveredRecipientIds,
      ]);

      if (current.status === "NOTIFIED") {
        const hasNewRecipients =
          mergedNotified.length > current.notifiedRecipientIds.length;
        if (!hasNewRecipients) {
          return current;
        }
      } else {
        assertValidIncidentTransition(current.status, "NOTIFIED");
      }

      const now = this.clock.nowIso();
      const updated: EmergencyIncident = {
        ...current,
        status: "NOTIFIED",
        notifiedRecipientIds: mergedNotified,
        updatedAt: now,
      };

      await tx.saveIncident(updated);
      await tx.appendEvent(
        this.buildEvent({
          incidentId,
          type: "NOTIFIED",
          actorUserId: caller.userId,
          createdAt: now,
          metadata: {
            transitionEventId,
            deliveredRecipientIds,
          },
        })
      );

      return updated;
    });
  }

  /**
   * Escalates an unacknowledged incident, expanding responder discovery radius
   * and requesting urgent notifications without fabricating delivery status.
   */
  async triggerEscalation(
    authContext: CallerAuthContext,
    input: TriggerEscalationInput
  ): Promise<EmergencyIncident> {
    const caller = await this.requireActiveCaller(authContext);
    const incidentId = normalizeNonEmptyString(input.incidentId, "incidentId");

    const snapshot = await this.repository.getIncidentWithHistory(incidentId);
    if (!snapshot) {
      throw new EmergencyServiceError("not-found", "Incident not found.");
    }

    const initialIncident = snapshot.incident;
    if (!this.canManageIncident(caller, initialIncident)) {
      throw new EmergencyServiceError(
        "permission-denied",
        "Caller is not authorized to escalate this incident."
      );
    }

    if (!isIncidentEscalatable(initialIncident.status)) {
      throw new EmergencyServiceError(
        "failed-precondition",
        `Cannot escalate incident in state ${initialIncident.status}.`
      );
    }

    if (initialIncident.escalationLevel >= this.config.maxEscalationLevel) {
      throw new EmergencyServiceError(
        "failed-precondition",
        "Maximum escalation level reached."
      );
    }

    const nextEscalationLevel = initialIncident.escalationLevel + 1;
    const expandedRadiusMeters = validatePositiveNumber(
      input.expandedRadiusMeters ??
        this.config.defaultSearchRadiusMeters +
          nextEscalationLevel * this.config.escalationRadiusStepMeters,
      "expandedRadiusMeters"
    );

    const additionalResponders =
      await this.location.findNearbyEligibleResponders({
        origin: initialIncident.location,
        radiusMeters: expandedRadiusMeters,
        excludeUserIds: [
          initialIncident.userId,
          ...initialIncident.assignedResponderIds,
        ],
        limit: this.config.maxRespondersPerDispatch,
      });

    const emergencyContactIds = await this.identity.getEmergencyContactIds(
      initialIncident.userId
    );

    const escalationCommit = await this.repository.runTransaction(
      async (tx) => {
        const current = await tx.getIncidentById(incidentId);
        if (!current) {
          throw new EmergencyServiceError("not-found", "Incident not found.");
        }
        if (!isIncidentEscalatable(current.status)) {
          throw new EmergencyServiceError(
            "failed-precondition",
            `Cannot escalate incident in state ${current.status}.`
          );
        }
        if (current.escalationLevel >= this.config.maxEscalationLevel) {
          throw new EmergencyServiceError(
            "failed-precondition",
            "Maximum escalation level reached."
          );
        }

        const level = current.escalationLevel + 1;
        const mergedResponders = deduplicateIds(
          [
            ...current.assignedResponderIds,
            ...additionalResponders.map((r) => r.userId),
          ],
          [current.userId]
        );

        const nextStatus =
          current.status === "ACTIVE" ? "NOTIFICATION_PENDING" : current.status;
        const now = this.clock.nowIso();
        const escalationEventId = this.ids.nextId("evt");

        const updated: EmergencyIncident = {
          ...current,
          status: nextStatus,
          assignedResponderIds: mergedResponders,
          escalationLevel: level,
          lastEscalatedAt: now,
          updatedAt: now,
        };

        await tx.saveIncident(updated);
        await tx.appendEvent({
          id: escalationEventId,
          incidentId: current.id,
          type: "ESCALATED",
          actorUserId: caller.userId,
          createdAt: now,
          metadata: {
            escalationLevel: level,
            expandedRadiusMeters,
            reason: input.reason ?? "No responder acknowledgement received",
            newlyAssignedResponderIds: additionalResponders.map(
              (r) => r.userId
            ),
          },
        });

        const recipients = deduplicateIds(
          [...mergedResponders, ...emergencyContactIds],
          [current.userId]
        );

        return {
          incident: updated,
          escalationEventId,
          recipients,
          level,
        };
      }
    );

    if (escalationCommit.recipients.length === 0) {
      return escalationCommit.incident;
    }

    return this.dispatchAndApplyNotificationOutcome({
      incidentId: escalationCommit.incident.id,
      transitionEventId: escalationCommit.escalationEventId,
      actorUserId: caller.userId,
      recipientIds: escalationCommit.recipients,
      escalationLevel: escalationCommit.level,
      location: escalationCommit.incident.location,
      localeHint: input.localeHint,
    });
  }

  /**
   * Records acknowledgement by an assigned, verified responder.
   * Safe to repeat by the same acknowledging responder.
   */
  async acknowledgeIncident(
    authContext: CallerAuthContext,
    input: AcknowledgeIncidentInput
  ): Promise<EmergencyIncident> {
    const caller = await this.requireActiveCaller(authContext);
    const incidentId = normalizeNonEmptyString(input.incidentId, "incidentId");

    if (!caller.isVerifiedResponder) {
      throw new EmergencyServiceError(
        "permission-denied",
        "Only verified responders may acknowledge an incident."
      );
    }

    const eligibility = await this.identity.verifyResponderEligibility(
      caller.userId
    );
    if (!eligibility.eligible) {
      throw new EmergencyServiceError(
        "permission-denied",
        eligibility.reason ?? "Responder is not eligible to acknowledge."
      );
    }

    return this.repository.runTransaction(async (tx) => {
      const current = await tx.getIncidentById(incidentId);
      if (!current) {
        throw new EmergencyServiceError("not-found", "Incident not found.");
      }

      if (!current.assignedResponderIds.includes(caller.userId)) {
        throw new EmergencyServiceError(
          "permission-denied",
          "Responder is not assigned to this incident."
        );
      }

      if (current.status === "ACKNOWLEDGED") {
        if (current.acknowledgedBy === caller.userId) {
          return current;
        }
        throw new EmergencyServiceError(
          "failed-precondition",
          "Incident has already been acknowledged by another responder."
        );
      }

      assertValidIncidentTransition(current.status, "ACKNOWLEDGED");

      const now = this.clock.nowIso();
      const updated: EmergencyIncident = {
        ...current,
        status: "ACKNOWLEDGED",
        acknowledgedBy: caller.userId,
        acknowledgedAt: now,
        updatedAt: now,
      };

      await tx.saveIncident(updated);
      await tx.appendEvent(
        this.buildEvent({
          incidentId,
          type: "ACKNOWLEDGED",
          actorUserId: caller.userId,
          createdAt: now,
        })
      );

      return updated;
    });
  }

  /**
   * Resolves an active or acknowledged incident.
   * Permitted for the incident owner, an assigned responder, or a safety operator.
   */
  async resolveIncident(
    authContext: CallerAuthContext,
    input: ResolveIncidentInput
  ): Promise<EmergencyIncident> {
    const caller = await this.requireActiveCaller(authContext);
    const incidentId = normalizeNonEmptyString(input.incidentId, "incidentId");

    return this.repository.runTransaction(async (tx) => {
      const current = await tx.getIncidentById(incidentId);
      if (!current) {
        throw new EmergencyServiceError("not-found", "Incident not found.");
      }

      if (!this.canResolveIncident(caller, current)) {
        throw new EmergencyServiceError(
          "permission-denied",
          "Caller is not authorized to resolve this incident."
        );
      }

      if (current.status === "RESOLVED") {
        return current;
      }

      assertValidIncidentTransition(current.status, "RESOLVED");

      const now = this.clock.nowIso();
      const updated: EmergencyIncident = {
        ...current,
        status: "RESOLVED",
        resolvedBy: caller.userId,
        resolvedAt: now,
        updatedAt: now,
      };

      await tx.saveIncident(updated);
      await tx.appendEvent(
        this.buildEvent({
          incidentId,
          type: "RESOLVED",
          actorUserId: caller.userId,
          createdAt: now,
          metadata: input.resolutionNote
            ? { resolutionNote: input.resolutionNote }
            : undefined,
        })
      );

      return updated;
    });
  }

  /**
   * Formally closes a resolved incident.
   * Restricted to the incident owner or an authorized safety operator.
   */
  async closeIncident(
    authContext: CallerAuthContext,
    input: CloseIncidentInput
  ): Promise<EmergencyIncident> {
    const caller = await this.requireActiveCaller(authContext);
    const incidentId = normalizeNonEmptyString(input.incidentId, "incidentId");

    return this.repository.runTransaction(async (tx) => {
      const current = await tx.getIncidentById(incidentId);
      if (!current) {
        throw new EmergencyServiceError("not-found", "Incident not found.");
      }

      if (!this.canManageIncident(caller, current)) {
        throw new EmergencyServiceError(
          "permission-denied",
          "Only the incident owner or an authorized safety operator may close this incident."
        );
      }

      if (current.status === "CLOSED") {
        return current;
      }

      assertValidIncidentTransition(current.status, "CLOSED");

      const now = this.clock.nowIso();
      const updated: EmergencyIncident = {
        ...current,
        status: "CLOSED",
        closedBy: caller.userId,
        closedAt: now,
        closureReason: input.closureReason,
        updatedAt: now,
      };

      await tx.saveIncident(updated);
      await tx.appendEvent(
        this.buildEvent({
          incidentId,
          type: "CLOSED",
          actorUserId: caller.userId,
          createdAt: now,
          metadata: input.closureReason
            ? { closureReason: input.closureReason }
            : undefined,
        })
      );

      return updated;
    });
  }

  private async dispatchAndApplyNotificationOutcome(params: {
    incidentId: string;
    transitionEventId: string;
    actorUserId: string;
    recipientIds: string[];
    escalationLevel: number;
    location: LocationData;
    localeHint?: string;
  }): Promise<EmergencyIncident> {
    let dispatchResult: NotificationDispatchResult;
    try {
      dispatchResult = await this.notifications.sendEmergencyNotifications({
        incidentId: params.incidentId,
        transitionEventId: params.transitionEventId,
        recipientIds: params.recipientIds,
        escalationLevel: params.escalationLevel,
        location: params.location,
        localeHint: params.localeHint,
      });
    } catch (error) {
      const message =
        error instanceof Error ? error.message : "Notification dispatch error";
      return this.recordNotificationFailure(
        params.incidentId,
        params.actorUserId,
        params.transitionEventId,
        message
      );
    }

    if (
      dispatchResult.status === "DELIVERED" &&
      dispatchResult.deliveredRecipientIds.length > 0
    ) {
      return this.repository.runTransaction(async (tx) => {
        const current = await tx.getIncidentById(params.incidentId);
        if (!current) {
          throw new EmergencyServiceError("not-found", "Incident not found.");
        }

        if (
          current.status === "ACKNOWLEDGED" ||
          current.status === "RESOLVED" ||
          current.status === "CLOSED"
        ) {
          return current;
        }

        if (current.status === "NOTIFICATION_PENDING") {
          assertValidIncidentTransition(current.status, "NOTIFIED");
        }

        const now = this.clock.nowIso();
        const mergedNotified = deduplicateIds([
          ...current.notifiedRecipientIds,
          ...dispatchResult.deliveredRecipientIds,
        ]);

        const updated: EmergencyIncident = {
          ...current,
          status: "NOTIFIED",
          notifiedRecipientIds: mergedNotified,
          updatedAt: now,
        };

        await tx.saveIncident(updated);
        await tx.appendEvent(
          this.buildEvent({
            incidentId: current.id,
            type: "NOTIFIED",
            actorUserId: params.actorUserId,
            createdAt: now,
            metadata: {
              transitionEventId: params.transitionEventId,
              deliveredRecipientIds: dispatchResult.deliveredRecipientIds,
              failedRecipientIds: dispatchResult.failedRecipientIds,
            },
          })
        );

        return updated;
      });
    }

    if (dispatchResult.status === "FAILED") {
      return this.recordNotificationFailure(
        params.incidentId,
        params.actorUserId,
        params.transitionEventId,
        dispatchResult.failureReason ?? "All notification deliveries failed"
      );
    }

    // Status remains NOTIFICATION_PENDING (or current state) until confirmed.
    const latest = await this.repository.getIncidentWithHistory(
      params.incidentId
    );
    if (!latest) {
      throw new EmergencyServiceError("not-found", "Incident not found.");
    }
    return latest.incident;
  }

  private async recordNotificationFailure(
    incidentId: string,
    actorUserId: string,
    transitionEventId: string,
    reason: string
  ): Promise<EmergencyIncident> {
    return this.repository.runTransaction(async (tx) => {
      const current = await tx.getIncidentById(incidentId);
      if (!current) {
        throw new EmergencyServiceError("not-found", "Incident not found.");
      }
      const now = this.clock.nowIso();
      await tx.appendEvent(
        this.buildEvent({
          incidentId,
          type: "NOTIFICATION_DELIVERY_FAILED",
          actorUserId,
          createdAt: now,
          metadata: { transitionEventId, reason },
        })
      );
      return current;
    });
  }

  private async requireActiveCaller(
    authContext: CallerAuthContext
  ): Promise<AuthenticatedCaller> {
    if (!authContext.uid || authContext.uid.trim().length === 0) {
      throw new EmergencyServiceError(
        "unauthenticated",
        "Authentication is required."
      );
    }

    const caller = await this.identity.authenticateCaller(authContext);
    if (!caller.isActive) {
      throw new EmergencyServiceError(
        "permission-denied",
        "Caller account is inactive."
      );
    }
    return caller;
  }

  private canReadIncident(
    caller: AuthenticatedCaller,
    incident: EmergencyIncident
  ): boolean {
    return (
      caller.userId === incident.userId ||
      incident.assignedResponderIds.includes(caller.userId) ||
      incident.notifiedRecipientIds.includes(caller.userId) ||
      caller.isSafetyOperator === true
    );
  }

  private canConfirmDelivery(
    caller: AuthenticatedCaller,
    incident: EmergencyIncident
  ): boolean {
    return (
      caller.userId === incident.userId || caller.isSafetyOperator === true
    );
  }

  private canManageIncident(
    caller: AuthenticatedCaller,
    incident: EmergencyIncident
  ): boolean {
    return (
      caller.userId === incident.userId || caller.isSafetyOperator === true
    );
  }

  private canResolveIncident(
    caller: AuthenticatedCaller,
    incident: EmergencyIncident
  ): boolean {
    return (
      caller.userId === incident.userId ||
      incident.assignedResponderIds.includes(caller.userId) ||
      caller.isSafetyOperator === true
    );
  }

  private buildEvent(params: {
    incidentId: string;
    type: IncidentEventType;
    actorUserId: string;
    createdAt: string;
    metadata?: Record<string, unknown>;
  }): IncidentEvent {
    return {
      id: this.ids.nextId("evt"),
      incidentId: params.incidentId,
      type: params.type,
      actorUserId: params.actorUserId,
      createdAt: params.createdAt,
      ...(params.metadata ? { metadata: params.metadata } : {}),
    };
  }
}

function normalizeNonEmptyString(value: string, fieldName: string): string {
  if (typeof value !== "string" || value.trim().length === 0) {
    throw new EmergencyServiceError(
      "invalid-argument",
      `${fieldName} must be a non-empty string.`
    );
  }
  return value.trim();
}

function validatePositiveNumber(value: number, fieldName: string): number {
  if (typeof value !== "number" || !Number.isFinite(value) || value <= 0) {
    throw new EmergencyServiceError(
      "invalid-argument",
      `${fieldName} must be a positive finite number.`
    );
  }
  return value;
}

function validateLocation(location: LocationData): LocationData {
  if (!location || typeof location !== "object") {
    throw new EmergencyServiceError(
      "invalid-argument",
      "location must be provided."
    );
  }
  const { latitude, longitude, capturedAt, accuracyMeters } = location;

  if (
    typeof latitude !== "number" ||
    !Number.isFinite(latitude) ||
    latitude < -90 ||
    latitude > 90
  ) {
    throw new EmergencyServiceError(
      "invalid-argument",
      "location.latitude must be between -90 and 90."
    );
  }

  if (
    typeof longitude !== "number" ||
    !Number.isFinite(longitude) ||
    longitude < -180 ||
    longitude > 180
  ) {
    throw new EmergencyServiceError(
      "invalid-argument",
      "location.longitude must be between -180 and 180."
    );
  }

  if (
    typeof capturedAt !== "string" ||
    Number.isNaN(Date.parse(capturedAt))
  ) {
    throw new EmergencyServiceError(
      "invalid-argument",
      "location.capturedAt must be a valid ISO 8601 date string."
    );
  }

  if (
    accuracyMeters !== undefined &&
    (typeof accuracyMeters !== "number" ||
      !Number.isFinite(accuracyMeters) ||
      accuracyMeters < 0)
  ) {
    throw new EmergencyServiceError(
      "invalid-argument",
      "location.accuracyMeters must be a non-negative finite number."
    );
  }

  return {
    latitude,
    longitude,
    capturedAt,
    ...(accuracyMeters !== undefined ? { accuracyMeters } : {}),
  };
}

function deduplicateIds(
  ids: readonly string[],
  exclude: readonly string[] = []
): string[] {
  const excluded = new Set(exclude);
  const seen = new Set<string>();
  const result: string[] = [];
  for (const raw of ids) {
    if (typeof raw !== "string") continue;
    const trimmed = raw.trim();
    if (!trimmed || excluded.has(trimmed) || seen.has(trimmed)) continue;
    seen.add(trimmed);
    result.push(trimmed);
  }
  return result;
}
