import { HttpsError } from "firebase-functions/v2/https";
import type { Category, Language } from "./aiTypes";

export function language(value: unknown): Language {
  if (value !== "en" && value !== "hi") throw new HttpsError("invalid-argument", "Choose English or Hindi.");
  return value;
}

export function category(value: unknown): Category {
  if (value !== "UNSAFE" && value !== "MEDICAL" && value !== "OTHER") {
    throw new HttpsError("invalid-argument", "Choose a supported category.");
  }
  return value;
}

export function message(value: unknown): string {
  if (typeof value !== "string" || !value.trim() || value.length > 600) {
    throw new HttpsError("invalid-argument", "Enter a message of 1 to 600 characters.");
  }
  return value;
}
