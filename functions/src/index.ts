import { initializeApp } from "firebase-admin/app";
import { createHash } from "node:crypto";
import { getFirestore, Timestamp } from "firebase-admin/firestore";
import { HttpsError, onCall, onRequest } from "firebase-functions/v2/https";
import { defineSecret } from "firebase-functions/params";
import {
  buildFallback,
  buildPrompt,
  isLocale,
  isValidSummary,
  validateSummaryInput,
  type EmergencySummaryInput,
  type EmergencySummaryRequest,
} from "./ai/summary.js";
import {
  SUPPORTED_EMERGENCY_LANGUAGES,
  translateEmergencyMessageWithFallback,
  validateTranslationRequest,
  type EmergencyTranslationRequest,
} from "./ai/translation.js";
import {
  formatEmergencyMessage as formatEmergencyMessageWithAi,
  validateFormatterRequest,
  type EmergencyMessageFormatRequest,
} from "./ai/formatter.js";
import { decideRateLimit } from "./ai/rate_limit.js";

export { categorizeCommunitySafetyReport } from "./ai/community_report_callable.js";

initializeApp();

const geminiApiKey = defineSecret("GEMINI_API_KEY");
const GEMINI_MODEL = process.env.GEMINI_MODEL ?? "gemini-2.5-flash";

export const health = onRequest((_request, response) => {
  response.status(200).json({ status: "ok" });
});

export {
  onIncidentAssignmentUpdatedSendNotifications,
  onIncidentCreatedSendNotifications,
  processSosNotificationEscalations,
  registerNotificationToken,
  updateNotificationPreferences,
  unregisterNotificationToken,
} from "./notifications/index.js";

export const generateEmergencySummary = onCall(
  { secrets: [geminiApiKey], timeoutSeconds: 20, memory: "256MiB" },
  async (request) => {
    if (!request.auth) throw new HttpsError("unauthenticated", "Sign in required.");
    const data = request.data as Partial<EmergencySummaryRequest> | undefined;
    const incidentId = data?.incidentId;
    const locale = data?.locale;
    const includeLocation = data?.includeLocation === true;
    const translateRequested = data?.translate === true;
    if (
      typeof incidentId !== "string" ||
      incidentId.length < 1 || incidentId.length > 128 ||
      typeof locale !== "string" || !isLocale(locale) ||
      (data?.includeLocation !== undefined && typeof data.includeLocation !== "boolean") ||
      (data?.translate !== undefined && typeof data.translate !== "boolean")
    ) {
      throw new HttpsError("invalid-argument", "A valid incidentId, locale, and location choice are required.");
    }

    const snapshot = await getFirestore().collection("incidents").doc(incidentId).get();
    if (!snapshot.exists) throw new HttpsError("not-found", "Incident not found.");
    const incident = snapshot.data();
    if (!incident) throw new HttpsError("not-found", "Incident not found.");
    const isOwner = incident.userId === request.auth.uid;
    const isAssignedResponder = Array.isArray(incident.assignedResponderIds) &&
      incident.assignedResponderIds.includes(request.auth.uid);
    if (!isOwner && !isAssignedResponder) {
      throw new HttpsError("permission-denied", "You cannot view this incident.");
    }
    if (includeLocation && !isOwner) {
      throw new HttpsError("permission-denied", "Only the incident owner can approve location sharing.");
    }
    if (!isValidStatus(incident.status) || !(incident.createdAt instanceof Timestamp)) {
      throw new HttpsError("failed-precondition", "Incident data is incomplete.");
    }

    const location = includeLocation ? readLocation(incident.location) : undefined;
    const input: EmergencySummaryInput = {
      incidentId,
      incidentStatus: incident.status,
      createdAt: incident.createdAt.toDate().toISOString(),
      userSelectedLanguage: locale,
      locationSharingStatus: includeLocation ? "shared" : "not_shared",
      ...(location ? location : {}),
      notificationStatus: { sent: "unknown", delivered: "unknown" },
      responderAcknowledgementStatus: incident.acknowledgedBy
        ? "acknowledged"
        : incident.status === "open" ? "not_acknowledged" : "unknown",
      translateRequested,
    };
    const validation = validateSummaryInput(input);
    if (!validation.valid) {
      throw new HttpsError("failed-precondition", "Incident data cannot produce a consistent summary.");
    }
    const fallback = buildFallback(input);

    try {
      const text = await generateWithGemini(input, geminiApiKey.value());
      const parsed: unknown = JSON.parse(text);
      if (!isValidSummary(parsed, input)) throw new Error("Gemini response failed validation");
      return {
        ...fallback,
        summary: parsed.summary,
        translatedMessage: parsed.translatedMessage,
        translationStatus: translateRequested ? "translated" : "not_requested",
        source: "gemini",
      };
    } catch (error) {
      // Do not log prompts, location, API responses, or the secret.
      console.warn("Emergency summary used deterministic fallback", error instanceof Error ? error.name : "unknown");
      return { ...fallback, source: "fallback" };
    }
  },
);

