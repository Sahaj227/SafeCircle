import type { Firestore } from "firebase-admin/firestore";
import { defineSecret } from "firebase-functions/params";
import { documentId, limitPerMinute } from "../data";
import type { EmergencyService } from "../emergency/emergency";
import { authenticated, isDemo } from "../identity/access";
import { object } from "../location/validation";
import { formatEmergencyMessage } from "./messageFormatter";
import { translateEmergencyMessage } from "./translation";
import { generateEmergencySummary } from "./emergencySummary";
import { HttpsError } from "firebase-functions/v2/https";
import { isLiveAlert } from "../emergency/live-alert";
import { language } from "./aiValidation";
import { situationQuestion } from "./situation";

const geminiKey = defineSecret("GEMINI_API_KEY");

export function aiFunctions(db: Firestore, emergency: EmergencyService) {
  const useGemini = !isDemo();
  const options = { secrets: useGemini ? [geminiKey] : [] };
  async function suggest(instruction: string): Promise<string | undefined> {
    if (!useGemini) return;
    const model = process.env.GEMINI_MODEL ?? "gemini-3.5-flash-lite";
    if (!/^[a-z0-9.-]+$/.test(model)) return;
    try {
      const apiKey = geminiKey.value();
      if (!apiKey) return;
      const response = await fetch("https://generativelanguage.googleapis.com/v1beta/models/" + model + ":generateContent", {
        method: "POST",
        headers: { "Content-Type": "application/json", "x-goog-api-key": apiKey },
        body: JSON.stringify({ contents: [{ parts: [{ text: instruction }] }], generationConfig: { maxOutputTokens: 100 } }),
        signal: AbortSignal.timeout(5000),
      });
      if (!response.ok) return;
      const body = await response.json() as { candidates?: { content?: { parts?: { text?: string }[] } }[] };
      return body.candidates?.[0]?.content?.parts?.[0]?.text?.trim();
    } catch {
      return undefined;
    }
  }

  return {
    nextSituationQuestion: authenticated(async (user, data) => {
      const { incidentId, step, locale, topic } = object(data);
      if (typeof step !== "number" || !Number.isInteger(step) || step < 0 || step > 2) {
        throw new HttpsError("invalid-argument", "Invalid question step.");
      }
      const incident = await emergency.getIncident(user, documentId(incidentId));
      if (incident.userId !== user.uid || !isLiveAlert(incident.status)) {
        throw new HttpsError("permission-denied", "An active alert you own is required.");
      }
      await limitPerMinute(db, user.uid, "situation-question", 6);
      const category = topic === "MEDICAL" || topic === "ACCESS" || topic === "SAFETY" ? topic : "GENERAL";
      return situationQuestion(language(locale), step, incident.locationSharingStatus === "SHARED", suggest, category);
    }, options),
    translateEmergencyMessage: authenticated(async (user, data) => {
      await limitPerMinute(db, user.uid, "ai", 8);
      return translateEmergencyMessage(data, suggest);
    }, options),
    formatEmergencyMessage: authenticated(async (user, data) => {
      await limitPerMinute(db, user.uid, "ai", 8);
      return formatEmergencyMessage(data, suggest);
    }, options),
    generateEmergencySummary: authenticated(async (user, data) => {
      const { incidentId, locale } = object(data);
      await limitPerMinute(db, user.uid, "ai", 8);
      return generateEmergencySummary(await emergency.getIncident(user, documentId(incidentId)), locale, suggest);
    }, options),
  };
}
