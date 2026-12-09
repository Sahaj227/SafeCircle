# SafeCircle

Flutter for Android and iOS, with Firebase Cloud Functions in TypeScript. The starter opens a development screen and provides feature folders and interfaces for four parallel workstreams.

## Run the Flutter starter

Install Flutter 3.44 or later and set up an Android emulator or an iOS Simulator. Android requires API 24 or later. iOS development requires macOS and Xcode, and the app targets iOS 15 or later. [Flutter setup](https://docs.flutter.dev/install)

```sh
flutter doctor
flutter pub get
flutter run
```

The default run starts without a Firebase account. Use `flutter analyze` and `flutter test` to check changes.

On Windows, if Kotlin reports `different roots`, set `PUB_CACHE` to a directory on the same drive as the checkout and rerun `flutter pub get`.

## Run the Firebase emulators

Use Node.js 22, the Firebase CLI, and JDK 21 or later for the Firestore emulator. Run these commands from the repository root. [Firebase Emulator Suite setup](https://firebase.google.com/docs/emulator-suite/install_and_configure)

```sh
npm --prefix functions ci
npm --prefix functions run build
firebase emulators:start --only auth,firestore,functions --project demo-safecircle
```

The Emulator Suite UI is at `http://localhost:4000`. The health check at `http://localhost:5001/demo-safecircle/us-central1/health` returns `{"status":"ok"}`. Rebuild `functions/` after editing TypeScript or run `npm --prefix functions run build -- --watch` in a second terminal.

For the AI callable, configure the Gemini key only as a Firebase Secret Manager secret (`firebase functions:secrets:set GEMINI_API_KEY`) before deployment. The callable uses the server-side `GEMINI_MODEL` setting when present and otherwise defaults to `gemini-2.5-flash`. Run backend checks with `npm --prefix functions test`.

To connect the app, start the emulators first and run the app in debug mode.

```sh
flutter run --dart-define=SAFECIRCLE_FIREBASE_EMULATORS=true
```

The Android emulator uses `10.0.2.2` and the iOS Simulator uses `localhost`. For local overrides, copy `.env.example` to `.env`, set the values, and run `flutter run --dart-define-from-file=.env`. Keep credentials server-side and use synthetic data in local emulators.

## Workstreams

| Person | Branch | Flutter ownership | Functions ownership |
| --- | --- | --- | --- |
| 1 | `feature/auth-profile` | `lib/features/auth/`, `lib/features/profile/` | `functions/src/identity/` |
| 2 | `feature/emergency` | `lib/features/emergency/`, `lib/features/responder/` | `functions/src/emergency/` |
| 3 | `feature/location` | `lib/features/location/`, `lib/features/journey/`, `lib/features/safe_places/` | `functions/src/location/` |
| 4 | `feature/ai-notifications` | `lib/features/ai/`, `lib/core/services/notifications/`, integration | `functions/src/ai/`, `functions/src/notifications/` |

1. Start your assigned branch from the initial commit on `main`, for example `git switch -c feature/auth-profile`.
2. Implement your workstream behind the Dart interfaces in your feature folders. Develop with fakes and write feature tests in the matching `test/` folder.
3. Review shared model and API changes with the people who use them. Person 4 coordinates routing, Firebase setup and function exports.
4. Open a pull request to `main` when your feature checks pass.

## Team agreements

- [Architecture](docs/architecture.md)
- [Proposed Firestore schema](docs/database-schema.md)
- [Dart and Firebase API contracts](docs/api-contracts.md)

Source folders use `.gitkeep` where implementation is pending. `assets/images/`, `assets/icons/` and `assets/animations/` are ready for real assets. Add assets to `pubspec.yaml` when the app first uses them.
