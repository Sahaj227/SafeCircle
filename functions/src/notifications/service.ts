import { randomUUID } from "node:crypto";
import type { Message } from "firebase-admin/messaging";
import type { FcmSendResult, NotificationRequestData } from "./models.js";
import { notificationDocumentId, type NotificationRepository } from "./repository.js";

export interface NotificationMessaging {
  sendToTokens(tokens: string[], message: Omit<Message, "token" | "tokens" | "topic" | "condition">): Promise<FcmSendResult>;
}

export interface DispatchResult {
  sent: number;
  failed: number;
  skipped: number;
  retryableFailures: number;
}

export class NotificationService {
  private readonly repository: NotificationRepository;
  private readonly messaging: NotificationMessaging;
  private readonly now: () => number;
  private readonly newAttemptId: () => string;

  constructor(
    repository: NotificationRepository,
    messaging: NotificationMessaging,
    now: () => number = Date.now,
    newAttemptId: () => string = randomUUID,
  ) {
    this.repository = repository;
    this.messaging = messaging;
    this.now = now;
    this.newAttemptId = newAttemptId;
  }

  async dispatchIncidentCreated(incidentId: string, escalation = false): Promise<DispatchResult> {
    const recipients = await this.repository.resolveIncidentRecipients(incidentId, escalation);
    return this.dispatchToRecipients(incidentId, recipients);
  }

  async dispatchNewResponders(incidentId: string, responderIds: string[]): Promise<DispatchResult> {
    const recipients = await this.repository.resolveNewResponderRecipients(incidentId, responderIds);
    return this.dispatchToRecipients(incidentId, recipients);
  }

  private async dispatchToRecipients(incidentId: string, recipients: Awaited<ReturnType<NotificationRepository["resolveIncidentRecipients"]>>): Promise<DispatchResult> {
    const aggregate: DispatchResult = { sent: 0, failed: 0, skipped: 0, retryableFailures: 0 };
    for (const recipient of recipients) {
      const notificationId = notificationDocumentId(incidentId, recipient.userId);
      const attemptId = this.newAttemptId();
      const claim = await this.repository.claim(
        notificationId,
        incidentId,
        recipient.userId,
        recipient.roles,
        attemptId,
        this.now(),
      );
      if (claim !== "claimed") {
        aggregate.skipped += 1;
        if (claim === "in_progress") aggregate.retryableFailures += 1;
        continue;
      }
      if (recipient.tokens.length === 0) {
        await this.repository.markFailed(notificationId, attemptId, "no_registered_device", false);
        aggregate.failed += 1;
        continue;
      }

      const data: NotificationRequestData = {
        notificationId,
        incidentId,
        screen: "incident",
        kind: "safety_incident",
      };
      const responder = recipient.roles.includes("responder");
      try {
        const result = await this.messaging.sendToTokens(
          recipient.tokens.map((token) => token.token),
          createPrivacyConsciousMessage(data, responder),
        );
        await Promise.all(result.invalidTokenHashes.map((hash) => this.repository.removeInvalidToken(recipient.userId, hash)));
        if (result.successCount > 0) {
          // FCM acceptance is SENT. DELIVERED requires a separate provider receipt.
          await this.repository.markSent(notificationId, attemptId, result.messageId ?? "fcm-accepted");
          aggregate.sent += 1;
        } else {
          await this.repository.markFailed(notificationId, attemptId, result.errorCode ?? "fcm_send_failed", result.retryableFailure);
          aggregate.failed += 1;
          if (result.retryableFailure) aggregate.retryableFailures += 1;
        }
      } catch (error) {
        const errorCode = errorCodeOf(error);
        await this.repository.markFailed(notificationId, attemptId, errorCode, true);
        aggregate.failed += 1;
        aggregate.retryableFailures += 1;
      }
    }
    return aggregate;
  }
}

/** Notification previews contain no names, status details, or location. */
export function createPrivacyConsciousMessage(data: NotificationRequestData, responder: boolean): Omit<Message, "token" | "tokens" | "topic" | "condition"> {
  const notificationId = data.notificationId;
  return {
    notification: {
      title: "SafeCircle alert",
      body: responder
        ? "A safety incident is available for your response. Open SafeCircle to review."
        : "Someone you trust requested help through SafeCircle. Open the app to review.",
    },
    data: {
      notificationId,
      incidentId: data.incidentId,
      screen: "incident",
      kind: "safety_incident",
    },
    android: {
      priority: "high",
      notification: { tag: notificationId, sound: "default" },
    },
    apns: {
      headers: { "apns-priority": "10", "apns-collapse-id": notificationId },
      payload: { aps: { sound: "default" } },
    },
  };
}

function errorCodeOf(error: unknown): string {
  if (error && typeof error === "object" && "code" in error && typeof (error as { code?: unknown }).code === "string") {
    return (error as { code: string }).code;
  }
  return "fcm_send_failed";
}
