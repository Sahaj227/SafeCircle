import { HttpsError } from "firebase-functions/v2/https";
import { documentId } from "../data";
import { object } from "../location/validation";
import { authenticated, requireAdmin } from "./access";
import type { IdentityService } from "./identity";

export function identityCallables(service: IdentityService) {
  return {
    registerUser: authenticated((user, args) => service.registerUser(user, args)),
    getCurrentUser: authenticated((user) => service.getCurrentUser(user)),
    updateProfile: authenticated((user, args) => service.updateProfile(user, args)),
    addEmergencyContact: authenticated((user, args) => service.addEmergencyContact(user, args)),
    removeEmergencyContact: authenticated((user, args) => service.removeEmergencyContact(user, args)),
    registerAsResponder: authenticated((user, args) => service.registerAsResponder(user, args)),
    getResponderVerificationStatus: authenticated((user) => service.getResponderVerificationStatus(user)),
    setResponderAvailability: authenticated((user, args) => service.setAvailability(user, args)),
    verifyResponder: authenticated(async (user, args) => {
      requireAdmin(user);
      const { responderId, verified } = object(args);
      if (typeof verified !== "boolean") throw new HttpsError("invalid-argument", "Verification decision required.");
      const target = documentId(responderId);
      if (target === user.uid) throw new HttpsError("permission-denied", "Another staff member must review your application.");
      return service.setResponderVerification(target, verified);
    }),
  };
}