export const translateEmergencyMessage = onCall(
  { secrets: [geminiApiKey], timeoutSeconds: 15, memory: "256MiB" },
  async (request) => {
    if (!request.auth) throw new HttpsError("unauthenticated", "Sign in required.");
    const data = request.data as Partial<EmergencyTranslationRequest> | undefined;
    const validation = validateTranslationRequest(data);
    if (!validation.valid) {
      const supported = SUPPORTED_EMERGENCY_LANGUAGES.join(", ");
      const reason = validation.error === "unsupported_language"
        ? `Supported languages: ${supported}.`
        : "Choose a predefined emergency message.";
      throw new HttpsError("invalid-argument", reason);
    }
    const translationRequest = data as EmergencyTranslationRequest;
    return translateEmergencyMessageWithFallback(translationRequest, (prompt) => translateWithGemini(prompt, geminiApiKey.value()));
  },
);

export const formatEmergencyMessage = onCall(
  { secrets: [geminiApiKey], timeoutSeconds: 20, memory: "256MiB", maxInstances: 10 },
  async (request) => {
    if (!request.auth) throw new HttpsError("unauthenticated", "Sign in required.");
    const validation = validateFormatterRequest(request.data);
    if (!validation.valid) {
      const reason = validation.error === "unsupported_language"
        ? "Supported languages are en, hi, and ta."
        : validation.error === "invalid_category"
          ? "The selected emergency category is invalid."
          : "Message must contain 1 to 500 characters without control characters.";
      throw new HttpsError("invalid-argument", reason);
    }
    const formatterRequest = request.data as EmergencyMessageFormatRequest;
    await consumeFormatterQuota(request.auth.uid);
    return formatEmergencyMessageWithAi(formatterRequest, async (systemInstruction, userContent) => {
      const text = await formatWithGemini(systemInstruction, userContent, geminiApiKey.value());
      return JSON.parse(text) as unknown;
    });
  },
);

async function consumeFormatterQuota(uid: string): Promise<void> {
  const firestore = getFirestore();
  const hashedUid = createHash("sha256").update(uid).digest("hex");
  const rateLimitRef = firestore.collection("_aiRateLimits").doc(hashedUid);
  const nowMs = Date.now();
  await firestore.runTransaction(async (transaction) => {
    const snapshot = await transaction.get(rateLimitRef);
    const data = snapshot.data();
    const state = data && Number.isFinite(data.windowStartedAtMs) && Number.isInteger(data.requestCount)
      ? { windowStartedAtMs: data.windowStartedAtMs as number, requestCount: data.requestCount as number }
      : undefined;
    const decision = decideRateLimit(state, nowMs);
    if (!decision.allowed) {
      throw new HttpsError("resource-exhausted", "Formatter limit reached. Try again shortly.");
    }
    transaction.set(rateLimitRef, decision.nextState);
  });
}

function isValidStatus(value: unknown): value is "open" | "acknowledged" | "resolved" {
  return value === "open" || value === "acknowledged" || value === "resolved";
}

function readLocation(value: unknown): Pick<EmergencySummaryInput, "latitude" | "longitude" | "locationAccuracy"> | undefined {
  if (!value || typeof value !== "object") return undefined;
  const location = value as Record<string, unknown>;
  if (typeof location.latitude !== "number" || typeof location.longitude !== "number") return undefined;
  if (location.latitude < -90 || location.latitude > 90 || location.longitude < -180 || location.longitude > 180) return undefined;
  const result: Pick<EmergencySummaryInput, "latitude" | "longitude" | "locationAccuracy"> = {
    latitude: location.latitude,
    longitude: location.longitude,
  };
  if (typeof location.accuracyMeters === "number" && Number.isFinite(location.accuracyMeters) && location.accuracyMeters >= 0) {
    result.locationAccuracy = location.accuracyMeters;
  }
  return result;
}

