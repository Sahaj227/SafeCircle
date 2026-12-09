import { createHash } from "node:crypto";
import { getFirestore } from "firebase-admin/firestore";
import { HttpsError, onCall } from "firebase-functions/v2/https";
import { defineSecret } from "firebase-functions/params";
import { decideRateLimit } from "./rate_limit.js";
import {
  categorizeCommunitySafetyReport as categorizeReportWithGemini,
  COMMUNITY_REPORT_CATEGORIES,
  MAX_COMMUNITY_REPORT_LENGTH,
  validateCommunityReportRequest,
} from "./community_report_categorizer.js";

const geminiApiKey = defineSecret("GEMINI_API_KEY");
const geminiModel = process.env.GEMINI_MODEL ?? "gemini-2.5-flash";

/** Authenticated callable draft only; this does not persist or publish a report. */
export const categorizeCommunitySafetyReport = onCall(
  { secrets: [geminiApiKey], timeoutSeconds: 15, memory: "256MiB", maxInstances: 10 },
  async (request) => {
    if (!request.auth) throw new HttpsError("unauthenticated", "Sign in required.");
    const validation = validateCommunityReportRequest(request.data);
    if (!validation.valid) {
      throw new HttpsError("invalid-argument", validation.error === "unexpected_fields"
        ? "Only the report text is accepted."
        : `Report must contain 1 to ${MAX_COMMUNITY_REPORT_LENGTH} characters without control characters.`);
    }
    await consumeCommunityReportQuota(request.auth.uid);
    return categorizeReportWithGemini(validation.request, async (systemInstruction, userContent) => {
      const response = await fetch(
        `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(geminiModel)}:generateContent`,
        {
          method: "POST",
          headers: { "content-type": "application/json", "x-goog-api-key": geminiApiKey.value() },
          signal: AbortSignal.timeout(12_000),
          body: JSON.stringify({
            systemInstruction: { parts: [{ text: systemInstruction }] },
            contents: [{ role: "user", parts: [{ text: userContent }] }],
            generationConfig: {
              temperature: 0,
              maxOutputTokens: 80,
              responseMimeType: "application/json",
              responseSchema: {
                type: "OBJECT",
                properties: { category: { type: "STRING", enum: COMMUNITY_REPORT_CATEGORIES } },
                required: ["category"],
              },
            },
          }),
        },
      );
      if (!response.ok) throw new Error("AI categorization unavailable");
      const body: unknown = await response.json();
      if (!body || typeof body !== "object") throw new Error("Invalid AI response");
      const candidates = (body as { candidates?: Array<{ content?: { parts?: Array<{ text?: unknown }> } }> }).candidates;
      const text = candidates?.[0]?.content?.parts?.[0]?.text;
      if (typeof text !== "string") throw new Error("AI response missing category");
      return JSON.parse(text) as unknown;
    });
  },
);

async function consumeCommunityReportQuota(uid: string): Promise<void> {
  const firestore = getFirestore();
  const hashedUid = createHash("sha256").update(uid).digest("hex");
  const rateLimitRef = firestore.collection("_aiCommunityReportRateLimits").doc(hashedUid);
  const nowMs = Date.now();
  await firestore.runTransaction(async (transaction) => {
    const snapshot = await transaction.get(rateLimitRef);
    const data = snapshot.data();
    const state = data && Number.isFinite(data.windowStartedAtMs) && Number.isInteger(data.requestCount)
      ? { windowStartedAtMs: data.windowStartedAtMs as number, requestCount: data.requestCount as number }
      : undefined;
    const decision = decideRateLimit(state, nowMs);
    if (!decision.allowed) throw new HttpsError("resource-exhausted", "Report categorization limit reached. Try again shortly.");
    transaction.set(rateLimitRef, decision.nextState);
  });
}
