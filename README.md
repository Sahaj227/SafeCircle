# SafeCircle

SafeCircle coordinates an SOS across a user's trusted contacts and verified nearby responders. The app shows dispatch, confirmed receipt, responder acknowledgement and closure as separate events.

## SOS, live location and responder maps

On Home, tap **Show my location** to view your own position. Turn on **Share live location** before raising an alert to send the latest fix and update it while the active alert screen is in the foreground. Assigned verified responders see the alert marker, callback number, name and any situation update you share. The screen hides the route when the shared location is withdrawn and refreshes it as the destination moves.

The situation assistant asks short questions in English or Hindi. **Enable microphone for 2 minutes** uses on-device Android speech recognition where supported. Review the resulting draft and tap **Share reviewed update** to send text to assigned responders. Leaving the screen, backgrounding or resolving the alert stops listening. Typed updates work when private speech recognition is unavailable.

### Android and Google Maps setup

1. Save the Android registration file for `org.safecircle.safecircle` as `android/app/google-services.json`. The Google Services plugin reads it automatically when present.
2. Save `MAPS_API_KEY=your_key` in `android/secrets.properties`. Restrict this key to Maps SDK for Android, the app package and the signing certificate's SHA-1. Both local configuration files are ignored by Git.
3. Enable Routes API in Google Cloud and add a separate backend-only key with `firebase functions:secrets:set GOOGLE_ROUTES_API_KEY --project YOUR_PROJECT_ID`. For Gemini, set `GEMINI_API_KEY` in the same way. Deploy the Functions and Firestore rules for that project.
4. Build a Firebase-connected test APK with `flutter build apk --debug`. Responders need the verified role, an on-duty location and permission for push alerts. **Draw driving route** requests the responder's current position and plots the Google Routes result. **Open Google Maps** opens directions when the route service is unavailable.

An emulator build uses the local Firebase services below. Google map tiles still require the Android Maps key. The demo avoids real FCM, Routes API and Gemini traffic.

## Run the Android demo

Use Flutter 3.44 or later, Node.js 22, Firebase CLI, and JDK 21 or later. Run these commands from the repository root.

~~~sh
npm --prefix functions ci
npm --prefix functions run build
firebase emulators:start --only auth,firestore,functions --project demo-safecircle
~~~

In another terminal, start a device with Google Play services and run:

~~~sh
flutter pub get
flutter run --dart-define=SAFECIRCLE_FIREBASE_EMULATORS=true
~~~

The Android emulator uses the host at 10.0.2.2. The iOS Simulator uses localhost. For a different development host, pass SAFECIRCLE_FIREBASE_HOST using --dart-define. If Windows Kotlin reports different roots, use a PUB_CACHE on the checkout drive and run flutter pub get again.

1. Create a local account with a synthetic email, then save its profile.
2. On Home, select **Set up demo circle**. This adds a simulated trusted contact, an on-duty verified responder, a shared demo point and a safe place in the local Firebase emulators.
3. Hold **Hold to alert**, or tap it and confirm. The incident shows live Firestore updates. Select **Simulate responder acknowledgement**, then **Mark resolved** and **Close incident**.
4. Open **Message review** from Safety to format or translate a message. Review and approve the text before copying it. Use **Search near demo location** or **Verify demo QR** to check safe places.
5. **Demo timers** runs any due escalation or journey steps. Deployed Functions use their Cloud Scheduler functions instead.

The demo uses actual emulator Auth, Firestore and callable Functions with a simulated notification transport. AI uses deterministic fallback responses in demo mode. Email verification and reset links for local accounts appear in the Firebase Auth emulator output. The Emulator Suite UI is at http://localhost:4000.

To build a demo APK, run `flutter build apk --debug --dart-define=SAFECIRCLE_FIREBASE_EMULATORS=true`. The APK uses the Android emulator's host alias. For local device testing on Windows, if Gradle's Kotlin cache blocks the Flutter build after moving the package cache onto the checkout drive, use the following PowerShell commands from the repository root.

~~~powershell
$demo = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes('SAFECIRCLE_FIREBASE_EMULATORS=true'))
Push-Location android
.\gradlew.bat --no-daemon '-Pkotlin.incremental=false' '-Pkotlin.compiler.execution.strategy=in-process' '-Ptarget-platform=android-arm64,android-x64' "-Pdart-defines=$demo" :app:assembleDebug
Pop-Location
~~~

The output is `build/app/outputs/flutter-apk/app-debug.apk`.

## Live project configuration

Live Android onboarding stores name, email and callback number in app-private
preferences. Enable the **Anonymous** provider in Firebase Authentication so
the APK can obtain a UID without a password. When the user raises an SOS, only
their name and callback number are sent with the alert. Location requires
separate consent. The entered email stays on the device.

Responder access still requires staff verification, opt-in and an on-duty fix.
Profile setup can be tested before deploying Firestore rules and Functions.
Live SOS tracking, push delivery and in-app routing require that deployment
and a second device with an assigned responder.

- Set up Firebase for Android package org.safecircle.safecircle and create the default Firestore database for incidents. Copy .env.example to a local ignored .env and enter the four Firebase client values generated by FlutterFire, then use flutter run --dart-define-from-file=.env. Platform-native Firebase configuration also works when the Android Google Services plugin or the iOS Firebase configuration is installed.
- Install the project's native FCM configuration and enable push on the device. iOS also needs the app's APNs capabilities and Firebase APNs credentials. SafeCircle sends trusted-contact pushes to linked, verified SafeCircle accounts. Phone numbers are contact data and do not activate SMS delivery.
- Set a server secret using firebase functions:secrets:set GEMINI_API_KEY --project YOUR_PROJECT_ID. Functions bind the secret for Gemini. GEMINI_MODEL can override the default in the Functions environment. SAFECIRCLE_ESCALATION_SECONDS sets the first escalation threshold.
- Deploy Functions and Firestore rules to the intended project after configuring its credentials and billing. Assign the safeCircleAdmin custom claim through a trusted Firebase Admin operator. Use the staff callables to verify responders, publish safe places and moderate reports.
- Configure Android release signing for external distribution and verify real-device FCM before using a live build. Use approved synthetic test data for integration checks.

## Verify locally

~~~sh
flutter pub get
dart format lib test
flutter analyze lib test
flutter test
npm --prefix functions ci
npm --prefix functions test
firebase emulators:exec --only auth,firestore,functions --project demo-safecircle "node --test functions/test/*.test.cjs functions/src/location/test/*.test.cjs"
~~~

The last command runs the authenticated SOS acceptance test and the Firestore adapter test against the emulators. Build Functions first. Use flutter test --dart-define=CAPTURE_UI=true to render the fixture screens into build/screen-check.

## Integration references

- [Architecture and module ownership](docs/architecture.md)
- [Firestore schema and access model](docs/database-schema.md)
- [Callable API contracts](docs/api-contracts.md)
