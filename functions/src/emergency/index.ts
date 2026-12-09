import { onSchedule } from "firebase-functions/v2/scheduler";
import { documentId } from "../data";
import { authenticated } from "../identity/access";
import { object } from "../location/validation";
import type { EmergencyService } from "./emergency";

const id = (data: unknown) => documentId(object(data).incidentId);

export function emergencyFunctions(service: EmergencyService) {
  return {
    createIncident: authenticated((user, data) => service.createIncident(user, data)),
    getIncident: authenticated((user, data) => service.getIncident(user, id(data))),
    acknowledgeIncident: authenticated((user, data) => service.acknowledgeIncident(user, id(data))),
    resolveIncident: authenticated((user, data) => service.resolveIncident(user, id(data))),
    closeIncident: authenticated((user, data) => service.closeIncident(user, id(data))),
    stopSharingLocation: authenticated((user, data) => service.stopSharingLocation(user, id(data))),
    escalateIncidents: onSchedule("every 1 minutes", () => service.runEscalation()),
  };
}
