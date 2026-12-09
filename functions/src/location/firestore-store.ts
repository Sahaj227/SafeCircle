import { FieldValue, Timestamp } from "firebase-admin/firestore";
import type { Firestore, Query, QuerySnapshot } from "firebase-admin/firestore";
import type {
  LatitudeRange,
  LocationStore,
  PendingSafetyReport,
  ResponderCandidate,
  SafePlaceCredential,
  SafePlaceRecord,
} from "./contracts";
import { isPublicId, LocationError } from "./validation";

const MAX_CANDIDATES = 500;
const ALREADY_EXISTS = 6;

function boundedQuery(query: Query, range: LatitudeRange): Query {
  return query.orderBy("latitude")
    .startAt(range.minLatitude)
    .endAt(range.maxLatitude)
    .limit(MAX_CANDIDATES + 1);
}

function checkCount(snapshot: QuerySnapshot): void {
  if (snapshot.size > MAX_CANDIDATES) {
    throw new LocationError("resource-exhausted", "Too many nearby records. Use a smaller search radius.");
  }
}

function timestampMillis(value: unknown): number {
  return value instanceof Timestamp ? value.toMillis() : NaN;
}

export class FirestoreLocationStore implements LocationStore {
  constructor(private readonly db: Firestore) {}

  listResponderCandidates(range: LatitudeRange): Promise<ResponderCandidate[]> {
    const query = boundedQuery(this.db.collection("responder_availability").select(
      "latitude", "longitude", "capturedAt", "consentExpiresAt", "locationSharingConsented",
    ), range);

    return this.db.runTransaction(async (transaction) => {
      const snapshot = await transaction.get(query);
      checkCount(snapshot);
      if (snapshot.empty) return [];

      const profiles = await transaction.getAll(
        ...snapshot.docs.map((document) => this.db.collection("responders").doc(document.id)),
        { fieldMask: ["isAvailable", "isVerified", "isOptedIn"] },
      );
      const profileById = new Map(profiles.map((profile) => [profile.id, profile]));
      return snapshot.docs.map((document) => {
        const profile = profileById.get(document.id);
        return {
          userId: document.id,
          isAvailable: profile?.get("isAvailable") === true,
          isVerified: profile?.get("isVerified") === true,
          isOptedIn: profile?.get("isOptedIn") === true,
          locationSharingConsented: document.get("locationSharingConsented") === true,
          capturedAtMs: timestampMillis(document.get("capturedAt")),
          consentExpiresAtMs: timestampMillis(document.get("consentExpiresAt")),
          dutyLocation: { latitude: document.get("latitude"), longitude: document.get("longitude") },
        };
      });
    }, { readOnly: true });
  }

  async listSafePlaces(range: LatitudeRange): Promise<SafePlaceRecord[]> {
    const query = boundedQuery(this.db.collection("safe_places").select(
      "name", "address", "latitude", "longitude", "isApproved", "type",
    ), range);
    const snapshot = await query.get();
    checkCount(snapshot);

    return snapshot.docs.flatMap((document) => {
      const { name, address, latitude, longitude, isApproved, type } = document.data();
      if (!isPublicId(document.id) || typeof name !== "string" ||
          typeof address !== "string" || isApproved !== true) {
        return [];
      }
      return [{ id: document.id, name, address, latitude, longitude, isApproved,
        ...(typeof type === "string" ? { type } : {}) }];
    });
  }

  async getSafePlaceCredential(id: string): Promise<SafePlaceCredential | undefined> {
    const document = await this.db.collection("safe_places").doc(id).get();
    const digest: unknown = document.get("qrDigest");
    if (document.get("isApproved") !== true || typeof digest !== "string") return undefined;
    return { digest, expiresAtMs: timestampMillis(document.get("qrExpiresAt")) };
  }

  async saveSafePlace(place: SafePlaceRecord, credential?: SafePlaceCredential): Promise<void> {
    const { id, ...fields } = place;
    await this.db.collection("safe_places").doc(id).set({
      ...fields,
      qrDigest: credential?.digest ?? FieldValue.delete(),
      qrExpiresAt: credential ? Timestamp.fromMillis(credential.expiresAtMs) : FieldValue.delete(),
    }, { merge: true });
  }

  async createReportIfAbsent(id: string, report: PendingSafetyReport): Promise<void> {
    try {
      await this.db.collection("safety_reports").doc(id).create({
        ...report,
        createdAt: FieldValue.serverTimestamp(),
      });
    } catch (error) {
      // Retries or concurrent submissions with the same ID keep the original.
      if ((error as { code?: number } | null | undefined)?.code !== ALREADY_EXISTS) throw error;
    }
  }
}
