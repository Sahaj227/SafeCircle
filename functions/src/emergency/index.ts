export {
  DEFAULT_EMERGENCY_SERVICE_CONFIG,
  EmergencyServiceError,
  INCIDENT_EVENT_TYPES,
  INCIDENT_STATES,
} from "./types.js";
export type {
  AcknowledgeIncidentInput,
  CallerAuthContext,
  CloseIncidentInput,
  ConfirmNotificationDeliveryInput,
  CreateIncidentInput,
  EmergencyErrorCode,
  EmergencyIncident,
  EmergencyServiceConfig,
  GetIncidentInput,
  IncidentEvent,
  IncidentEventType,
  IncidentState,
  IncidentWithHistory,
  LocationData,
  ResolveIncidentInput,
  SharedIncidentStatus,
  TriggerEscalationInput,
} from "./types.js";
export type {
  AuthenticatedCaller,
  Clock,
  EmergencyNotificationRequest,
  IdGenerator,
  IdentityServicePort,
  IncidentMutationTransaction,
  IncidentRepository,
  LocationServicePort,
  NearbyEligibleResponder,
  NearbyResponderQuery,
  NotificationDeliveryStatus,
  NotificationDispatchResult,
  NotificationServicePort,
  ResponderEligibility,
} from "./ports.js";
export {
  assertValidIncidentTransition,
  canTransitionIncidentState,
  isIncidentEscalatable,
  toSharedIncidentStatus,
} from "./state_machine.js";
export {
  EmergencyService,
  type EmergencyServiceDependencies,
} from "./emergency_service.js";
export { FirestoreIncidentRepository } from "./firestore_incident_repository.js";
export {
  createEmergencyCallableHandlers,
  type EmergencyCallableHandlers,
} from "./handlers.js";
