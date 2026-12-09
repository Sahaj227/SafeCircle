import { FieldValue } from "firebase-admin/firestore";
import type { Firestore } from "firebase-admin/firestore";
import { HttpsError } from "firebase-functions/v2/https";
import { documentId, limitPerMinute } from "../data";
import { authenticated, requireAdmin } from "../identity/access";
import type { LocationService, SaveSafePlaceRequest } from "../location";
import { object, requiredText } from "../location/validation";

export function reportingFunctions(db: Firestore, location: LocationService) {
  const reports = db.collection("safety_reports");
  return {
    createSafetyReport: authenticated(async (user, data) => {
      await limitPerMinute(db, user.uid, "safety-report", 4);
      return location.createSafetyReport(user.uid, data);
    }),
    moderateSafetyReport: authenticated(async (user, data) => {
      requireAdmin(user);
      const { reportId, status, publicDescription } = object(data);
      if (status !== "VERIFIED" && status !== "RESOLVED") {
        throw new HttpsError("invalid-argument", "Choose a valid moderation outcome.");
      }
      await reports.doc(documentId(reportId)).update({
        moderationStatus: status.toLowerCase(), publicDescription: requiredText(publicDescription, "Public description", 350),
        moderatedAt: FieldValue.serverTimestamp(),
      });
      return {};
    }),
    listSafetyReports: authenticated(async () => {
      const result = await reports.where("moderationStatus", "in", ["verified", "resolved"]).limit(40).get();
      return { reports: result.docs.map((item) => ({
        id: item.id, description: item.get("publicDescription"), status: String(item.get("moderationStatus")).toUpperCase(),
        category: item.get("category") ?? "OTHER", area: item.get("area") ?? null,
      })) };
    }),
    manageSafePlace: authenticated(async (user, data) => {
      requireAdmin(user);
      return location.saveSafePlace(data as SaveSafePlaceRequest);
    }),
  };
}
