import {
  DocumentSnapshot,
  Firestore,
  Timestamp,
  Transaction,
} from "firebase-admin/firestore";

import {
  IncidentMutationTransaction,
  IncidentRepository,
} from "./ports.js";
import {
  EmergencyIncident,
  IncidentEvent,
  IncidentEventType,
  IncidentState,
  IncidentWithHistory,
  LocationData,
} from "./types.js";

const INCIDENTS_COLLECTION = "incidents";
const INCIDENT_EVENTS_SUBCOLLECTION = "incident_events";

export class FirestoreIncidentRepository implements IncidentRepository {
  constructor(private readonly db: Firestore) {}

  async runTransaction<T>(
    operation: (tx: IncidentMutationTransaction) => Promise<T>
  ): Promise<T> {
    return this.db.runTransaction(async (firestoreTx) => {
      const adapter = new FirestoreTransactionAdapter(this.db, firestoreTx);
      return operation(adapter);
    });
  }

  async getIncidentWithHistory(
    incidentId: string
  ): Promise<IncidentWithHistory | null> {
    const incidentRef = this.db.collection(INCIDENTS_COLLECTION).doc(incidentId);
    const incidentSnap = await incidentRef.get();
    if (!incidentSnap.exists) {
      return null;
    }

    const eventsSnap = await incidentRef
      .collection(INCIDENT_EVENTS_SUBCOLLECTION)
      .orderBy("createdAt", "asc")
      .get();

    return {
      incident: mapIncidentSnapshot(incidentSnap),
      events: eventsSnap.docs.map(mapEventSnapshot),
    };
  }
}

class FirestoreTransactionAdapter implements IncidentMutationTransaction {
  constructor(
    private readonly db: Firestore,
    private readonly tx: Transaction
  ) {}

  async getIncidentById(incidentId: string): Promise<EmergencyIncident | null> {
    const ref = this.db.collection(INCIDENTS_COLLECTION).doc(incidentId);
    const snap = await this.tx.get(ref);
    if (!snap.exists) {
      return null;
    }
    return mapIncidentSnapshot(snap);
  }

  async findIncidentByRequestId(
    userId: string,
    requestId: string
  ): Promise<EmergencyIncident | null> {
    const query = this.db
      .collection(INCIDENTS_COLLECTION)
      .where("userId", "==", userId)
      .where("requestId", "==", requestId)
      .limit(1);
    const snap = await this.tx.get(query);
    if (snap.empty) {
      return null;
    }
    return mapIncidentSnapshot(snap.docs[0]);
  }

  async getIncidentEvents(incidentId: string): Promise<IncidentEvent[]> {
    const query = this.db
      .collection(INCIDENTS_COLLECTION)
      .doc(incidentId)
      .collection(INCIDENT_EVENTS_SUBCOLLECTION)
      .orderBy("createdAt", "asc");
    const snap = await this.tx.get(query);
    return snap.docs.map(mapEventSnapshot);
  }

  async saveIncident(incident: EmergencyIncident): Promise<void> {
    const ref = this.db.collection(INCIDENTS_COLLECTION).doc(incident.id);
    this.tx.set(ref, serializeIncident(incident));
  }

  async appendEvent(event: IncidentEvent): Promise<void> {
    const ref = this.db
      .collection(INCIDENTS_COLLECTION)
      .doc(event.incidentId)
      .collection(INCIDENT_EVENTS_SUBCOLLECTION)
      .doc(event.id);
    this.tx.set(ref, serializeEvent(event));
  }
}

