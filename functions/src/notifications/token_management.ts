import { createHash } from "node:crypto";
import { FieldValue, getFirestore } from "firebase-admin/firestore";
import { HttpsError } from "firebase-functions/v2/https";
import type { DevicePlatform } from "./models.js";

export interface RegisterDeviceTokenRequest {
  token: string;
  platform: DevicePlatform;
}

export const MAX_DEVICE_TOKENS_PER_USER = 10;

export function validateDeviceTokenRequest(value: unknown): value is RegisterDeviceTokenRequest {
  if (!value || typeof value !== "object" || Array.isArray(value)) return false;
  const request = value as Record<string, unknown>;
  return typeof request.token === "string" && request.token.length >= 20 && request.token.length <= 4096 &&
    request.token.trim() === request.token && !/[\u0000-\u001F\u007F]/.test(request.token) &&
    (request.platform === "android" || request.platform === "ios");
}

export function hashDeviceToken(token: string): string {
  return createHash("sha256").update(token).digest("hex");
}

/** Stores one FCM token for the authenticated user, moving it off any previous account. */
export async function registerDeviceToken(userId: string, request: RegisterDeviceTokenRequest): Promise<void> {
  const firestore = getFirestore();
  const tokenHash = hashDeviceToken(request.token);
  const ownerRef = firestore.collection("fcm_token_owners").doc(tokenHash);
  const userTokenCollection = firestore.collection("users").doc(userId).collection("notification_tokens");
  const newTokenRef = userTokenCollection.doc(tokenHash);
  await firestore.runTransaction(async (transaction) => {
    const [ownerSnapshot, existingTokenSnapshot, userTokensSnapshot] = await Promise.all([
      transaction.get(ownerRef),
      transaction.get(newTokenRef),
      transaction.get(userTokenCollection),
    ]);
    if (!existingTokenSnapshot.exists && userTokensSnapshot.size >= MAX_DEVICE_TOKENS_PER_USER) {
      throw new HttpsError("resource-exhausted", "This account has reached its registered-device limit.");
    }
    const previousOwner = ownerSnapshot.data()?.userId;
    if (typeof previousOwner === "string" && previousOwner !== userId) {
      const previousTokenRef = firestore.collection("users").doc(previousOwner).collection("notification_tokens").doc(tokenHash);
      transaction.delete(previousTokenRef);
    }
    transaction.set(ownerRef, { userId, updatedAt: FieldValue.serverTimestamp() });
    transaction.set(newTokenRef, {
      token: request.token,
      platform: request.platform,
      createdAt: existingTokenSnapshot.data()?.createdAt ?? FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });
  });
}

/** A user can remove only their own token registration. */
export async function unregisterDeviceToken(userId: string, token: string): Promise<void> {
  if (typeof token !== "string" || token.length < 20 || token.length > 4096 || token.trim() !== token) {
    throw new HttpsError("invalid-argument", "A valid device token is required.");
  }
  const firestore = getFirestore();
  const tokenHash = hashDeviceToken(token);
  const ownerRef = firestore.collection("fcm_token_owners").doc(tokenHash);
  const userTokenRef = firestore.collection("users").doc(userId).collection("notification_tokens").doc(tokenHash);
  await firestore.runTransaction(async (transaction) => {
    const ownerSnapshot = await transaction.get(ownerRef);
    if (ownerSnapshot.data()?.userId === userId) transaction.delete(ownerRef);
    transaction.delete(userTokenRef);
  });
}
