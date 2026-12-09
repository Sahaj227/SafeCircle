const assert = require("node:assert/strict");
const { randomUUID } = require("node:crypto");
const { test } = require("node:test");
const { deleteApp, initializeApp } = require("firebase-admin/app");
const { getFirestore, Timestamp } = require("firebase-admin/firestore");
const { FirestoreLocationStore, LocationService } = require("../../../lib/location");

const host = process.env.FIRESTORE_EMULATOR_HOST;
const PROJECT_ID = process.env.GCLOUD_PROJECT ?? "demo-safecircle-location-test";

test("Firestore adapter reads only eligible duty points and stores private data", { skip: !host }, async () => {
  assert.match(host, /^(?:127\.0\.0\.1|localhost):\d+$/);
  assert.match(PROJECT_ID, /^demo-/);
  const id = randomUUID();
  const app = initializeApp({ projectId: PROJECT_ID }, id);
  try {
    const db = getFirestore(app);
    const now = Date.parse("2026-12-09T10:00:00Z");
    const service = new LocationService(new FirestoreLocationStore(db), () => now);
    const origin = {
      latitude: 0,
      longitude: 179.999,
      capturedAt: new Date(now).toISOString(),
    };
    const availability = {
      latitude: origin.latitude,
      longitude: -179.999,
      capturedAt: Timestamp.fromMillis(now),
      consentExpiresAt: Timestamp.fromMillis(now + 60_000),
      locationSharingConsented: true,
    };
    const verified = "verified-" + id;
    const profile = db.collection("responders").doc(verified);
    await Promise.all([
      profile.set({
        isAvailable: true, isVerified: true, isOptedIn: true,
        latitude: 0, longitude: 0,
      }),
      db.collection("responder_availability").doc(verified).set(availability),
      db.collection("responder_availability").doc("no-profile-" + id).set(availability),
    ]);

    const match = {
      origin, radiusMeters: 250, requesterUserId: "caller-" + id, locationSharingConsented: true,
    };
    assert.deepEqual(await service.findNearbyResponders(match), { responders: [{ userId: verified }] });
    await profile.update({ isOptedIn: false });
    assert.deepEqual(await service.findNearbyResponders(match), { responders: [] });

    const place = {
      id: "library-" + id,
      name: "Example library",
      address: "1 Example Road",
      latitude: 0,
      longitude: -179.999,
    };
    const { qrPayload } = await service.saveSafePlace({
      place, isApproved: true, qrExpiresAt: new Date(now + 60_000).toISOString(),
    });
    const record = await db.collection("safe_places").doc(place.id).get();
    assert.match(record.get("qrDigest"), /^[0-9a-f]{64}$/);
    assert.ok(!JSON.stringify(record.data()).includes(qrPayload));
    assert.deepEqual(await service.getSafePlacesNearby(match), { places: [place] });
    assert.deepEqual(await service.verifySafePlaceQR({ payload: qrPayload }), {
      verified: true, safePlaceId: place.id,
    });
    await service.saveSafePlace({ place, isApproved: true });
    assert.deepEqual(await service.verifySafePlaceQR({ payload: qrPayload }), { verified: false });
    assert.equal((await record.ref.get()).get("qrDigest"), undefined);

    const uid = "author-" + id;
    const request = { requestId: "example-1", description: "Broken street light" };
    const results = await Promise.all([
      service.createSafetyReport(uid, request),
      service.createSafetyReport(uid, request),
    ]);
    assert.deepEqual(results[0], results[1]);
    const report = db.collection("safety_reports").doc(results[0].reportId);
    await service.createSafetyReport(uid, { ...request, description: "Retry with changed text" });
    const { createdAt, ...saved } = (await report.get()).data();
    assert.ok(createdAt instanceof Timestamp);
    assert.deepEqual(saved, {
      authorUserId: uid, description: request.description, moderationStatus: "pending",
    });

    for (const path of ["responder_availability/" + verified, "safe_places/" + place.id, "safety_reports/" + report.id]) {
      const url = "http://" + host + "/v1/projects/" + PROJECT_ID + "/databases/(default)/documents/" + path;
      const clientResponse = await fetch(url);
      assert.equal(clientResponse.status, 403);
    }
  } finally {
    await deleteApp(app);
  }
});
