const assert = require("node:assert/strict");
const { test } = require("node:test");
const { translateEmergencyMessage } = require("../lib/ai/translation");
const { formatEmergencyMessage } = require("../lib/ai/messageFormatter");
const { generateEmergencySummary } = require("../lib/ai/emergencySummary");
const { situationQuestion } = require("../lib/ai/situation");

const unavailable = async () => undefined;

test("situation assistant stays within safe questions when Gemini returns unexpected output", async () => {
  const question = await situationQuestion("en", 1, true, async () => "A responder has arrived", "MEDICAL");
  assert.match(question.question, /urgent medical information/);
  assert.doesNotMatch(question.question, /arrived/);
  const selected = await situationQuestion("en", 1, true, async () => "NEEDS", "ACCESS");
  assert.match(selected.question, /what do you need/i);
});
const phrase = { message: "I need help.", sourceLanguage: "en", targetLanguage: "hi" };
const facts = {
  id: "INC-123", status: "ACKNOWLEDGED", notificationStatus: "SENT",
  responderAcknowledgementStatus: "ACKNOWLEDGED", acknowledgedBy: "Responder 1",
  deliveredCount: 0, locationSharingStatus: "SHARED", locationAccuracy: 15,
  updatedAt: "2026-12-09T05:00:00.000Z",
};

test("translation keeps the original and uses an approved Hindi phrase when Gemini fails or diverges", async () => {
  const recovered = await translateEmergencyMessage(phrase, unavailable);
  assert.equal(recovered.originalMessage, phrase.message);
  assert.equal(recovered.translatedMessage, "मुझे मदद चाहिए।");
  assert.equal(recovered.usedFallback, true);
  assert.equal((await translateEmergencyMessage(phrase, async () => "Responder arrived.")).usedFallback, true);
  assert.equal((await translateEmergencyMessage(phrase, async () => recovered.translatedMessage)).usedFallback, false);
  await assert.rejects(translateEmergencyMessage({ ...phrase, targetLanguage: "fr" }, unavailable), { code: "invalid-argument" });
  await assert.rejects(translateEmergencyMessage({ ...phrase, message: "Call +1 202-555-0104." }, unavailable), { code: "invalid-argument" });
});

test("formatting preserves all details and category, and sends only presentation metadata to Gemini", async () => {
  const message = "Aarohi at 100 Example Road.  Call +1 202-555-0104. Incident INC-234.";
  const request = { message, language: "en", emergencyCategory: "UNSAFE" };
  const result = await formatEmergencyMessage(request, async (prompt) => {
    assert.doesNotMatch(prompt, /Aarohi|Example Road|555-0104|INC-234/);
    return "COMPACT";
  });
  assert.equal(result.originalMessage, message);
  assert.equal(result.formattedMessage, message.replace("  ", " "));
  assert.equal(result.category, "UNSAFE");
  assert.equal((await formatEmergencyMessage(request, unavailable)).formattedMessage, message);
  assert.equal((await formatEmergencyMessage(request, async () => "Armed attacker.")).formattedMessage, message);
  for (const bad of ["", " ", "a".repeat(601)]) {
    await assert.rejects(formatEmergencyMessage({ ...request, message: bad }, unavailable), { code: "invalid-argument" });
  }
});

test("summaries distinguish sent from delivered and reject contradictory facts", async () => {
  const summary = await generateEmergencySummary(facts, "en", async (prompt) => {
    assert.doesNotMatch(prompt, /INC-123|Responder 1/);
    return "Ambulance arrived.";
  });
  assert.equal(summary.usedFallback, true);
  assert.match(summary.text, /acknowledged/);
  assert.doesNotMatch(summary.text, /arrived|confirmed receipt|ambulance/i);
  assert.equal(summary.notificationStatus, "SENT");
  assert.equal(summary.timestamp, facts.updatedAt);
  await assert.rejects(generateEmergencySummary({ ...facts, acknowledgedBy: null }, "en", unavailable), { code: "failed-precondition" });
  await assert.rejects(generateEmergencySummary({ ...facts, notificationStatus: "DELIVERED" }, "en", unavailable), { code: "failed-precondition" });
});
