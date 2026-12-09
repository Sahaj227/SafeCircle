import type { Coordinates, LocationData, NearbyRequest } from "./contracts";

export type LocationErrorCode =
  | "invalid-argument"
  | "permission-denied"
  | "resource-exhausted";

export class LocationError extends Error {
  constructor(readonly code: LocationErrorCode, message: string) {
    super(message);
    this.name = "LocationError";
  }
}

export function object(value: unknown): Record<string, unknown> {
  if (value === null || typeof value !== "object" || Array.isArray(value)) {
    throw new LocationError("invalid-argument", "Expected an object.");
  }
  return value as Record<string, unknown>;
}

export function isCoordinates(value: Coordinates): boolean {
  return typeof value.latitude === "number" &&
    typeof value.longitude === "number" &&
    Math.abs(value.latitude) <= 90 &&
    Math.abs(value.longitude) <= 180;
}

export function coordinates(latitude: unknown, longitude: unknown): Coordinates {
  if (typeof latitude !== "number" || typeof longitude !== "number" ||
      !isCoordinates({ latitude, longitude })) {
    throw new LocationError("invalid-argument", "Invalid latitude or longitude.");
  }
  return { latitude, longitude };
}

export function utcMillis(value: unknown): number {
  if (typeof value === "string" &&
      /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{1,6})?Z$/.test(value)) {
    const millis = Date.parse(value);
    if (Number.isFinite(millis) &&
        new Date(millis).toISOString().slice(0, 19) === value.slice(0, 19)) {
      return millis;
    }
  }
  throw new LocationError("invalid-argument", "Expected an ISO 8601 UTC timestamp.");
}

export function validateLocation(input: unknown, nowMs = Date.now()): LocationData {
  const { latitude, longitude, capturedAt, accuracyMeters } = object(input);
  const point = coordinates(latitude, longitude);
  const capturedAtMs = utcMillis(capturedAt);
  if (capturedAtMs > nowMs + 60_000) {
    throw new LocationError("invalid-argument", "Location capture time is in the future.");
  }
  const location = { ...point, capturedAt: new Date(capturedAtMs).toISOString() };
  if (accuracyMeters === undefined || accuracyMeters === null) return location;
  if (typeof accuracyMeters !== "number" ||
      !Number.isFinite(accuracyMeters) || accuracyMeters < 0) {
    throw new LocationError("invalid-argument", "Invalid location accuracy.");
  }
  return { ...location, accuracyMeters };
}

export function nearbyRequest(input: unknown, nowMs: number): NearbyRequest {
  const { origin, radiusMeters } = object(input);
  if (typeof radiusMeters !== "number" || !Number.isInteger(radiusMeters) ||
      radiusMeters < 1 || radiusMeters > 50_000) {
    throw new LocationError("invalid-argument", "radiusMeters must be an integer from 1 to 50000.");
  }
  return { origin: validateLocation(origin, nowMs), radiusMeters };
}

export function requiredText(value: unknown, label: string, maxLength: number): string {
  if (typeof value !== "string" || value.length > maxLength || !value.trim()) {
    throw new LocationError("invalid-argument", label + " is missing or too long.");
  }
  return value.trim();
}

export function isPublicId(value: unknown): value is string {
  return typeof value === "string" && /^[A-Za-z0-9_-]{1,128}$/.test(value);
}
