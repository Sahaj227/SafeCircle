import test from "node:test";
import assert from "node:assert/strict";
import { buildFallback, buildPrompt, isLocale, isValidSummary, validateSummaryInput } from "../src/ai/summary.ts";
import {
  EMERGENCY_PHRASES,
  buildTranslationFallback,
  translateEmergencyMessageWithFallback,
  validateTranslationRequest,
} from "../src/ai/translation.ts";

const input = {
  incidentId: "incident-1",
  incidentStatus: "open",
  createdAt: "2026-12-09T10:00:00.000Z",
  userSelectedLanguage: "en",
  locationSharingStatus: "shared",
  latitude: 12.9,
  longitude: 77.6,
  locationAccuracy: 15,
  notificationStatus: { sent: "sent", delivered: "unknown" },
  responderAcknowledgementStatus: "not_acknowledged",
  translateRequested: false,
};

test("fallback is deterministic and keeps notification states separate", () => {
  const first = buildFallback(input);
  assert.deepEqual(first, buildFallback(input));
  assert.equal(first.notificationStatus.sent, "sent");
  assert.equal(first.notificationStatus.delivered, "unknown");
  assert.equal(first.responderAcknowledgementStatus, "not_acknowledged");
  assert.deepEqual(first.location, { latitude: 12.9, longitude: 77.6, accuracy: 15 });
  assert.equal(first.source, "fallback");
});

test("fallback marks a requested translation unavailable instead of fabricating one", () => {
  const result = buildFallback({ ...input, translateRequested: true });
  assert.equal(result.translatedMessage, "");
  assert.equal(result.translationStatus, "unavailable");
});

test("prompt excludes direct identifiers and precise location", () => {
  const prompt = buildPrompt(input);
  assert.doesNotMatch(prompt, /incident-1|12\.9|77\.6|15/);
});

test("non-shared location never appears in the response", () => {
  const output = buildFallback({ ...input, locationSharingStatus: "not_shared", latitude: undefined, longitude: undefined, locationAccuracy: undefined });
  assert.equal(output.locationSharingStatus, "not_shared");
  assert.equal("location" in output, false);
});

test("validation accepts exact factual fields and rejects altered facts", () => {
  const output = { summary: "Incident status is open. Notification delivery is unknown.", translatedMessage: "" };
  assert.equal(isValidSummary(output, input), true);
  assert.equal(isValidSummary({ ...output, summary: "" }, input), false);
  assert.equal(isValidSummary({ ...output, translatedMessage: "unrequested text" }, input), false);
});

test("locale allowlist rejects arbitrary prompt input", () => {
  assert.equal(isLocale("hi"), true);
  assert.equal(isLocale("make up emergency facts"), false);
});

test("valid complete input passes validation", () => {
  assert.deepEqual(validateSummaryInput(input), { valid: true, errors: [] });
});

test("missing required input is rejected", () => {
  const result = validateSummaryInput({ incidentId: "incident-1" });
  assert.equal(result.valid, false);
  assert.ok(result.errors.length >= 7);
});

test("contradictory acknowledgement, delivery, and location inputs are rejected", () => {
  const acknowledgedWithoutDelivery = validateSummaryInput({
    ...input,
    incidentStatus: "acknowledged",
    responderAcknowledgementStatus: "not_acknowledged",
    notificationStatus: { sent: "not_sent", delivered: "delivered" },
    locationSharingStatus: "not_shared",
  });
  assert.equal(acknowledgedWithoutDelivery.valid, false);
  assert.ok(acknowledgedWithoutDelivery.errors.length >= 3);
});

const translationRequest = { messageId: "need_help", sourceLanguage: "en", targetLanguage: "hi" };

test("predefined translation preserves the original and requires user review", async () => {
  const response = await translateEmergencyMessageWithFallback(translationRequest, async () => "मुझे अभी मदद चाहिए। कृपया मुझसे संपर्क करें।");
  assert.equal(response.originalMessage, EMERGENCY_PHRASES.need_help.en);
  assert.equal(response.translatedMessage, "मुझे अभी मदद चाहिए। कृपया मुझसे संपर्क करें।");
  assert.equal(response.requiresUserReview, true);
  assert.equal(response.translationStatus, "translated");
  assert.equal("deliveryStatus" in response, false);
});

test("unsupported message IDs and languages are rejected", () => {
  assert.equal(validateTranslationRequest(translationRequest).valid, true);
  assert.deepEqual(validateTranslationRequest({ ...translationRequest, messageId: "toString" }), { valid: false, error: "unsupported_message" });
  assert.deepEqual(validateTranslationRequest({ ...translationRequest, targetLanguage: "fr" }), { valid: false, error: "unsupported_language" });
});

test("Gemini errors and invalid empty output use deterministic phrase fallback", async () => {
  const failed = await translateEmergencyMessageWithFallback(translationRequest, async () => { throw new Error("offline"); });
  assert.equal(failed.translationStatus, "fallback");
  assert.equal(failed.translatedMessage, EMERGENCY_PHRASES.need_help.hi);
  const empty = await translateEmergencyMessageWithFallback(translationRequest, async () => "  ");
  assert.equal(empty.translationStatus, "fallback");
  assert.equal(empty.translatedMessage, EMERGENCY_PHRASES.need_help.hi);
});

test("same-language requests return the original without calling Gemini", async () => {
  const request = { messageId: "call_me", sourceLanguage: "ta", targetLanguage: "ta" };
  let called = false;
  const response = await translateEmergencyMessageWithFallback(request, async () => { called = true; return ""; });
  assert.equal(called, false);
  assert.equal(response.translatedMessage, EMERGENCY_PHRASES.call_me.ta);
  assert.equal(response.translationStatus, "unchanged");
  assert.deepEqual(response, buildTranslationFallback(request));
});
