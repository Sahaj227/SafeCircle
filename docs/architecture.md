# Architecture

This monorepo contains the SafeCircle Flutter app and the TypeScript source for its Firebase Cloud Functions. Use the [ownership map](../README.md#workstreams) to choose your feature folders and branch.

## Flutter

- `lib/app/` owns startup composition, routes and theme. The integration owner wires in feature screens and concrete repositories here as they land.
- `lib/features/<feature>/` holds feature-owned screen, widget, repository, model and service code. Pass repositories and services into screens or controllers through constructors so each workstream can use fakes in its own tests.
- `lib/data/models/` holds the canonical models shared by multiple features. Emergency and Responder share `Incident`. Emergency and Location share `LocationData`. Feature-only models live with their feature.
- `lib/data/repositories/`, `lib/data/datasources/` and `lib/core/` are available for code with multiple consumers. Keep Firebase SDK calls inside adapters and keep widget code on the Dart interfaces.
- `lib/firebase/` connects the optional emulator services before the app starts. The default startup works without Firebase credentials or networking.

## Firebase

```text
Flutter feature UI → repository or service → Firebase Auth or Cloud Functions
Cloud Functions   → validate caller and input → Firestore / notifications
```

The Firebase Auth UID is the identity shared across services. Cloud Functions own incident creation, responder assignment and incident state transitions. Firestore updates that accompany a transition should be atomic. Notifications should use the committed transition ID for deduplication.

Develop and test with the `demo-safecircle` emulator project. When the database work starts, add access rules per collection alongside emulator tests. The starter rules deny all direct client reads and writes. See the [schema](database-schema.md) and [integration contracts](api-contracts.md) for the proposed boundaries.

## Cross-feature changes

Open a small pull request for changes to a shared model or callable contract and include the affected workstream in review. Feature PRs can land with local fakes while adapters and integration are in development. The integration owner coordinates changes to `main.dart`, `lib/app/`, `lib/firebase/`, and `functions/src/index.ts`.
