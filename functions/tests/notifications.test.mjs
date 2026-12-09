import test from "node:test";
import assert from "node:assert/strict";
import { NotificationService, createPrivacyConsciousMessage } from "../lib/notifications/service.js";
import { notificationDocumentId } from "../lib/notifications/repository.js";
import { hashDeviceToken, validateDeviceTokenRequest } from "../lib/notifications/token_management.js";

function makeRepo(overrides = {}) {
  const calls = { claimed: [], sent: [], failed: [], removed: [] };
  const repo = {
    resolveIncidentRecipients: async () => [],
    resolveNewResponderRecipients: async () => [],
    claim: async (...args) => { calls.claimed.push(args); return "claimed"; },
    markSent: async (...args) => { calls.sent.push(args); },
    markFailed: async (...args) => { calls.failed.push(args); },
    removeInvalidToken: async (...args) => { calls.removed.push(args); },
    ...overrides,
  };
  return { repo, calls };
}

const recipient = {
  userId: "trusted-user-1",
  roles: ["trusted_contact"],
  tokens: [{ token: "fcm-token-abcdefghijklmnopqrstuvwxyz", tokenHash: "token-hash-1", platform: "android" }],
};

test("FCM message is cross-platform, routeable, and excludes precise location", () => {
  const message = createPrivacyConsciousMessage({ notificationId: "n-1", incidentId: "i-1", screen: "incident", kind: "safety_incident" }, false);
  assert.equal(message.data.incidentId, "i-1");
  assert.equal(message.data.screen, "incident");
  assert.equal(message.android.priority, "high");
  assert.equal(message.apns.headers["apns-priority"], "10");
  assert.doesNotMatch(JSON.stringify(message), /latitude|longitude|accuracy|12\.97/);
  assert.doesNotMatch(message.notification.body, /\d/);
});

test("successful FCM acceptance is recorded as SENT, never DELIVERED", async () => {
  const { repo, calls } = makeRepo({ resolveIncidentRecipients: async () => [recipient] });
  let sentMessage;
  const service = new NotificationService(repo, { sendToTokens: async (_tokens, message) => {
    sentMessage = message;
    return { successCount: 1, invalidTokenHashes: [], messageId: "projects/demo/messages/1", retryableFailure: false };
  } }, () => 1000, () => "attempt-1");
  const result = await service.dispatchIncidentCreated("incident-1");
  assert.deepEqual(result, { sent: 1, failed: 0, skipped: 0, retryableFailures: 0 });
  assert.equal(calls.sent[0][2], "projects/demo/messages/1");
  assert.equal(calls.failed.length, 0);
  assert.equal(sentMessage.data.incidentId, "incident-1");
  assert.equal("location" in sentMessage.data, false);
});

test("invalid and expired tokens are removed while valid device sends can succeed", async () => {
  const { repo, calls } = makeRepo({ resolveIncidentRecipients: async () => [recipient] });
  const service = new NotificationService(repo, { sendToTokens: async () => ({
    successCount: 1,
    invalidTokenHashes: ["token-hash-1"],
    messageId: "fcm-message-1",
    retryableFailure: false,
  }) });
  const result = await service.dispatchIncidentCreated("incident-2");
  assert.equal(result.sent, 1);
  assert.deepEqual(calls.removed, [["trusted-user-1", "token-hash-1"]]);
});

test("deterministic notification claim prevents duplicate sends", async () => {
  const { repo, calls } = makeRepo({
    resolveIncidentRecipients: async () => [recipient],
    claim: async (...args) => { calls.claimed.push(args); return "duplicate"; },
  });
  let sendCount = 0;
  const service = new NotificationService(repo, { sendToTokens: async () => { sendCount += 1; return { successCount: 1, invalidTokenHashes: [], retryableFailure: false }; } });
  const result = await service.dispatchIncidentCreated("incident-3");
  assert.equal(result.skipped, 1);
  assert.equal(sendCount, 0);
});

test("transient FCM failures are marked retryable for trigger retry", async () => {
  const { repo, calls } = makeRepo({ resolveIncidentRecipients: async () => [recipient] });
  const service = new NotificationService(repo, { sendToTokens: async () => ({
    successCount: 0,
    invalidTokenHashes: [],
    retryableFailure: true,
    errorCode: "messaging/internal-error",
  }) });
  const result = await service.dispatchIncidentCreated("incident-4");
  assert.equal(result.retryableFailures, 1);
  assert.equal(calls.failed[0][2], "messaging/internal-error");
  assert.equal(calls.failed[0][3], true);
});

test("token requests accept only valid platform/token pairs and hash tokens", () => {
  const token = "fcm-token-abcdefghijklmnopqrstuvwxyz";
  assert.equal(validateDeviceTokenRequest({ token, platform: "ios" }), true);
  assert.equal(validateDeviceTokenRequest({ token: "tiny", platform: "ios" }), false);
  assert.equal(validateDeviceTokenRequest({ token, platform: "web" }), false);
  assert.equal(hashDeviceToken(token).length, 64);
  assert.notEqual(hashDeviceToken(token), token);
});

test("notification IDs are stable per incident and recipient", () => {
  assert.equal(notificationDocumentId("incident-1", "uid-1"), notificationDocumentId("incident-1", "uid-1"));
  assert.notEqual(notificationDocumentId("incident-1", "uid-1"), notificationDocumentId("incident-1", "uid-2"));
});
