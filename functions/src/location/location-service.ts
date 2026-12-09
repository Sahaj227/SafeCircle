import { createHash, randomBytes, timingSafeEqual } from "node:crypto";
import type {
  CreateSafetyReportResponse,
  LocationStore,
  NearbyResponderRequest,
  NearbyRespondersResponse,
  NearbySafePlacesResponse,
  PendingSafetyReport,
  SafePlaceRecord,
  SaveSafePlaceRequest,
  SaveSafePlaceResponse,
  VerifySafePlaceQRResponse,
} from "./contracts";
import { latitudeRange, nearest } from "./distance";
import {
  coordinates,
  isCoordinates,
  isPublicId,
  LocationError,
  nearbyRequest,
  object,
  requiredText,
  utcMillis,
  validateLocation,
} from "./validation";

const RESPONDER_MAX_AGE_MS = 15 * 60_000;
const RESPONDER_LIMIT = 10;
const SAFE_PLACE_LIMIT = 20;
const QR_PATTERN = /^safecircle:v1:([A-Za-z0-9_-]{1,128}):([A-Za-z0-9_-]{43})$/;
const placeTypes = new Set(["SECURITY", "HOSPITAL", "PHARMACY", "SHOP", "HELP_DESK"]);
const reportCategories = new Set(["STREETLIGHT", "PATHWAY", "CLOSED_SAFE_PLACE", "OTHER"]);

function digest(value: string): string {
  return createHash("sha256").update(value).digest("hex");
}

function requireUserId(value: unknown): asserts value is string {
  if (typeof value !== "string" || value.length === 0 || value.length > 128) {
    throw new LocationError("invalid-argument", "Missing or invalid user ID.");
  }
}

export class LocationService {
  constructor(
    private readonly store: LocationStore,
    private readonly now = Date.now,
  ) {}

  async findNearbyResponders(request: NearbyResponderRequest): Promise<NearbyRespondersResponse> {
    const { requesterUserId, locationSharingConsented } = object(request);
    requireUserId(requesterUserId);
    if (locationSharingConsented !== true) {
      throw new LocationError("permission-denied", "Location sharing requires consent.");
    }

    const { origin, radiusMeters } = nearbyRequest(request, this.now());
    const candidates = await this.store.listResponderCandidates(latitudeRange(origin, radiusMeters));
    const now = this.now();
    const eligible = candidates.filter((candidate) =>
      candidate.userId !== requesterUserId &&
      candidate.isVerified === true &&
      candidate.isOptedIn === true &&
      candidate.isAvailable === true &&
      candidate.locationSharingConsented === true &&
      Number.isFinite(candidate.consentExpiresAtMs) &&
      candidate.consentExpiresAtMs > now &&
      candidate.capturedAtMs >= now - RESPONDER_MAX_AGE_MS &&
      candidate.capturedAtMs <= now &&
      isCoordinates(candidate.dutyLocation)
    );
    const closest = nearest(
      eligible, origin, radiusMeters, RESPONDER_LIMIT,
      (candidate) => candidate.dutyLocation, (candidate) => candidate.userId,
    );
    return { responders: closest.map(({ userId }) => ({ userId })) };
  }

  async getSafePlacesNearby(request: unknown): Promise<NearbySafePlacesResponse> {
    const { origin, radiusMeters } = nearbyRequest(request, this.now());
    const candidates = await this.store.listSafePlaces(latitudeRange(origin, radiusMeters));
    const approved = candidates.filter((candidate) =>
      candidate.isApproved === true && isCoordinates(candidate)
    );
    const closest = nearest(approved, origin, radiusMeters, SAFE_PLACE_LIMIT, (place) => place, (place) => place.id);
    return {
      places: closest.map(({ id, name, address, latitude, longitude, type }) => ({
        id, name, address, latitude, longitude, ...(type ? { type } : {}),
      })),
    };
  }

  async verifySafePlaceQR(request: unknown): Promise<VerifySafePlaceQRResponse> {
    const payload = requiredText(object(request).payload, "payload", 200);
    const match = QR_PATTERN.exec(payload);
    if (!match) return { verified: false };

    const [, safePlaceId, token] = match;
    const credential = await this.store.getSafePlaceCredential(safePlaceId);
    if (!credential || !Number.isFinite(credential.expiresAtMs) ||
        credential.expiresAtMs <= this.now() || !/^[0-9a-f]{64}$/.test(credential.digest)) {
      return { verified: false };
    }

    const matches = timingSafeEqual(
      Buffer.from(credential.digest, "hex"),
      Buffer.from(digest(token), "hex"),
    );
    return matches ? { verified: true, safePlaceId } : { verified: false };
  }

  // Invoked by a trusted safe-place operator after authorization upstream.
  async saveSafePlace(request: SaveSafePlaceRequest): Promise<SaveSafePlaceResponse> {
    const { place, isApproved, qrExpiresAt } = object(request);
    const { id, name, address, latitude, longitude, type } = object(place);
    if (!isPublicId(id) || typeof isApproved !== "boolean") {
      throw new LocationError("invalid-argument", "Invalid safe-place ID or approval state.");
    }
    if (type !== undefined && (typeof type !== "string" || !placeTypes.has(type))) {
      throw new LocationError("invalid-argument", "Invalid safe-place type.");
    }

    const record: SafePlaceRecord = {
      id,
      name: requiredText(name, "name", 120),
      address: requiredText(address, "address", 240),
      ...coordinates(latitude, longitude),
      isApproved,
      ...(typeof type === "string" ? { type } : {}),
    };
    if (qrExpiresAt === undefined) {
      await this.store.saveSafePlace(record);
      return { safePlaceId: id };
    }

    const expiresAtMs = utcMillis(qrExpiresAt);
    if (!isApproved || expiresAtMs <= this.now()) {
      throw new LocationError("invalid-argument", "An approved place and future expiry are required.");
    }

    const token = randomBytes(32).toString("base64url");
    await this.store.saveSafePlace(record, { digest: digest(token), expiresAtMs });
    return { safePlaceId: id, qrPayload: ["safecircle", "v1", id, token].join(":") };
  }

  async createSafetyReport(authorUserId: string, request: unknown): Promise<CreateSafetyReportResponse> {
    requireUserId(authorUserId);
    const { requestId, description, location, locationSharingConsented, category } = object(request);
    if (!isPublicId(requestId)) {
      throw new LocationError("invalid-argument", "Invalid safety report requestId.");
    }
    if (category !== undefined && (typeof category !== "string" || !reportCategories.has(category))) {
      throw new LocationError("invalid-argument", "Invalid safety report category.");
    }

    const report: PendingSafetyReport = {
      authorUserId,
      description: requiredText(description, "description", 500),
      moderationStatus: "pending",
      ...(typeof category === "string" ? { category } : {}),
    };
    if (location !== undefined) {
      if (locationSharingConsented !== true) {
        throw new LocationError("permission-denied", "Report location sharing requires consent.");
      }
      const point = validateLocation(location, this.now());
      report.area = {
        latitude: Math.round(point.latitude * 100) / 100,
        longitude: Math.round(point.longitude * 100) / 100,
      };
    }

    const reportId = digest(JSON.stringify([authorUserId, requestId]));
    await this.store.createReportIfAbsent(reportId, report);
    return { reportId };
  }
}