function serializeIncident(
  incident: EmergencyIncident
): Record<string, unknown> {
  return {
    userId: incident.userId,
    requestId: incident.requestId,
    status: incident.status,
    location: {
      latitude: incident.location.latitude,
      longitude: incident.location.longitude,
      capturedAt: toFirestoreTimestamp(incident.location.capturedAt),
      ...(incident.location.accuracyMeters !== undefined
        ? { accuracyMeters: incident.location.accuracyMeters }
        : {}),
    },
    assignedResponderIds: incident.assignedResponderIds,
    notifiedRecipientIds: incident.notifiedRecipientIds,
    escalationLevel: incident.escalationLevel,
    createdAt: toFirestoreTimestamp(incident.createdAt),
    updatedAt: toFirestoreTimestamp(incident.updatedAt),
    ...(incident.lastEscalatedAt
      ? { lastEscalatedAt: toFirestoreTimestamp(incident.lastEscalatedAt) }
      : {}),
    ...(incident.acknowledgedBy !== undefined
      ? { acknowledgedBy: incident.acknowledgedBy }
      : {}),
    ...(incident.acknowledgedAt
      ? { acknowledgedAt: toFirestoreTimestamp(incident.acknowledgedAt) }
      : {}),
    ...(incident.resolvedBy !== undefined
      ? { resolvedBy: incident.resolvedBy }
      : {}),
    ...(incident.resolvedAt
      ? { resolvedAt: toFirestoreTimestamp(incident.resolvedAt) }
      : {}),
    ...(incident.closedBy !== undefined ? { closedBy: incident.closedBy } : {}),
    ...(incident.closedAt
      ? { closedAt: toFirestoreTimestamp(incident.closedAt) }
      : {}),
    ...(incident.closureReason !== undefined
      ? { closureReason: incident.closureReason }
      : {}),
  };
}

function serializeEvent(event: IncidentEvent): Record<string, unknown> {
  return {
    incidentId: event.incidentId,
    type: event.type,
    actorUserId: event.actorUserId,
    createdAt: toFirestoreTimestamp(event.createdAt),
    ...(event.metadata ? { metadata: event.metadata } : {}),
  };
}

function mapIncidentSnapshot(snap: DocumentSnapshot): EmergencyIncident {
  const data = snap.data() ?? {};
  const rawLocation = (data.location ?? {}) as Record<string, unknown>;
  const location: LocationData = {
    latitude: Number(rawLocation.latitude),
    longitude: Number(rawLocation.longitude),
    capturedAt: toIsoString(rawLocation.capturedAt),
    ...(rawLocation.accuracyMeters != null
      ? { accuracyMeters: Number(rawLocation.accuracyMeters) }
      : {}),
  };

  return {
    id: snap.id,
    userId: String(data.userId),
    requestId: String(data.requestId),
    status: String(data.status) as IncidentState,
    location,
    assignedResponderIds: Array.isArray(data.assignedResponderIds)
      ? data.assignedResponderIds.map(String)
      : [],
    notifiedRecipientIds: Array.isArray(data.notifiedRecipientIds)
      ? data.notifiedRecipientIds.map(String)
      : [],
    escalationLevel:
      typeof data.escalationLevel === "number" ? data.escalationLevel : 0,
    createdAt: toIsoString(data.createdAt),
    updatedAt: toIsoString(data.updatedAt ?? data.createdAt),
    ...(data.lastEscalatedAt != null
      ? { lastEscalatedAt: toIsoString(data.lastEscalatedAt) }
      : {}),
    ...(data.acknowledgedBy != null
      ? { acknowledgedBy: String(data.acknowledgedBy) }
      : {}),
    ...(data.acknowledgedAt != null
      ? { acknowledgedAt: toIsoString(data.acknowledgedAt) }
      : {}),
    ...(data.resolvedBy != null ? { resolvedBy: String(data.resolvedBy) } : {}),
    ...(data.resolvedAt != null
      ? { resolvedAt: toIsoString(data.resolvedAt) }
      : {}),
    ...(data.closedBy != null ? { closedBy: String(data.closedBy) } : {}),
    ...(data.closedAt != null ? { closedAt: toIsoString(data.closedAt) } : {}),
    ...(data.closureReason != null
      ? { closureReason: String(data.closureReason) }
      : {}),
  };
}

function mapEventSnapshot(snap: DocumentSnapshot): IncidentEvent {
  const data = snap.data() ?? {};
  return {
    id: snap.id,
    incidentId: String(data.incidentId ?? snap.ref.parent.parent?.id ?? ""),
    type: String(data.type) as IncidentEventType,
    actorUserId: String(data.actorUserId),
    createdAt: toIsoString(data.createdAt),
    ...(data.metadata && typeof data.metadata === "object"
      ? { metadata: data.metadata as Record<string, unknown> }
      : {}),
  };
}

function toFirestoreTimestamp(isoString: string): Timestamp {
  return Timestamp.fromDate(new Date(isoString));
}

function toIsoString(value: unknown): string {
  if (value instanceof Timestamp) {
    return value.toDate().toISOString();
  }
  if (typeof value === "string") {
    return value;
  }
  if (value instanceof Date) {
    return value.toISOString();
  }
  return new Date(0).toISOString();
}
