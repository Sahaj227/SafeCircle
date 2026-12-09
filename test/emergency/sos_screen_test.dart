import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:safecircle/data/models/location_data.dart';
import 'package:safecircle/features/emergency/data/fake_emergency_repository.dart';
import 'package:safecircle/features/emergency/screens/sos_screen.dart';
import 'package:safecircle/features/emergency/services/emergency_controller.dart';
import 'package:safecircle/features/location/services/location_service.dart';

class _TestLocationService implements LocationService {
  @override
  Future<LocationData> getCurrentLocation() async {
    return LocationData(
      latitude: 12.9716,
      longitude: 77.5946,
      capturedAt: DateTime.utc(2026, 12, 9, 10, 0),
      accuracyMeters: 10,
    );
  }

  @override
  Stream<LocationData> watchLocation() => Stream.empty();
}

void main() {
  testWidgets('SOS screen enforces consent, creates alert, and resolves/closes', (
    tester,
  ) async {
    final repo = FakeEmergencyRepository();
    final controller = EmergencyController(
      emergencyRepository: repo,
      locationService: _TestLocationService(),
      autoEscalationEnabled: false,
    );
    addTearDown(() {
      controller.dispose();
      repo.dispose();
    });

    await tester.pumpWidget(
      MaterialApp(home: SosScreen(controller: controller)),
    );

    // Attempting SOS without consent shows error banner.
    await tester.tap(find.byKey(const Key('sos-trigger-button')));
    await tester.pumpAndSettle();
    expect(
      find.text('Location sharing consent is required before sending an SOS.'),
      findsOneWidget,
    );

    // Grant consent and send SOS.
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sos-trigger-button')));
    await tester.pumpAndSettle();

    expect(find.text('Responders Notified'), findsOneWidget);
    expect(find.text('NOTIFIED'), findsOneWidget);

    // Mark resolved and then close incident.
    await tester.tap(find.byKey(const Key('resolve-sos-button')));
    await tester.pumpAndSettle();
    expect(find.text('Incident Resolved'), findsOneWidget);

    await tester.tap(find.byKey(const Key('close-sos-button')));
    await tester.pumpAndSettle();
    expect(find.text('Incident Closed'), findsOneWidget);
  });

  testWidgets('Discreet mode toggles UI and supports double-tap SOS', (
    tester,
  ) async {
    final repo = FakeEmergencyRepository();
    final controller = EmergencyController(
      emergencyRepository: repo,
      locationService: _TestLocationService(),
      initialLocationConsent: true,
      autoEscalationEnabled: false,
    );
    addTearDown(() {
      controller.dispose();
      repo.dispose();
    });

    await tester.pumpWidget(
      MaterialApp(home: SosScreen(controller: controller)),
    );

    await tester.tap(find.byKey(const Key('discreet-mode-toggle')));
    await tester.pumpAndSettle();

    expect(find.text('Daily Check-In Notes'), findsOneWidget);

    final gestureFinder = find.byKey(const Key('discreet-sos-gesture'));
    await tester.tap(gestureFinder);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(gestureFinder);
    await tester.pumpAndSettle();

    expect(controller.hasActiveIncident, isTrue);
    expect(find.text('Check-In Recorded'), findsOneWidget);
  });
}
