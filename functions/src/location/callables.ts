import { HttpsError, onCall } from "firebase-functions/v2/https";
import type { CallableRequest } from "firebase-functions/v2/https";
import type { LocationService } from "./location-service";
import { LocationError } from "./validation";

function authenticatedCallable<T>(handler: (uid: string, data: unknown) => Promise<T>) {
  return onCall(async (request: CallableRequest<unknown>) => {
    if (!request.auth) throw new HttpsError("unauthenticated", "Sign in to continue.");

    try {
      return await handler(request.auth.uid, request.data);
    } catch (error) {
      if (error instanceof LocationError) throw new HttpsError(error.code, error.message);
      // Keep storage details and request coordinates out of callable errors and logs.
      throw new HttpsError("internal", "The location service is temporarily unavailable.");
    }
  });
}

export function createLocationCallables(service: LocationService) {
  return {
    getNearbySafePlaces: authenticatedCallable((_uid, data) => service.getSafePlacesNearby(data)),
    verifySafePlaceQR: authenticatedCallable((_uid, data) => service.verifySafePlaceQR(data)),
    createSafetyReport: authenticatedCallable((uid, data) => service.createSafetyReport(uid, data)),
  };
}