async function generateWithGemini(input: EmergencySummaryInput, apiKey: string): Promise<string> {
  if (!apiKey) throw new Error("Gemini API key is not configured");
  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), 12_000);
  try {
    const response = await fetch(
      `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(GEMINI_MODEL)}:generateContent`,
      {
        method: "POST",
        headers: { "content-type": "application/json", "x-goog-api-key": apiKey },
        signal: controller.signal,
        body: JSON.stringify({
          contents: [{ role: "user", parts: [{ text: buildPrompt(input) }] }],
          generationConfig: {
            temperature: 0,
            responseMimeType: "application/json",
            responseSchema: {
              type: "OBJECT",
              properties: {
                summary: { type: "STRING" },
                translatedMessage: { type: "STRING" },
              },
              required: ["summary", "translatedMessage"],
            },
          },
        }),
      },
    );
    if (!response.ok) throw new Error(`Gemini returned HTTP ${response.status}`);
    const body: unknown = await response.json();
    if (!body || typeof body !== "object") throw new Error("Gemini returned an invalid response");
    const candidates = (body as { candidates?: Array<{ content?: { parts?: Array<{ text?: unknown }> } }> }).candidates;
    const text = candidates?.[0]?.content?.parts?.[0]?.text;
    if (typeof text !== "string") throw new Error("Gemini returned no structured output");
    return text;
  } finally {
    clearTimeout(timeout);
  }
}

async function translateWithGemini(prompt: string, apiKey: string): Promise<string> {
  if (!apiKey) throw new Error("Gemini API key is not configured");
  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), 10_000);
  try {
    const response = await fetch(
      `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(GEMINI_MODEL)}:generateContent`,
      {
        method: "POST",
        headers: { "content-type": "application/json", "x-goog-api-key": apiKey },
        signal: controller.signal,
        body: JSON.stringify({
          contents: [{ role: "user", parts: [{ text: prompt }] }],
          generationConfig: { temperature: 0, maxOutputTokens: 160 },
        }),
      },
    );
    if (!response.ok) throw new Error(`Gemini returned HTTP ${response.status}`);
    const body: unknown = await response.json();
    if (!body || typeof body !== "object") throw new Error("Gemini returned an invalid response");
    const candidates = (body as { candidates?: Array<{ content?: { parts?: Array<{ text?: unknown }> } }> }).candidates;
    const text = candidates?.[0]?.content?.parts?.[0]?.text;
    if (typeof text !== "string") throw new Error("Gemini returned no translation");
    return text.trim();
  } finally {
    clearTimeout(timeout);
  }
}

async function formatWithGemini(systemInstruction: string, userContent: string, apiKey: string): Promise<string> {
  if (!apiKey) throw new Error("Gemini API key is not configured");
  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), 12_000);
  try {
    const response = await fetch(
      `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(GEMINI_MODEL)}:generateContent`,
      {
        method: "POST",
        headers: { "content-type": "application/json", "x-goog-api-key": apiKey },
        signal: controller.signal,
        body: JSON.stringify({
          systemInstruction: { parts: [{ text: systemInstruction }] },
          contents: [{ role: "user", parts: [{ text: userContent }] }],
          generationConfig: {
            temperature: 0,
            maxOutputTokens: 220,
            responseMimeType: "application/json",
            responseSchema: {
              type: "OBJECT",
              properties: { formattedMessage: { type: "STRING" } },
              required: ["formattedMessage"],
            },
          },
        }),
      },
    );
    if (!response.ok) throw new Error(`Gemini returned HTTP ${response.status}`);
    const body: unknown = await response.json();
    if (!body || typeof body !== "object") throw new Error("Gemini returned an invalid response");
    const candidates = (body as { candidates?: Array<{ content?: { parts?: Array<{ text?: unknown }> } }> }).candidates;
    const text = candidates?.[0]?.content?.parts?.[0]?.text;
    if (typeof text !== "string") throw new Error("Gemini returned no formatted message");
    return text;
  } finally {
    clearTimeout(timeout);
  }
}
