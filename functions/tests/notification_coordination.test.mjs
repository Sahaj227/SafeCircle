import test from "node:test";
import assert from "node:assert/strict";
import { decideEscalation, validateEscalationPolicy } from "../lib/notifications/escalation.js";
import { isValidSosIncident } from "../lib/notifications/coordinator.js";
import { validateNotificationPreferences } from "../lib/notifications/preferences.js";
import { Timestamp } from "firebase-admin/firestore";

const base = {
  active: true,
  incidentStatus: "open",
  nextEscalationAt: 120_000,
  escalationStep: 0,
  maxSteps: 2,
};

test("SOS escalation waits until its configured timestamp", () => {
  assert.equal(decideEscalation(base, 119_999), "wait");
  assert.equal(decideEscalation(base, 120_000), "escalate");
});

test("acknowledgement, closure, and max steps stop escalation", () => {
  assert.equal(decideEscalation({ ...base, acknowledgedBy: "responder-1" }, 999_999), "stop");
  assert.equal(decideEscalation({ ...base, incidentStatus: "resolved" }, 999_999), "stop");
  assert.equal(decideEscalation({ ...base, escalationStep: 2 }, 999_999), "stop");
  assert.equal(decideEscalation({ ...base, active: false }, 999_999), "stop");
});

test("escalation policy has bounded values to prevent loops", () => {
  assert.equal(validateEscalationPolicy({ intervalSeconds: 120, maxSteps: 2 }), true);
  assert.equal(validateEscalationPolicy({ intervalSeconds: 1, maxSteps: 2 }), false);
  assert.equal(validateEscalationPolicy({ intervalSeconds: 120, maxSteps: 999 }), false);
});

test("notification preferences require explicit boolean settings and reject extra fields", () => {
  assert.equal(validateNotificationPreferences({
    sosAlertsEnabled: true,
    trustedContactAlertsEnabled: true,
    responderAlertsEnabled: false,
    escalationAlertsEnabled: true,
  }), true);
  assert.equal(validateNotificationPreferences({ sosAlertsEnabled: true }), false);
  assert.equal(validateNotificationPreferences({
    sosAlertsEnabled: true,
    trustedContactAlertsEnabled: true,
    responderAlertsEnabled: true,
    escalationAlertsEnabled: true,
    admin: true,
  }), false);
});

test("only an open server timestamped incident with a valid owner can start coordination", () => {
  const incident = { userId: "owner-1", status: "open", createdAt: Timestamp.fromMillis(1), assignedResponderIds: ["r1"] };
  assert.equal(isValidSosIncident(incident), true);
  assert.equal(isValidSosIncident({ ...incident, userId: "" }), false);
  assert.equal(isValidSosIncident({ ...incident, status: "resolved" }), false);
  assert.equal(isValidSosIncident({ ...incident, createdAt: "not-a-timestamp" }), false);
  assert.equal(isValidSosIncident({ userId: "owner-1", status: "open", createdAt: Timestamp.fromMillis(1) }), true);
});
