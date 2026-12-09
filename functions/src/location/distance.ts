import type { Coordinates, LatitudeRange } from "./contracts";

const EARTH_RADIUS_METERS = 6_371_008.8;
const RADIANS_PER_DEGREE = Math.PI / 180;

export function distanceMeters(from: Coordinates, to: Coordinates): number {
  const fromLatitude = from.latitude * RADIANS_PER_DEGREE;
  const toLatitude = to.latitude * RADIANS_PER_DEGREE;
  const halfLatitudeDifference = (toLatitude - fromLatitude) / 2;
  const halfLongitudeDifference = (to.longitude - from.longitude) * RADIANS_PER_DEGREE / 2;
  const haversine = Math.sin(halfLatitudeDifference) ** 2 +
    Math.cos(fromLatitude) * Math.cos(toLatitude) * Math.sin(halfLongitudeDifference) ** 2;
  return 2 * EARTH_RADIUS_METERS * Math.asin(Math.min(1, Math.sqrt(haversine)));
}

export function latitudeRange(origin: Coordinates, radiusMeters: number): LatitudeRange {
  // Include a tiny margin for rounding at the exact radius boundary.
  const latitudeDelta = radiusMeters / EARTH_RADIUS_METERS / RADIANS_PER_DEGREE + 1e-10;
  return {
    minLatitude: Math.max(-90, origin.latitude - latitudeDelta),
    maxLatitude: Math.min(90, origin.latitude + latitudeDelta),
  };
}

export function nearest<T>(
  items: T[],
  origin: Coordinates,
  radiusMeters: number,
  limit: number,
  point: (item: T) => Coordinates,
  id: (item: T) => string,
): T[] {
  return items
    .map((item) => ({ item, distance: distanceMeters(origin, point(item)) }))
    .filter(({ distance }) => distance <= radiusMeters)
    .sort((a, b) => a.distance - b.distance || id(a.item).localeCompare(id(b.item)))
    .slice(0, limit)
    .map(({ item }) => item);
}
