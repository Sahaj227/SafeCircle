export const SUPPORTED_EMERGENCY_LANGUAGES = ["en", "hi", "ta"] as const;
export type EmergencyLanguage = (typeof SUPPORTED_EMERGENCY_LANGUAGES)[number];
export type EmergencyMessageId = "need_help" | "call_me" | "unsafe";

export interface EmergencyTranslationRequest {
  messageId: EmergencyMessageId;
  sourceLanguage: EmergencyLanguage;
  targetLanguage: EmergencyLanguage;
}

export interface EmergencyTranslationResponse {
  messageId: EmergencyMessageId;
  originalMessage: string;
  translatedMessage: string;
  sourceLanguage: EmergencyLanguage;
  targetLanguage: EmergencyLanguage;
  requiresUserReview: true;
  translationStatus: "translated" | "fallback" | "unchanged";
}

export const EMERGENCY_PHRASES: Record<EmergencyMessageId, Record<EmergencyLanguage, string>> = {
  need_help: {
    en: "I need help now. Please contact me.",
    hi: "मुझे अभी मदद चाहिए। कृपया मुझसे संपर्क करें।",
    ta: "எனக்கு இப்போது உதவி தேவை. தயவுசெய்து என்னைத் தொடர்பு கொள்ளுங்கள்.",
  },
  call_me: {
    en: "Please call me as soon as possible.",
    hi: "कृपया मुझे जल्द से जल्द कॉल करें।",
    ta: "தயவுசெய்து என்னை விரைவில் அழைக்கவும்.",
  },
  unsafe: {
    en: "I do not feel safe. Please stay with me.",
    hi: "मुझे सुरक्षित महसूस नहीं हो रहा है। कृपया मेरे साथ रहें।",
    ta: "எனக்கு பாதுகாப்பாக உணரவில்லை. தயவுசெய்து என்னுடன் இருங்கள்.",
  },
};

export interface TranslationValidation {
  valid: boolean;
  error?: "unsupported_message" | "unsupported_language";
}

export function validateTranslationRequest(value: unknown): TranslationValidation {
  if (!value || typeof value !== "object" || Array.isArray(value)) return { valid: false, error: "unsupported_message" };
  const request = value as Record<string, unknown>;
  if (typeof request.messageId !== "string" || !Object.hasOwn(EMERGENCY_PHRASES, request.messageId)) {
    return { valid: false, error: "unsupported_message" };
  }
  if (!isEmergencyLanguage(request.sourceLanguage) || !isEmergencyLanguage(request.targetLanguage)) {
    return { valid: false, error: "unsupported_language" };
  }
  return { valid: true };
}

export function buildTranslationPrompt(request: EmergencyTranslationRequest): string {
  const originalMessage = EMERGENCY_PHRASES[request.messageId][request.sourceLanguage];
  return [
    "Translate the provided predefined emergency message faithfully.",
    "Return only the translation. Do not explain, add details, change its urgency, or imply it was sent or delivered.",
    "Preserve names, addresses, phone numbers, incident IDs, placeholders, and status codes exactly if present.",
    `Translate from ${languageName(request.sourceLanguage)} to ${languageName(request.targetLanguage)}.`,
    JSON.stringify({ originalMessage }),
  ].join("\n");
}

export function buildTranslationFallback(request: EmergencyTranslationRequest): EmergencyTranslationResponse {
  return {
    messageId: request.messageId,
    originalMessage: EMERGENCY_PHRASES[request.messageId][request.sourceLanguage],
    translatedMessage: EMERGENCY_PHRASES[request.messageId][request.targetLanguage],
    sourceLanguage: request.sourceLanguage,
    targetLanguage: request.targetLanguage,
    requiresUserReview: true,
    translationStatus: request.sourceLanguage === request.targetLanguage ? "unchanged" : "fallback",
  };
}

export function isValidTranslatedMessage(value: unknown, request: EmergencyTranslationRequest): value is string {
  if (typeof value !== "string" || value.trim().length === 0 || value.length > 300) return false;
  if (request.sourceLanguage === request.targetLanguage) return value === EMERGENCY_PHRASES[request.messageId][request.sourceLanguage];
  return true;
}

export async function translateEmergencyMessageWithFallback(
  request: EmergencyTranslationRequest,
  translate: (prompt: string) => Promise<string>,
): Promise<EmergencyTranslationResponse> {
  const fallback = buildTranslationFallback(request);
  if (request.sourceLanguage === request.targetLanguage) return fallback;
  try {
    const translatedMessage = await translate(buildTranslationPrompt(request));
    if (!isValidTranslatedMessage(translatedMessage, request)) return fallback;
    return { ...fallback, translatedMessage, translationStatus: "translated" };
  } catch {
    return fallback;
  }
}

function isEmergencyLanguage(value: unknown): value is EmergencyLanguage {
  return typeof value === "string" && (SUPPORTED_EMERGENCY_LANGUAGES as readonly string[]).includes(value);
}

function languageName(language: EmergencyLanguage): string {
  return { en: "English", hi: "Hindi", ta: "Tamil" }[language];
}
