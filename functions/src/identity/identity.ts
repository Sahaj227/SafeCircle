import type { Auth } from "firebase-admin/auth";
import { Timestamp } from "firebase-admin/firestore";
import type { Firestore } from "firebase-admin/firestore";
import { HttpsError } from "firebase-functions/v2/https";
import { documentId, limitPerMinute } from "../data";
import { object, requiredText, validateLocation } from "../location/validation";
import type { Principal } from "./access";

const phonePattern = /^\+?[0-9 ()-]{7,24}$/;

function optionalText(value: unknown, name: string, max: number): string {
  return value === undefined || value === "" ? "" : requiredText(value, name, max);
}

function profileFields(data: unknown) {
  const { displayName, phoneNumber, preferredLocale = "en", emergencyInfo } = object(data);
  const phone = optionalText(phoneNumber, "Phone number", 24);
  if (preferredLocale !== "en" && preferredLocale !== "hi") {
    throw new HttpsError("invalid-argument", "Choose English or Hindi.");
  }
  if (phone && !phonePattern.test(phone)) throw new HttpsError("invalid-argument", "Enter a valid phone number.");
  return {
    displayName: requiredText(displayName, "Name", 80), phoneNumber: phone, preferredLocale,
    emergencyInfo: optionalText(emergencyInfo, "Emergency information", 300),
  };
}

export class IdentityService {
  constructor(private readonly db: Firestore, private readonly auth: Auth) {}

  async registerUser(user: Principal, data: unknown) {
    const values = { ...profileFields(data), email: user.email };
    const ref = this.db.collection("users").doc(user.uid);
    return this.db.runTransaction(async (tx) => {
      const current = await tx.get(ref);
      if (current.exists) return { userId: user.uid, ...current.data() };
      tx.create(ref, values);
      return { userId: user.uid, ...values };
    });
  }

  async getCurrentUser(user: Principal) {
    const profile = await this.db.collection("users").doc(user.uid).get();
    if (!profile.exists) return null;
    return {
      userId: user.uid,
      displayName: String(profile.get("displayName") ?? ""),
      phoneNumber: String(profile.get("phoneNumber") ?? ""),
      email: String(profile.get("email") ?? ""),
      preferredLocale: String(profile.get("preferredLocale") ?? "en"),
      emergencyInfo: String(profile.get("emergencyInfo") ?? ""),
    };
  }

  async requireProfile(user: Principal) {
    if (!await this.getCurrentUser(user)) throw new HttpsError("failed-precondition", "Complete your profile first.");
  }

  async updateProfile(user: Principal, data: unknown) {
    await this.requireProfile(user);
    await this.db.collection("users").doc(user.uid).update(profileFields(data));
    return {};
  }

  private contacts(uid: string) { return this.db.collection("users").doc(uid).collection("emergency_contacts"); }

  async addEmergencyContact(user: Principal, data: unknown) {
    await this.requireProfile(user);
    await limitPerMinute(this.db, user.uid, "save-contact", 10);
    const { contactId, name, phoneNumber, accountEmail } = object(data);
    const contacts = this.contacts(user.uid);
    const ref = contactId === undefined ? contacts.doc() : contacts.doc(documentId(contactId));
    const phone = requiredText(phoneNumber, "Phone number", 24);
    const email = optionalText(accountEmail, "SafeCircle email", 254).toLowerCase();
    if (!phonePattern.test(phone) || (email && (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email) ||
        email === user.email.toLowerCase()))) {
      throw new HttpsError("invalid-argument", "Check the contact phone number and account email.");
    }
    const contact = { name: requiredText(name, "Name", 80), phoneNumber: phone, accountEmail: email };
    await this.db.runTransaction(async (tx) => {
      const existing = await tx.get(contacts.limit(10));
      if (existing.size >= 10 && !existing.docs.some((item) => item.id === ref.id)) {
        throw new HttpsError("failed-precondition", "Your circle can have up to 10 contacts.");
      }
      tx.set(ref, contact);
    });
    return { id: ref.id, ...contact };
  }

  async removeEmergencyContact(user: Principal, data: unknown) {
    await this.contacts(user.uid).doc(documentId(object(data).contactId)).delete();
    return {};
  }

  async trustedRecipients(uid: string): Promise<string[]> {
    const contacts = await this.contacts(uid).limit(10).get();
    const emails = Array.from(new Set(contacts.docs.map((contact) => contact.get("accountEmail"))
      .filter((email): email is string => typeof email === "string" && email.length > 0)));
    if (!emails.length) return [];
    const { users } = await this.auth.getUsers(emails.map((email) => ({ email })));
    return users.filter((user) => user.emailVerified && !user.disabled && user.uid !== uid).map((user) => user.uid);
  }

  async registerAsResponder(user: Principal, data: unknown) {
    const { optedIn } = object(data);
    if (typeof optedIn !== "boolean") throw new HttpsError("invalid-argument", "Choose an opt-in setting.");
    const responder = this.db.collection("responders").doc(user.uid);
    await this.db.runTransaction(async (tx) => {
      const current = await tx.get(responder);
      if (!current.exists) tx.create(responder, { isOptedIn: optedIn, isVerified: false, isAvailable: false });
      else if (optedIn) tx.update(responder, { isOptedIn: true });
      else tx.update(responder, { isOptedIn: false, isAvailable: false });
      if (!optedIn) tx.delete(this.db.collection("responder_availability").doc(user.uid));
    });
    return this.getResponderVerificationStatus(user);
  }

  async setResponderVerification(uid: string, verified: boolean) {
    const responder = this.db.collection("responders").doc(uid);
    await this.db.runTransaction(async (tx) => {
      const current = await tx.get(responder);
      if (!current.exists) throw new HttpsError("not-found", "Responder registration is required.");
      tx.update(responder, verified ? { isVerified: true } : { isVerified: false, isAvailable: false });
      if (!verified) tx.delete(this.db.collection("responder_availability").doc(uid));
    });
    return {};
  }

  async getResponderVerificationStatus(user: Principal) {
    const record = await this.db.collection("responders").doc(user.uid).get();
    return {
      registered: record.exists, isVerified: record.get("isVerified") === true,
      isOptedIn: record.get("isOptedIn") === true, isAvailable: record.get("isAvailable") === true,
    };
  }

  async setAvailability(user: Principal, data: unknown) {
    const { available, consent, location } = object(data);
    if (typeof available !== "boolean") throw new HttpsError("invalid-argument", "Choose availability.");
    if (available && consent !== true) throw new HttpsError("permission-denied", "Location consent is required.");
    const fix = available ? validateLocation(location) : null;
    const responder = this.db.collection("responders").doc(user.uid);
    const duty = this.db.collection("responder_availability").doc(user.uid);
    await this.db.runTransaction(async (tx) => {
      const record = await tx.get(responder);
      if (!record.exists || (available && (record.get("isVerified") !== true || record.get("isOptedIn") !== true))) {
        throw new HttpsError("permission-denied", "An opted-in, verified responder is required.");
      }
      tx.update(responder, { isAvailable: available });
      if (!fix) {
        tx.delete(duty);
      } else {
        const now = Date.now();
        const capturedAt = Math.min(Date.parse(fix.capturedAt), now);
        if (now - capturedAt > 120_000) throw new HttpsError("invalid-argument", "Request a fresh position.");
        tx.set(duty, {
          latitude: fix.latitude, longitude: fix.longitude, capturedAt: Timestamp.fromMillis(capturedAt),
          consentExpiresAt: Timestamp.fromMillis(now + 900_000), locationSharingConsented: true,
        });
      }
    });
    return this.getResponderVerificationStatus(user);
  }
}
