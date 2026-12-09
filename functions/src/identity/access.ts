import { HttpsError, onCall } from "firebase-functions/v2/https";
import type { CallableOptions } from "firebase-functions/v2/https";
import { LocationError } from "../location/validation";

export interface Principal { uid: string; email: string; admin: boolean }

export function authenticated<T>(handler: (user: Principal, data: unknown) => Promise<T>, options: CallableOptions = {}) {
  return onCall(options, async (request) => {
    if (!request.auth) throw new HttpsError("unauthenticated", "Sign in to continue.");
    const { uid, token } = request.auth;
    try {
      return await handler({ uid, email: token.email ?? "", admin: token.safeCircleAdmin === true }, request.data);
    } catch (error) {
      if (error instanceof LocationError) throw new HttpsError(error.code, error.message);
      if (error instanceof HttpsError) throw error;
      throw new HttpsError("internal", "SafeCircle is temporarily unavailable. Try again.");
    }
  });
}

export function requireAdmin(user: Principal): void {
  if (!user.admin) throw new HttpsError("permission-denied", "Staff access is required.");
}

export function isDemo(): boolean {
  return process.env.FUNCTIONS_EMULATOR === "true" && (process.env.GCLOUD_PROJECT ?? "").startsWith("demo-");
}
