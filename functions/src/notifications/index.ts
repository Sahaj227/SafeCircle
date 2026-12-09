import { onDocumentCreated } from "firebase-functions/v2/firestore";
import { authenticated } from "../identity/access";
import type { NotificationService } from "./notifications";

export function notificationFunctions(service: NotificationService) {
  return {
    registerNotificationDevice: authenticated((user, data) => service.registerDevice(user.uid, data)),
    getNotificationStatus: authenticated((user, data) => service.getNotificationStatus(user.uid, data)),
    recordNotificationDelivery: authenticated((user, data) => service.recordDelivery(user.uid, data)),
    dispatchNotification: onDocumentCreated("notifications/{notificationId}", (event) =>
      service.sendNotification(event.params.notificationId)),
  };
}
