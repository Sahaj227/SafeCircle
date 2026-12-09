import { object } from "../location/validation";
import type { Suggestion } from "./aiTypes";
import { category, language, message } from "./aiValidation";

export async function formatEmergencyMessage(data: unknown, suggest: Suggestion) {
  const payload = object(data);
  const originalMessage = message(payload.message);
  const locale = language(payload.language);
  const kind = category(payload.emergencyCategory);
  // Gemini chooses presentation from safe metadata. The user's words stay local to this function.
  const multipleLines = /\r?\n/.test(originalMessage);
  const layout = await suggest("Choose a plain-text presentation for a short emergency note in language " +
    locale + ". Includes line breaks: " + String(multipleLines) + ". Respond only COMPACT or KEEP.");
  const usedFallback = layout !== "COMPACT" && layout !== "KEEP";
  const formattedMessage = layout === "COMPACT"
    ? originalMessage.trim().replace(/[ \t]{2,}/g, " ").replace(/(?:\r?\n){3,}/g, "\n\n")
    : originalMessage;
  return { originalMessage, formattedMessage, language: locale, category: kind, usedFallback };
}
