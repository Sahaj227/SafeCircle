const assert = require("node:assert/strict");
const { createHash } = require("node:crypto");
const { test } = require("node:test");
const {
  createLocationCallables,
  distanceMeters,
  LocationService,
  validateLocation,
} = require("../../../lib/location");

const NOW = Date.parse("2026-12-09T10:00:00Z");
const ORIGIN = {
  latitude: 19.076,
  longitude: 72.8777,
  capturedAt: "2026-12-09T09:59:10.123456Z",
  accuracyMeters: 12,
};
const NEARBY = { origin: ORIGIN, radiusMeters: 1000 };
const MATCH = {
  ...NEARBY,
  requesterUserId: "requester",
  locationSharingConsented: true,
};
const PLACE = {
  id: "library",
  name: "Public library",
  address: "100 Example Road",
  latitude: 19.08,
  longitude: 72.881,
};
const QR_EXPIRY = "2026-12-09T11:00:00Z";

function candidate(userId, offset, overrides = {}) {
  return {
    userId,
    isAvailable: true,
    isOptedIn: true,
    isVerified: true,
    locationSharingConsented: true,
    capturedAtMs: NOW - 60_000,
    consentExpiresAtMs: NOW + 60_000,
    dutyLocation: { latitude: ORIGIN.latitude + offset, longitude: ORIGIN.longitude },
    ...overrides,
  };
}

function setup(overrides = {}) {
  const listings = new Map();
  const reports = new Map();
  const store = {
    listResponderCandidates: async () => [],
    listSafePlaces: async () => Array.from(listings.values(), ({ place }) => place),
    getSafePlaceCredential: async (id) => {
      const listing = listings.get(id);
      return listing?.place.isApproved ? listing.credential : undefined;
    },
    saveSafePlace: async (place, credential) => listings.set(place.id, { place, credential }),
    createReportIfAbsent: async (id, report) => {
      if (!reports.has(id)) reports.set(id, report);
    },
    ...overrides,
  };
  let now = NOW;
  return {
    service: new LocationService(store, () => now),
    listings,
    reports,
    setTime: (value) => { now = value; },
  };
}

test("validateLocation normalizes Flutter timestamps and projects only the shared fields", () => {
  assert.deepEqual(validateLocation({ ...ORIGIN, internalUserId: "private" }, NOW), {
    ...ORIGIN, capturedAt: "2026-12-09T09:59:10.123Z",
  });
  assert.deepEqual(validateLocation({
    latitude: -90,
    longitude: 180,
    capturedAt: "2026-12-08T00:00:00Z",
    accuracyMeters: null,
  }, NOW), {
    latitude: -90,
    longitude: 180,
    capturedAt: "2026-12-08T00:00:00.000Z",
  });
});

test("validateLocation rejects invalid coordinates, dates and accuracy", () => {
  for (const input of [
    null,
    [],
    { ...ORIGIN, latitude: 91 },
    { ...ORIGIN, longitude: -181 },
    { ...ORIGIN, longitude: "72.8" },
    { ...ORIGIN, latitude: NaN },
    { ...ORIGIN, accuracyMeters: Infinity },
    { ...ORIGIN, accuracyMeters: -1 },
    { ...ORIGIN, capturedAt: "2026-02-30T00:00:00Z" },
    { ...ORIGIN, capturedAt: "2026-12-09T10:02:00Z" },
    { ...ORIGIN, capturedAt: "2026-12-09T09:59:10" },
  ]) {
    assert.throws(() => validateLocation(input, NOW), { code: "invalid-argument" });
  }
});

test("distance works across the antimeridian and at the poles", () => {
  const first = { latitude: 0, longitude: 179.999 };
  const second = { latitude: 0, longitude: -179.999 };
  assert.equal(distanceMeters(first, first), 0);
  assert.ok(Math.abs(distanceMeters(first, second) - 222.39) < 0.1);
  assert.ok(distanceMeters({ latitude: 90, longitude: 30 }, { latitude: 90, longitude: -100 }) < 0.001);
});

