import { HttpsError } from "firebase-functions/v2/https";
import { object } from "../location/validation";
import { phrases } from "./aiFallbacks";
import type { Suggestion } from "./aiTypes";
import { language, message } from "./aiValidation";

export async function translateEmergencyMessage(data: unknown, suggest: Suggestion) {
  const payload = object(data);
  const originalMessage = message(payload.message);
  const sourceLanguage = language(payload.sourceLanguage);
  const targetLanguage = language(payload.targetLanguage);
  const phrase = phrases.find((item) => item[sourceLanguage] === originalMessage.trim());
  if (!phrase) throw new HttpsError("invalid-argument", "Choose a predefined emergency message.");
  const translatedMessage = phrase[targetLanguage];
  if (sourceLanguage === targetLanguage) {
    return { originalMessage, translatedMessage, sourceLanguage, targetLanguage, usedFallback: false };
  }
  const candidate = await suggest("Translate the predefined phrase " + JSON.stringify(phrase[sourceLanguage]) +
    " from " + sourceLanguage + " to " + targetLanguage + ". Return only the translation.");
  return { originalMessage, translatedMessage, sourceLanguage, targetLanguage,
    usedFallback: candidate?.trim() !== translatedMessage };
}
