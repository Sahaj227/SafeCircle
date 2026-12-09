import { createHash } from "node:crypto";
import { getMessaging, type Message, type MulticastMessage } from "firebase-admin/messaging";
import type { FcmSendResult } from "./models.js";
import type { NotificationMessaging } from "./service.js";

const INVALID_TOKEN_CODES = new Set([
  "messaging/invalid-registration-token",
  "messaging/registration-token-not-registered",
]);

export class FirebaseCloudMessaging implements NotificationMessaging {
  async sendToTokens(
    tokens: string[],
    message: Omit<Message, "token" | "tokens" | "topic" | "condition">,
  ): Promise<FcmSendResult> {
    if (tokens.length === 0) {
      return { successCount: 0, invalidTokenHashes: [], retryableFailure: false, errorCode: "no_registered_device" };
    }
    const response = await getMessaging().sendEachForMulticast({ ...message, tokens } as MulticastMessage);
    const invalidTokenHashes: string[] = [];
    let firstMessageId: string | undefined;
    let retryableFailure = false;
    let firstErrorCode: string | undefined;
    for (let index = 0; index < response.responses.length; index += 1) {
      const item = response.responses[index]!;
      if (item.success) {
        firstMessageId ??= item.messageId;
      } else {
        const code = item.error?.code ?? "messaging/unknown-error";
        firstErrorCode ??= code;
        if (INVALID_TOKEN_CODES.has(code)) invalidTokenHashes.push(hashToken(tokens[index]!));
        else retryableFailure = true;
      }
    }
    return {
      successCount: response.successCount,
      invalidTokenHashes,
      ...(firstMessageId ? { messageId: firstMessageId } : {}),
      retryableFailure,
      ...(firstErrorCode ? { errorCode: firstErrorCode } : {}),
    };
  }
}

function hashToken(token: string): string {
  // Kept local to avoid exposing token values in notification logs or records.
  return createHash("sha256").update(token).digest("hex");
}
