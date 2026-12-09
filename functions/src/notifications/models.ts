import type { Timestamp } from "firebase-admin/firestore";

export type NotificationStatus = "PENDING" | "SENT" | "DELIVERED" | "FAILED";
export type NotificationRecipientRole = "trusted_contact" | "responder";
export type DevicePlatform = "android" | "ios";
export interface NotificationPreferences {
  trustedContactAlertsEnabled?: boolean;
  responderAlertsEnabled?: boolean;
  escalationAlertsEnabled?: boolean;
}

export interface DeviceToken {
  token: string;
  tokenHash: string;
  platform: DevicePlatform;
}

export interface AuthorizedNotificationRecipient {
  userId: string;
  roles: NotificationRecipientRole[];
  tokens: DeviceToken[];
}

export interface NotificationRecord {
  id: string;
  incidentId: string;
  recipientId: string;
  type: "incident_alert";
  status: NotificationStatus;
  recipientRoles: NotificationRecipientRole[];
  createdAt: Timestamp;
  sentAt?: Timestamp;
  deliveredAt?: Timestamp;
  failedAt?: Timestamp;
  updatedAt?: Timestamp;
  attemptId?: string;
  leaseUntilMs?: number;
  retryable?: boolean;
  fcmMessageId?: string;
  errorCode?: string;
  responderAcknowledgedBy?: string;
  responderAcknowledgedAt?: Timestamp;
}

export interface NotificationRequestData {
  notificationId: string;
  incidentId: string;
  screen: "incident";
  kind: "safety_incident";
}

export interface FcmSendResult {
  successCount: number;
  invalidTokenHashes: string[];
  messageId?: string;
  retryableFailure: boolean;
  errorCode?: string;
}

