import type { Auth } from "firebase-admin/auth";
import type { Firestore } from "firebase-admin/firestore";
import { HttpsError } from "firebase-functions/v2/https";
import { documentId, key } from "./data";
import type { EmergencyService } from "./emergency/emergency";
import { authenticated, isDemo } from "./identity/access";
import type { Principal } from "./identity/access";
import type { IdentityService } from "./identity/identity";
import type { LocationService } from "./location";
import { object } from "./location/validation";

const contact: Principal = { uid: "safecircle-demo-contact", email: "contact@example.test", admin: false };
const responder: Principal = { uid: "safecircle-demo-responder", email: "responder@example.test", admin: false };

function requireDemo() {
  if (!isDemo()) throw new HttpsError("permission-denied", "Demo actions require the local demo emulators.");
}

async function ensureAccount(auth: Auth, user: Principal) {
  try { await auth.getUser(user.uid); }
  catch (error) {
    if ((error as { code?: string }).code !== "auth/user-not-found") throw error;
    try { await auth.createUser({ uid: user.uid, email: user.email, emailVerified: true }); }
    catch (creationError) {
      if ((creationError as { code?: string }).code !== "auth/uid-already-exists") throw creationError;
    }
  }
}

export function demoFunctions(db: Firestore, auth: Auth, identity: IdentityService, emergency: EmergencyService, locations: LocationService) {
  return {
    prepareDemo: authenticated(async (user) => {
      requireDemo();
      await identity.requireProfile(user);
      await Promise.all([ensureAccount(auth, contact), ensureAccount(auth, responder)]);
      await identity.registerUser(contact, { displayName: "Demo contact" });
      await identity.registerUser(responder, { displayName: "Demo responder" });
      await identity.registerAsResponder(responder, { optedIn: true });
      await identity.setResponderVerification(responder.uid, true);
      const location = { latitude: 19.076, longitude: 72.8777, capturedAt: new Date().toISOString(), accuracyMeters: 15 };
      await identity.setAvailability(responder, { available: true, consent: true, location });
      const existing = await db.doc("users/" + user.uid + "/emergency_contacts/demo-contact").get();
      if (!existing.exists) {
        await identity.addEmergencyContact(user, {
          contactId: "demo-contact", name: "Demo contact", phoneNumber: "+1 202-555-0104", accountEmail: contact.email,
        });
      }
      const placeId = "demo-library-" + key(user.uid).slice(0, 12);
      const qr = await locations.saveSafePlace({
        place: { id: placeId, name: "Demo campus library", address: "1 Demo Campus Road",
          latitude: location.latitude + 0.001, longitude: location.longitude },
        isApproved: true, qrExpiresAt: new Date(Date.now() + 86_400_000).toISOString(),
      });
      return { location, qrPayload: qr.qrPayload };
    }),
    demoAcknowledge: authenticated(async (user, data) => {
      requireDemo();
      const id = documentId(object(data).incidentId);
      const incident = await emergency.getIncident(user, id);
      if (incident.userId !== user.uid) throw new HttpsError("permission-denied", "Incident owner required.");
      return emergency.acknowledgeIncident(responder, id);
    }),
  };
}
