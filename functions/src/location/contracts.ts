export interface Coordinates {
  latitude: number;
  longitude: number;
}

// JSON representation of the shared Flutter LocationData model.
export interface LocationData extends Coordinates {
  capturedAt: string;
  accuracyMeters?: number;
}

// Matches the Flutter SafePlace model and existing callable response.
export interface SafePlace extends Coordinates {
  id: string;
  name: string;
  address: string;
  type?: string;
}

export interface NearbyRequest {
  origin: LocationData;
  radiusMeters: number;
}

export interface NearbyResponderRequest extends NearbyRequest {
  requesterUserId: string;
  locationSharingConsented: boolean;
}

export interface NearbyRespondersResponse {
  responders: { userId: string }[];
}

export interface NearbySafePlacesResponse {
  places: SafePlace[];
}

export interface VerifySafePlaceQRRequest {
  payload: string;
}

export type VerifySafePlaceQRResponse =
  | { verified: true; safePlaceId: string }
  | { verified: false };

export interface CreateSafetyReportRequest {
  requestId: string;
  description: string;
  location?: LocationData;
  locationSharingConsented?: boolean;
  category?: string;
}

export interface CreateSafetyReportResponse {
  reportId: string;
}

export interface SaveSafePlaceRequest {
  place: SafePlace;
  isApproved: boolean;
  qrExpiresAt?: string;
}

export interface SaveSafePlaceResponse {
  safePlaceId: string;
  qrPayload?: string;
}

export interface LatitudeRange {
  minLatitude: number;
  maxLatitude: number;
}

export interface ResponderCandidate {
  userId: string;
  isAvailable: boolean;
  isVerified: boolean;
  isOptedIn: boolean;
  locationSharingConsented: boolean;
  capturedAtMs: number;
  consentExpiresAtMs: number;
  dutyLocation: Coordinates;
}

export interface SafePlaceRecord extends SafePlace {
  isApproved: boolean;
}

export interface SafePlaceCredential {
  digest: string;
  expiresAtMs: number;
}

export interface PendingSafetyReport {
  authorUserId: string;
  description: string;
  moderationStatus: "pending";
  area?: Coordinates;
  category?: string;
}

export interface LocationStore {
  listResponderCandidates(range: LatitudeRange): Promise<ResponderCandidate[]>;
  listSafePlaces(range: LatitudeRange): Promise<SafePlaceRecord[]>;
  getSafePlaceCredential(id: string): Promise<SafePlaceCredential | undefined>;
  saveSafePlace(place: SafePlaceRecord, credential?: SafePlaceCredential): Promise<void>;
  createReportIfAbsent(id: string, report: PendingSafetyReport): Promise<void>;
}