test("responder lookup returns only eligible nearest IDs, with no locations or distances", async () => {
  const { service } = setup({
    listResponderCandidates: async (range) => {
      assert.ok(range.minLatitude < ORIGIN.latitude && range.maxLatitude > ORIGIN.latitude);
      return [
        candidate("requester", 0),
        candidate("unverified", 0, { isVerified: false }),
        candidate("opted-out", 0, { isOptedIn: false }),
        candidate("offline", 0, { isAvailable: false }),
        candidate("unconsented", 0, { locationSharingConsented: false }),
        candidate("expired", 0, { consentExpiresAtMs: NOW }),
        candidate("stale", 0, { capturedAtMs: NOW - 15 * 60_000 - 1 }),
        candidate("future", 0, { capturedAtMs: NOW + 1 }),
        candidate("no-expiry", 0, { consentExpiresAtMs: NaN }),
        candidate("missing-location", 0, { dutyLocation: { latitude: 19.07 } }),
        candidate("outside-radius", 0.02),
        candidate("next", 0.005),
        candidate("nearest", 0.002),
      ];
    },
  });
  assert.deepEqual(await service.findNearbyResponders(MATCH), {
    responders: [{ userId: "nearest" }, { userId: "next" }],
  });
});

test("responder lookup requires consent before reading data and reports an empty result", async () => {
  let reads = 0;
  const { service } = setup({
    listResponderCandidates: async () => { reads++; return []; },
  });
  await assert.rejects(service.findNearbyResponders({
    ...MATCH, locationSharingConsented: false,
  }), { code: "permission-denied" });
  await assert.rejects(service.findNearbyResponders({
    ...MATCH, radiusMeters: 50_001,
  }), { code: "invalid-argument" });
  assert.equal(reads, 0);
  assert.deepEqual(await service.findNearbyResponders(MATCH), { responders: [] });
  assert.equal(reads, 1);
});

test("responder lookup caps results and rechecks consent expiry after the store read", async () => {
  const first = setup({
    listResponderCandidates: async () => Array.from(
      { length: 12 }, (_, index) => candidate("responder-" + index, index / 10_000),
    ).reverse(),
  });
  assert.deepEqual(
    (await first.service.findNearbyResponders(MATCH)).responders.map(({ userId }) => userId),
    Array.from({ length: 10 }, (_, index) => "responder-" + index),
  );

  const expiresDuringLookup = setup({
    listResponderCandidates: async () => {
      expiresDuringLookup.setTime(NOW + 60_000);
      return [candidate("expired-during-lookup", 0)];
    },
  });
  assert.deepEqual(await expiresDuringLookup.service.findNearbyResponders(MATCH), { responders: [] });
});

test("safe-place lookup filters approval and exact distance and uses the Flutter DTO", async () => {
  const { service } = setup({
    listSafePlaces: async () => [
      { ...PLACE, latitude: 19.1, isApproved: true, id: "too-far" },
      { ...PLACE, isApproved: false, id: "pending" },
      { ...PLACE, isApproved: true, qrDigest: "private" },
    ],
  });
  assert.deepEqual(await service.getSafePlacesNearby(NEARBY), { places: [PLACE] });
  assert.deepEqual(await service.getSafePlacesNearby({ ...NEARBY, radiusMeters: 1 }), { places: [] });
  await assert.rejects(service.getSafePlacesNearby({ ...NEARBY, radiusMeters: 1.5 }),
    { code: "invalid-argument" });
});

