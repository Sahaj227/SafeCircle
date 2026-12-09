import { HttpsError } from "firebase-functions/v2/https";
import type { EmergencyService } from "../emergency/emergency";
import type { Suggestion } from "./aiTypes";
import { language } from "./aiValidation";

type Incident = Awaited<ReturnType<EmergencyService["getIncident"]>>;

const stateText = {
  ACTIVE: ["Alert active.", "अलर्ट सक्रिय है।"],
  NOTIFICATION_PENDING: ["Notification processing is pending.", "सूचना भेजने की प्रक्रिया लंबित है।"],
  NOTIFIED: ["Alert notifications have been processed.", "अलर्ट की सूचनाएँ संसाधित हुई हैं।"],
  ACKNOWLEDGED: ["An assigned responder acknowledged the alert.", "नियुक्त उत्तरदाता ने अलर्ट की पुष्टि की है।"],
  RESOLVED: ["Incident marked resolved.", "घटना को सुलझा हुआ चिह्नित किया गया है।"],
  CLOSED: ["Incident closed.", "घटना बंद कर दी गई है।"],
} as const;

const noticeText = {
  PENDING: ["Notification delivery is unconfirmed.", "सूचना मिलने की पुष्टि नहीं हुई है।"],
  SENT: ["At least one notification was accepted for sending.", "कम से कम एक सूचना भेजने के लिए स्वीकार की गई।"],
  DELIVERED: ["At least one recipient confirmed receipt.", "कम से कम एक प्राप्तकर्ता ने सूचना मिलने की पुष्टि की।"],
  FAILED: ["Notification dispatch failed.", "सूचना भेजने में विफलता हुई।"],
} as const;

export async function generateEmergencySummary(incident: Incident, requested: unknown, suggest: Suggestion) {
  const locale = language(requested);
  const index = locale === "hi" ? 1 : 0;
  const status = incident.status as keyof typeof stateText;
  const notice = incident.notificationStatus as keyof typeof noticeText;
  const ack = incident.responderAcknowledgementStatus;
  if (!Object.hasOwn(stateText, status) || !Object.hasOwn(noticeText, notice) ||
      (ack !== "WAITING" && ack !== "ACKNOWLEDGED") ||
      (ack === "ACKNOWLEDGED") !== Boolean(incident.acknowledgedBy) ||
      (status === "ACKNOWLEDGED" && ack !== "ACKNOWLEDGED") ||
      (notice === "DELIVERED" && incident.deliveredCount < 1)) {
    throw new HttpsError("failed-precondition", "The incident facts are inconsistent.");
  }
  const parts = [
    stateText[status][index],
    noticeText[notice][index],
    incident.locationSharingStatus === "SHARED"
      ? ["A location fix is shared with authorized responders.", "स्थान की जानकारी अधिकृत उत्तरदाताओं से साझा की गई है।"][index]
      : ["Location sharing is off.", "स्थान साझा करना बंद है।"][index],
  ];
  if (ack === "ACKNOWLEDGED" && status !== "ACKNOWLEDGED") parts.push(stateText.ACKNOWLEDGED[index]);
  const layout = await suggest("For a factual safety summary, choose START_STATUS or START_LOCATION. " +
    "Incident status: " + status + ". Notification status: " + notice + ".");
  if (layout === "START_LOCATION") parts.unshift(parts.splice(2, 1)[0]);
  return {
    incidentId: incident.id, text: parts.join(" "), locale, incidentStatus: status,
    timestamp: incident.updatedAt, locationSharingStatus: incident.locationSharingStatus,
    notificationStatus: notice, responderAcknowledgementStatus: ack,
    locationAccuracy: incident.locationSharingStatus === "SHARED" ? incident.locationAccuracy : null,
    usedFallback: layout !== "START_STATUS" && layout !== "START_LOCATION",
  };
}
