import type { DocumentSnapshot } from "firebase-admin/firestore";
import { iso } from "../data";

export type IncidentStatus = "ACTIVE" | "NOTIFICATION_PENDING" | "NOTIFIED" | "ACKNOWLEDGED" | "RESOLVED" | "CLOSED";

export const dispatchable = (status: unknown) =>
  status === "ACTIVE" || status === "NOTIFICATION_PENDING" || status === "NOTIFIED";

export function publicIncident(record: DocumentSnapshot) {
  const fields = record.data()!;
  return {
    id: record.id, userId: fields.userId, type: fields.type, status: fields.status,
    reporterName: fields.reporterName ?? "", reporterPhone: fields.reporterPhone ?? "",
    userContext: fields.userContext ?? "",
    location: fields.location ?? null, locationAccuracy: fields.locationAccuracy ?? null,
    locationSharingStatus: fields.locationSharingStatus,
    notificationStatus: fields.notificationStatus, contactCount: fields.contactCount,
    responderCount: fields.responderCount, contactsReached: fields.contactsReached ?? 0,
    respondersReached: fields.respondersReached ?? 0, sentCount: fields.sentCount ?? 0,
    deliveredCount: fields.deliveredCount ?? 0, failedCount: fields.failedCount ?? 0,
    responderAcknowledgementStatus: fields.responderAcknowledgementStatus,
    acknowledgedBy: fields.acknowledgedBy ?? null, createdAt: iso(fields.createdAt),
    updatedAt: iso(fields.updatedAt), resolvedAt: iso(fields.resolvedAt), closedAt: iso(fields.closedAt),
  };
}
