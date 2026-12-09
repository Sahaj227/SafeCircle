export type IncidentStatus = "open" | "acknowledged" | "resolved";
export type LocationSharingStatus = "shared" | "not_shared";
export type NotificationSentStatus = "sent" | "not_sent" | "unknown";
export type NotificationDeliveredStatus = "delivered" | "not_delivered" | "unknown";
export type ResponderAcknowledgementStatus = "acknowledged" | "not_acknowledged" | "unknown";

/** Verified facts assembled by the callable from the incident and a fresh owner consent choice. */
export interface EmergencySummaryInput {
  incidentId: string;
  incidentStatus: IncidentStatus;
  createdAt: string;
  userSelectedLanguage: string;
  locationSharingStatus: LocationSharingStatus;
  latitude?: number;
  longitude?: number;
  locationAccuracy?: number;
  notificationStatus: {
    sent: NotificationSentStatus;
    delivered: NotificationDeliveredStatus;
  };
  responderAcknowledgementStatus: ResponderAcknowledgementStatus;
  translateRequested: boolean;
}

export interface EmergencySummaryRequest {
  incidentId: string;
  locale: string;
  includeLocation?: boolean;
  translate?: boolean;
}

export interface EmergencySummaryResponse {
  incidentReference: string;
  incidentStatus: IncidentStatus;
  summary: string;
  createdAt: string;
  locationSharingStatus: LocationSharingStatus;
  location?: { latitude: number; longitude: number; accuracy?: number };
  notificationStatus: EmergencySummaryInput["notificationStatus"];
  responderAcknowledgementStatus: ResponderAcknowledgementStatus;
  selectedLanguage: string;
  translatedMessage: string;
  translationStatus: "not_requested" | "translated" | "unavailable";
  source: "gemini" | "fallback";
}

const allowedLocales = new Set(["en", "en-US", "en-GB", "hi", "bn", "ta", "te", "mr", "kn", "ml", "gu", "pa"]);
export const isLocale = (value: string): boolean => allowedLocales.has(value);

export interface ValidationResult {
  valid: boolean;
  errors: string[];
}

/** Validate the complete AI input, including mutually inconsistent status combinations. */
export function validateSummaryInput(value: unknown): ValidationResult {
  if (!value || typeof value !== "object" || Array.isArray(value)) {
    return { valid: false, errors: ["input must be an object"] };
  }
  const input = value as Record<string, unknown>;
  const errors: string[] = [];
  if (typeof input.incidentId !== "string" || input.incidentId.length < 1 || input.incidentId.length > 128) errors.push("incidentId is required");
  if (!isIncidentStatus(input.incidentStatus)) errors.push("incidentStatus is invalid");
  if (typeof input.createdAt !== "string" || !/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)?Z$/.test(input.createdAt) || !Number.isFinite(Date.parse(input.createdAt))) errors.push("createdAt must be an ISO UTC timestamp");
  if (typeof input.userSelectedLanguage !== "string" || !isLocale(input.userSelectedLanguage)) errors.push("userSelectedLanguage is unsupported");
  if (input.locationSharingStatus !== "shared" && input.locationSharingStatus !== "not_shared") errors.push("locationSharingStatus is invalid");
  const hasLatitude = input.latitude !== undefined;
  const hasLongitude = input.longitude !== undefined;
  if (hasLatitude !== hasLongitude) errors.push("latitude and longitude must be provided together");
  if (hasLatitude && (typeof input.latitude !== "number" || !Number.isFinite(input.latitude) || input.latitude < -90 || input.latitude > 90)) errors.push("latitude is invalid");
  if (hasLongitude && (typeof input.longitude !== "number" || !Number.isFinite(input.longitude) || input.longitude < -180 || input.longitude > 180)) errors.push("longitude is invalid");
  if (input.locationAccuracy !== undefined && (typeof input.locationAccuracy !== "number" || !Number.isFinite(input.locationAccuracy) || input.locationAccuracy < 0)) errors.push("locationAccuracy is invalid");
  if (input.locationSharingStatus === "not_shared" && (hasLatitude || hasLongitude || input.locationAccuracy !== undefined)) errors.push("location cannot be present when sharing is disabled");
  if (input.locationAccuracy !== undefined && !(hasLatitude && hasLongitude)) errors.push("locationAccuracy requires coordinates");
  if (!isNotificationStatus(input.notificationStatus)) errors.push("notificationStatus is invalid");
  if (!isAcknowledgementStatus(input.responderAcknowledgementStatus)) errors.push("responderAcknowledgementStatus is invalid");
  if (input.incidentStatus === "acknowledged" && input.responderAcknowledgementStatus === "not_acknowledged") errors.push("acknowledged incident cannot have a negative acknowledgement status");
  if (input.responderAcknowledgementStatus === "acknowledged" && input.incidentStatus === "open") errors.push("open incident cannot already be acknowledged");
  if (isNotificationStatus(input.notificationStatus) && input.notificationStatus.delivered === "delivered" && input.notificationStatus.sent !== "sent") errors.push("delivery cannot be confirmed unless notification was sent");
  if (typeof input.translateRequested !== "boolean") errors.push("translateRequested must be a boolean");
  return { valid: errors.length === 0, errors };
}

