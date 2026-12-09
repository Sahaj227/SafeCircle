const assert = require("node:assert/strict");
const { test } = require("node:test");
const { randomBytes } = require("node:crypto");
const { initializeApp, deleteApp } = require("firebase-admin/app");
const { getAuth } = require("firebase-admin/auth");
const { getFirestore, Timestamp } = require("firebase-admin/firestore");
const { IdentityService } = require("../lib/identity/identity");
const { EmergencyService } = require("../lib/emergency/emergency");
const { FirestoreLocationStore, LocationService } = require("../lib/location");
const { NotificationService } = require("../lib/notifications/notifications");

const project = process.env.GCLOUD_PROJECT ?? "demo-safecircle";
const authHost = process.env.FIREBASE_AUTH_EMULATOR_HOST;
const dbHost = process.env.FIRESTORE_EMULATOR_HOST;

async function until(check) {
  for (let i = 0; i < 50; i++) {
    const result = await check();
    if (result) return result;
    await new Promise((resolve) => setTimeout(resolve, 200));
  }
  throw new Error("Timed out waiting for the emulator");
}

test("authenticated SOS dispatch, escalation, live acknowledgement, and closure", { skip: !authHost || !dbHost, timeout: 330_000 }, async () => {
  assert.match(authHost, /^(?:localhost|127\.0\.0\.1):\d+$/);
  assert.match(dbHost, /^(?:localhost|127\.0\.0\.1):\d+$/);
  assert.match(project, /^demo-/);
  const app = initializeApp({ projectId: project });
  const db = getFirestore(app);
  const auth = getAuth(app);
  const tag = randomBytes(5).toString("hex");

  async function authRequest(method, body) {
    const response = await fetch("http://" + authHost + "/identitytoolkit.googleapis.com/v1/accounts:" + method + "?key=demo-key", {
      method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(body),
    });
    assert.equal(response.status, 200, await response.clone().text());
    return response.json();
  }

  async function invoke(name, user, data = {}) {
    const headers = { "Content-Type": "application/json" };
    if (user) headers.Authorization = "Bearer " + user.idToken;
    const response = await fetch("http://127.0.0.1:5001/" + project + "/us-central1/" + name, {
      method: "POST", headers, body: JSON.stringify({ data }),
    });
    const json = await response.json();
    return { status: response.status, json };
  }

  async function call(name, user, data) {
    const { status, json } = await invoke(name, user, data);
    assert.equal(status, 200, JSON.stringify(json));
    return json.result;
  }

  async function create(name, admin = false) {
    const email = name + "-" + tag + "@example.test";
    const password = randomBytes(18).toString("base64url");
    const signup = await authRequest("signUp", { email, password, returnSecureToken: true });
    await auth.updateUser(signup.localId, { emailVerified: true });
    if (admin) await auth.setCustomUserClaims(signup.localId, { safeCircleAdmin: true });
    const session = await authRequest("signInWithPassword", { email, password, returnSecureToken: true });
    await call("registerUser", session, { displayName: name });
    return session;
  }

  let stopWatching = () => {};
  try {
    const a = await create("owner");
    const b = await create("contact");
    const c = await create("responder");
    const d = await create("backup");
    const e = await create("reserve");
    const staff = await create("staff", true);
    const fix = { latitude: 28.6139, longitude: 77.209, capturedAt: new Date().toISOString(), accuracyMeters: 17 };
    await call("updateProfile", a, { displayName: "Owner updated", phoneNumber: "+1 202-555-0106", preferredLocale: "hi" });
    assert.equal((await call("getCurrentUser", a)).preferredLocale, "hi");
    const contact = await call("addEmergencyContact", a, {
      name: "Circle contact", accountEmail: b.email, phoneNumber: "+1 202-555-0102",
    });
    assert.equal(contact.name, "Circle contact");
    assert.equal((await invoke("verifyResponder", c, { responderId: c.localId, verified: true })).status, 403);
    assert.equal((await invoke("verifyResponder", staff, { responderId: staff.localId, verified: true })).status, 403);
    for (const [index, user] of [c, d, e].entries()) {
      await call("registerAsResponder", user, { optedIn: true, isVerified: true });
      assert.equal((await call("getResponderVerificationStatus", user)).isVerified, false);
      await call("verifyResponder", staff, { responderId: user.localId, verified: true });
      await call("setResponderAvailability", user, {
        available: true, consent: true, location: { ...fix, latitude: fix.latitude + 0.002 * (index + 1) },
      });
    }
    assert.equal((await invoke("createIncident", null, { requestId: "test" })).status, 401);
    const anonymous = await authRequest("signUp", { returnSecureToken: true });
    assert.equal((await invoke("createIncident", anonymous, {
      requestId: "invalid-local-details",
      reporter: { displayName: "Local reporter", phoneNumber: "invalid" },
    })).status, 400);
    const localIncident = await call("createIncident", anonymous, {
      requestId: "local-details", location: fix, consent: true,
      reporter: { displayName: "Local reporter", phoneNumber: "+1 202-555-0199" },
    });
    const responderView = await call("getIncident", c, { incidentId: localIncident.id });
    assert.equal(responderView.reporterName, "Local reporter");
    assert.equal(responderView.reporterPhone, "+1 202-555-0199");
    assert.equal(responderView.location.latitude, fix.latitude);
    await call("resolveIncident", anonymous, { incidentId: localIncident.id });
    await call("closeIncident", anonymous, { incidentId: localIncident.id });

    const requests = await Promise.all([
      call("createIncident", a, { requestId: "same-action", location: fix, consent: true }),
      call("createIncident", a, { requestId: "same-action", location: fix, consent: true }),
    ]);
    const { id } = requests[0];
    assert.equal(requests[1].id, id);
    assert.equal((await call("createIncident", a, { requestId: "second-press" })).id, id);
    assert.equal((await invoke("getIncident", b, { incidentId: id })).status, 403);
    assert.equal((await invoke("acknowledgeIncident", e, { incidentId: id })).status, 403);
    const initial = await call("getIncident", c, { incidentId: id });
    assert.equal(initial.reporterName, "Owner updated");
    assert.equal(initial.reporterPhone, "+1 202-555-0106");
    const moved = { ...fix, latitude: fix.latitude + 0.0001, capturedAt: new Date().toISOString() };
    assert.equal((await invoke("updateIncidentLocation", c, { incidentId: id, location: moved })).status, 403);
    await call("updateIncidentLocation", a, { incidentId: id, location: moved });
    await call("updateIncidentLocation", a, { incidentId: id, location: fix });
    await call("updateIncidentContext", a, { incidentId: id, context: "At the north entrance" });
    const updated = await call("getIncident", c, { incidentId: id });
    assert.equal(updated.location.latitude, moved.latitude);
    assert.equal(updated.userContext, "At the north entrance");
    assert.equal((await invoke("routeToIncident", b, { incidentId: id, responderOrigin: fix })).status, 403);
    assert.equal((await call("routeToIncident", c, { incidentId: id, responderOrigin: fix })).demo, true);
    const prompt = await call("nextSituationQuestion", a, { incidentId: id, step: 1, locale: "en" });
    assert.match(prompt.question, /landmark/);

    const record = db.collection("incidents").doc(id);
    const observed = new Set();
    stopWatching = record.onSnapshot((snapshot) => observed.add(snapshot.get("status")));
    const inbox = () => db.collection("notifications").where("reference", "==", id).get();
    const dispatched = await until(async () => {
      const alerts = await inbox();
      return alerts.size === 3 && alerts.docs.every((doc) => doc.get("status") === "SENT") ? alerts : null;
    });
    const notice = dispatched.docs.find((doc) => doc.get("recipientId") === b.localId);
    assert.equal(notice.get("type"), "TRUSTED_CONTACT");
    assert.equal(notice.get("channel"), "DEMO");
    await call("recordNotificationDelivery", b, { notificationId: notice.id });
    assert.equal((await call("getIncident", a, { incidentId: id })).notificationStatus, "DELIVERED");

    const service = new EmergencyService(db, new IdentityService(db, auth),
      new LocationService(new FirestoreLocationStore(db)), new NotificationService(db, {}), () => 1_000);
    await record.update({ escalateAt: Timestamp.fromMillis(Date.now() - 1000) });
    await Promise.all([service.runEscalation(), service.runEscalation()]);
    assert.ok((await record.get()).get("assignedResponderIds").includes(e.localId));
    assert.equal((await inbox()).size, 4);

    const read = async (user) => fetch("http://" + dbHost + "/v1/projects/" + project
      + "/databases/(default)/documents/incidents/" + id, {
      headers: { Authorization: "Bearer " + user.idToken },
    });
    assert.equal((await read(b)).status, 403);
    assert.equal((await read(c)).status, 200);
    await call("acknowledgeIncident", c, { incidentId: id });
    await until(() => observed.has("ACKNOWLEDGED"));
    await service.runEscalation();
    const afterAck = await call("getIncident", a, { incidentId: id });
    assert.equal(afterAck.responderAcknowledgementStatus, "ACKNOWLEDGED");
    assert.equal(afterAck.notificationStatus, "DELIVERED");
    const summary = await call("generateEmergencySummary", a, { incidentId: id, locale: "en" });
    assert.equal(summary.responderAcknowledgementStatus, "ACKNOWLEDGED");
    assert.equal(summary.notificationStatus, "DELIVERED");
    assert.equal(summary.usedFallback, true);
    const draft = "I feel unsafe.  I need help.";
    assert.equal((await call("formatEmergencyMessage", a, {
      message: draft, language: "en", emergencyCategory: "UNSAFE",
    })).formattedMessage, draft);
    assert.equal((await call("translateEmergencyMessage", a, {
      message: "I need help.", sourceLanguage: "en", targetLanguage: "hi",
    })).translatedMessage, "मुझे मदद चाहिए।");
    assert.equal((await invoke("closeIncident", a, { incidentId: id })).status, 400);
    await call("resolveIncident", c, { incidentId: id });
    await call("closeIncident", a, { incidentId: id });
    const closed = await call("getIncident", a, { incidentId: id });
    assert.equal(closed.status, "CLOSED");
    assert.equal(closed.location, null);
    assert.equal(closed.reporterPhone, "");
    assert.equal(closed.userContext, "");
    const history = (await record.collection("incident_events").get()).docs.map((doc) => doc.get("type"));
    for (const status of ["ACTIVE", "NOTIFICATION_PENDING", "NOTIFIED", "ESCALATED", "ACKNOWLEDGED", "RESOLVED", "CLOSED"]) {
      assert.ok(history.includes(status), status);
    }
    assert.equal(history.filter((type) => type === "ESCALATED").length, 1);
    await call("removeEmergencyContact", a, { contactId: contact.id });

    const { id: journeyId } = await call("startJourney", a, {
      destination: "Library", expectedMinutes: 20, checkInIntervalSeconds: 60,
      locationConsent: false, autoEscalate: false,
    });
    const journey = db.collection("journeys").doc(journeyId);
    assert.equal((await invoke("updateJourneyLocation", a, { journeyId, location: fix })).status, 403);
    await journey.update({ nextActionAt: Timestamp.fromMillis(Date.now() - 1000) });
    await call("runDemoTimers", a);
    assert.equal((await journey.get()).get("checkInStatus"), "GRACE");
    await call("checkIn", a, { journeyId });
    assert.equal((await journey.get()).get("checkInStatus"), "ON_TIME");
    await call("endJourney", a, { journeyId });
    assert.equal((await journey.get()).get("status"), "ended");

    const { qrPayload } = await call("manageSafePlace", staff, {
      place: { id: "test-place-" + tag, name: "Test library", address: "1 Test Road", type: "HELP_DESK",
        latitude: fix.latitude, longitude: fix.longitude },
      isApproved: true, qrExpiresAt: new Date(Date.now() + 600_000).toISOString(),
    });
    assert.equal((await call("verifySafePlaceQR", a, { payload: qrPayload })).verified, true);
    assert.ok((await call("getNearbySafePlaces", a, { origin: fix, radiusMeters: 200 })).places
      .some((place) => place.id === "test-place-" + tag));
    const { reportId } = await call("createSafetyReport", a, {
      requestId: "broken-light", description: "Damaged streetlight", category: "STREETLIGHT",
    });
    assert.ok(!(await call("listSafetyReports", b)).reports.some((report) => report.id === reportId));
    await call("moderateSafetyReport", staff, { reportId, status: "VERIFIED", publicDescription: "One streetlight out" });
    assert.deepEqual((await call("listSafetyReports", b)).reports.find((report) => report.id === reportId), {
      id: reportId, description: "One streetlight out", status: "VERIFIED", category: "STREETLIGHT", area: null,
    });
  } finally {
    stopWatching();
    await deleteApp(app);
  }
});