test("managed safe-place QR verifies, rotates, expires and can be revoked", async () => {
  const { service, listings, setTime } = setup();
  const first = await service.saveSafePlace({ place: PLACE, isApproved: true, qrExpiresAt: QR_EXPIRY });
  const token = first.qrPayload.split(":").at(-1);
  const stored = listings.get(PLACE.id);
  assert.equal(stored.credential.digest, createHash("sha256").update(token).digest("hex"));
  assert.ok(!JSON.stringify(stored).includes(token));

  assert.deepEqual(await service.verifySafePlaceQR({ payload: first.qrPayload }), {
    verified: true, safePlaceId: PLACE.id,
  });
  assert.deepEqual(await service.verifySafePlaceQR({ payload: "ordinary-qr" }), { verified: false });
  assert.deepEqual(await service.verifySafePlaceQR({
    payload: first.qrPayload.replace("library", "unknown"),
  }), { verified: false });
  await assert.rejects(service.verifySafePlaceQR({ payload: 123 }), { code: "invalid-argument" });

  const second = await service.saveSafePlace({ place: PLACE, isApproved: true, qrExpiresAt: QR_EXPIRY });
  assert.notEqual(second.qrPayload, first.qrPayload);
  assert.deepEqual(await service.verifySafePlaceQR({ payload: first.qrPayload }), { verified: false });
  setTime(Date.parse(QR_EXPIRY));
  assert.deepEqual(await service.verifySafePlaceQR({ payload: second.qrPayload }), { verified: false });
  setTime(NOW);
  await service.saveSafePlace({ place: PLACE, isApproved: false });
  assert.deepEqual(await service.getSafePlacesNearby(NEARBY), { places: [] });
  assert.deepEqual(await service.verifySafePlaceQR({ payload: second.qrPayload }), { verified: false });
  await assert.rejects(service.saveSafePlace({ place: PLACE, isApproved: false, qrExpiresAt: QR_EXPIRY }),
    { code: "invalid-argument" });
});

test("reports preserve the authenticated author, stay pending and omit unconsented location", async () => {
  const { service, reports } = setup();
  const request = {
    requestId: "report-1",
    description: "  Broken street light  ",
    moderationStatus: "verified",
    authorUserId: "impersonated-user",
  };
  const { reportId } = await service.createSafetyReport("author", request);
  assert.deepEqual(reports.get(reportId), {
    authorUserId: "author",
    description: "Broken street light",
    moderationStatus: "pending",
  });
  await assert.rejects(service.createSafetyReport("author", { ...request, location: ORIGIN }),
    { code: "permission-denied" });
  await assert.rejects(service.createSafetyReport("author", { ...request, description: " " }),
    { code: "invalid-argument" });
  assert.equal(reports.size, 1);
});

test("consented reports store a coarse point and retries preserve the original submission", async () => {
  const { service, reports } = setup();
  const request = {
    requestId: "report-1",
    description: "Broken street light",
    location: ORIGIN,
    locationSharingConsented: true,
  };
  const response = await service.createSafetyReport("author", request);
  assert.deepEqual(await service.createSafetyReport("author", {
    ...request, description: "Changed on retry",
  }), response);
  assert.notEqual((await service.createSafetyReport("another-author", request)).reportId, response.reportId);
  assert.deepEqual(reports.get(response.reportId), {
    authorUserId: "author",
    description: "Broken street light",
    moderationStatus: "pending",
    area: { latitude: 19.08, longitude: 72.88 },
  });
});

test("Android callable adapters require Firebase identity and surface safe errors", async () => {
  const unavailableStore = setup({
    listSafePlaces: async () => { throw new Error("private location details"); },
  });
  const callables = createLocationCallables(unavailableStore.service);
  assert.deepEqual(Object.keys(callables),
    ["getNearbySafePlaces", "verifySafePlaceQR", "createSafetyReport"]);
  await assert.rejects(callables.getNearbySafePlaces.run({ data: NEARBY }), { code: "unauthenticated" });
  await assert.rejects(callables.getNearbySafePlaces.run({
    auth: { uid: "caller" }, data: { ...NEARBY, radiusMeters: 0 },
  }), { code: "invalid-argument" });
  await assert.rejects(callables.getNearbySafePlaces.run({
    auth: { uid: "caller" }, data: NEARBY,
  }), { code: "internal", message: "The location service is temporarily unavailable." });

  const { service, reports } = setup();
  const successfulCallables = createLocationCallables(service);
  assert.deepEqual(await successfulCallables.getNearbySafePlaces.run({
    auth: { uid: "caller" }, data: NEARBY,
  }), { places: [] });
  const { reportId } = await successfulCallables.createSafetyReport.run({
    auth: { uid: "caller" }, data: { requestId: "abc", description: "Report", authorUserId: "forged" },
  });
  assert.equal(reports.get(reportId).authorUserId, "caller");
});
