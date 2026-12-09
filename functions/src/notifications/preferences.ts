import { FieldValue, getFirestore } from "firebase-admin/firestore";
import { HttpsError } from "firebase-functions/v2/https";

export interface UpdateNotificationPreferencesRequest {
  sosAlertsEnabled: boolean;
  trustedContactAlertsEnabled: boolean;
  responderAlertsEnabled: boolean;
  escalationAlertsEnabled: boolean;
}

export function validateNotificationPreferences(value: unknown): value is UpdateNotificationPreferencesRequest {
  if (!value || typeof value !== "object" || Array.isArray(value)) return false;
  const data = value as Record<string, unknown>;
  const allowed = ["sosAlertsEnabled", "trustedContactAlertsEnabled", "responderAlertsEnabled", "escalationAlertsEnabled"];
  return Object.keys(data).every((key) => allowed.includes(key)) && allowed.every((key) => typeof data[key] === "boolean");
}

/** Preferences are writable only for the signed-in account. */
export async function saveNotificationPreferences(userId: string, preferences: UpdateNotificationPreferencesRequest): Promise<void> {
  if (!validateNotificationPreferences(preferences)) throw new HttpsError("invalid-argument", "All notification preferences must be boolean values.");
  await getFirestore().collection("users").doc(userId).collection("notification_preferences").doc("sos").set({
    ...preferences,
    updatedAt: FieldValue.serverTimestamp(),
  }, { merge: true });
}
