# Architecture

SafeCircle uses Flutter repositories for Firebase client access and TypeScript services for backend decisions. Feature widgets use repository methods and Firestore streams. The Functions entry point composes the services.

| Module | Owns |
| --- | --- |
| Identity | Firebase Auth principal, profile, contacts, role verification and responder duty consent |
| Emergency | Incident state machine, idempotency, event history, assignment, escalation, resolution and closure |
| Location | Location validation, exact Haversine filtering, approved safe places and QR credentials |
| Notifications | Transactional alert records, FCM dispatch and recipient acknowledgements of receipt |
| Journey | Foreground location consent, deadlines, check-ins, reminder and optional authorized escalation |
| AI | Reviewed translations, safe message presentation and factual summaries of authorized incident records |
| Safety reports | Staff moderation and privacy-preserving public projections |

## SOS sequence

1. Flutter signs in with Firebase Auth and saves a profile through Identity.
2. Emergency validates the principal and the optional consented location. It asks Identity for linked trusted accounts and Location for verified on-duty candidates.
3. One transaction creates the incident, exclusive active-incident marker, history and notification records. The same request ID returns the same incident. Another request while an incident remains open resumes that incident.
4. The Firestore trigger processes notification records. FCM acceptance and an app-confirmed receipt have separate timestamps. The app watches the incident and its event history under Firestore read rules.
5. A verified, opted-in, assigned responder may acknowledge. One scheduled escalation wave recruits additional candidates if the incident remains eligible. Resolution removes the precise location, and the owner can close the incident.
6. AI loads the authorized incident through Emergency. It formats verified facts and leaves the incident, assignment and notification state to their owning services.

## Controlled local mode

The demo action requires the Functions emulator and a demo- project. Its seeded users and responder availability reside in the local Firebase emulators. The demo makes no external FCM or Gemini calls. The Flutter app marks demo screens and simulated alerts.