export function buildPrompt(input: EmergencySummaryInput): string {
  // Never send the incident reference, coordinates, or accuracy to Gemini.
  const minimalFacts = {
    incidentStatus: input.incidentStatus,
    createdAt: input.createdAt,
    userSelectedLanguage: input.userSelectedLanguage,
    locationSharingStatus: input.locationSharingStatus,
    notificationSent: input.notificationStatus.sent,
    notificationDelivered: input.notificationStatus.delivered,
    responderAcknowledgementStatus: input.responderAcknowledgementStatus,
  };
  return [
    "Write a short factual emergency update using only the verified JSON values below.",
    "Do not invent an emergency type, danger level, cause, user action, responder action, or arrival of help.",
    "Do not claim anyone was contacted, dispatched, is on the way, or has arrived unless that exact fact appears in the verified data.",
    "Do not infer missing facts. Keep notification sent, notification delivered, and responder acknowledgement separate.",
    "Do not include a person's identity, incident reference, coordinates, or location accuracy.",
    `Write in ${input.userSelectedLanguage}.`,
    input.translateRequested ? "Also provide a translated version of the same factual update in that language." : "translatedMessage must be an empty string.",
    "Return only JSON with summary and translatedMessage string fields.",
    JSON.stringify(minimalFacts),
  ].join("\n");
}

export function buildFallback(input: EmergencySummaryInput): EmergencySummaryResponse {
  const acknowledgement = input.responderAcknowledgementStatus.replaceAll("_", " ");
  const summary = `Incident ${input.incidentStatus}. Notification sent: ${input.notificationStatus.sent}; delivered: ${input.notificationStatus.delivered}. Responder acknowledgement: ${acknowledgement}.`;
  const hasLocation = input.locationSharingStatus === "shared" && input.latitude !== undefined && input.longitude !== undefined;
  return {
    incidentReference: input.incidentId,
    incidentStatus: input.incidentStatus,
    summary,
    createdAt: input.createdAt,
    locationSharingStatus: input.locationSharingStatus,
    ...(hasLocation ? { location: { latitude: input.latitude!, longitude: input.longitude!, ...(input.locationAccuracy === undefined ? {} : { accuracy: input.locationAccuracy }) } } : {}),
    notificationStatus: input.notificationStatus,
    responderAcknowledgementStatus: input.responderAcknowledgementStatus,
    selectedLanguage: input.userSelectedLanguage,
    translatedMessage: "",
    translationStatus: input.translateRequested ? "unavailable" : "not_requested",
    source: "fallback",
  };
}

export function isValidSummary(value: unknown, input: EmergencySummaryInput): value is { summary: string; translatedMessage: string } {
  if (!value || typeof value !== "object" || Array.isArray(value)) return false;
  const output = value as { summary?: unknown; translatedMessage?: unknown };
  if (typeof output.summary !== "string" || output.summary.length < 1 || output.summary.length > 350) return false;
  if (typeof output.translatedMessage !== "string" || output.translatedMessage.length > 350) return false;
  if (input.translateRequested && output.translatedMessage.length === 0) return false;
  return input.translateRequested || output.translatedMessage.length === 0;
}

function isIncidentStatus(value: unknown): value is IncidentStatus {
  return value === "open" || value === "acknowledged" || value === "resolved";
}

function isNotificationStatus(value: unknown): value is EmergencySummaryInput["notificationStatus"] {
  if (!value || typeof value !== "object") return false;
  const status = value as Record<string, unknown>;
  return (status.sent === "sent" || status.sent === "not_sent" || status.sent === "unknown") &&
    (status.delivered === "delivered" || status.delivered === "not_delivered" || status.delivered === "unknown");
}

function isAcknowledgementStatus(value: unknown): value is ResponderAcknowledgementStatus {
  return value === "acknowledged" || value === "not_acknowledged" || value === "unknown";
}
