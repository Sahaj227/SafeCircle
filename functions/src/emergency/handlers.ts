import {
  CallableFunction,
  CallableRequest,
  HttpsError,
  onCall,
} from "firebase-functions/v2/https";

import { EmergencyService } from "./emergency_service.js";
import {
  AcknowledgeIncidentInput,
  CallerAuthContext,
  CloseIncidentInput,
  CreateIncidentInput,
  EmergencyIncident,
  EmergencyServiceError,
  GetIncidentInput,
  IncidentWithHistory,
  ResolveIncidentInput,
  TriggerEscalationInput,
} from "./types.js";

export interface EmergencyCallableHandlers {
  createIncident: CallableFunction<CreateIncidentInput, Promise<EmergencyIncident>>;
  getIncident: CallableFunction<GetIncidentInput, Promise<IncidentWithHistory>>;
  acknowledgeIncident: CallableFunction<
    AcknowledgeIncidentInput,
    Promise<Record<string, never>>
  >;
  resolveIncident: CallableFunction<
    ResolveIncidentInput,
    Promise<Record<string, never>>
  >;
  closeIncident: CallableFunction<
    CloseIncidentInput,
    Promise<Record<string, never>>
  >;
  triggerEscalation: CallableFunction<
    TriggerEscalationInput,
    Promise<EmergencyIncident>
  >;
}

/**
 * Builds Firebase v2 `onCall` handlers backed by an `EmergencyService` instance.
 * Exported via `functions/src/index.ts` by the integration owner (Person 4).
 */
export function createEmergencyCallableHandlers(
  service: EmergencyService
): EmergencyCallableHandlers {
  return {
    createIncident: onCall<CreateIncidentInput>(async (request) =>
      executeWithErrorMapping(() =>
        service.createIncident(toAuthContext(request), request.data)
      )
    ),
    getIncident: onCall<GetIncidentInput>(async (request) =>
      executeWithErrorMapping(() =>
        service.getIncident(toAuthContext(request), request.data)
      )
    ),
    acknowledgeIncident: onCall<AcknowledgeIncidentInput>(async (request) =>
      executeWithErrorMapping(async () => {
        await service.acknowledgeIncident(toAuthContext(request), request.data);
        return {};
      })
    ),
    resolveIncident: onCall<ResolveIncidentInput>(async (request) =>
      executeWithErrorMapping(async () => {
        await service.resolveIncident(toAuthContext(request), request.data);
        return {};
      })
    ),
    closeIncident: onCall<CloseIncidentInput>(async (request) =>
      executeWithErrorMapping(async () => {
        await service.closeIncident(toAuthContext(request), request.data);
        return {};
      })
    ),
    triggerEscalation: onCall<TriggerEscalationInput>(async (request) =>
      executeWithErrorMapping(() =>
        service.triggerEscalation(toAuthContext(request), request.data)
      )
    ),
  };
}

function toAuthContext<T>(request: CallableRequest<T>): CallerAuthContext {
  return {
    uid: request.auth?.uid,
    tokenClaims: request.auth?.token as Record<string, unknown> | undefined,
  };
}

async function executeWithErrorMapping<T>(fn: () => Promise<T>): Promise<T> {
  try {
    return await fn();
  } catch (error) {
    if (error instanceof EmergencyServiceError) {
      throw new HttpsError(error.code, error.message);
    }
    throw error;
  }
}
