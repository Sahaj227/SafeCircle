import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:safecircle/data/datasources/firebase_api.dart';
import 'package:safecircle/data/models/location_data.dart';
import 'package:safecircle/data/models/safe_place.dart';
import 'package:safecircle/features/auth/models/auth_user.dart';
import 'package:safecircle/features/emergency/screens/home_screen.dart';
import 'package:safecircle/features/location/services/location_service.dart';
import 'package:safecircle/features/profile/models/user_profile.dart';
import 'package:safecircle/features/profile/screens/profile_screen.dart';
import 'package:safecircle/features/safe_places/data/firebase_safe_places_repository.dart';
import 'package:safecircle/features/safe_places/screens/safety_screen.dart';
import 'package:safecircle/features/safety_reports/data/safety_reports_repository.dart';
import 'package:safecircle/features/safety_reports/screens/reports_screen.dart';

import 'app_smoke_test.dart'
    show ApiFixture, EmergencyFixture, LocationFixture, capture, mount;

class PlacesFixture implements FirebaseSafePlacesRepository {
  @override
  Future<List<SafePlace>> getNearbySafePlaces({
    required LocationData origin,
    required int radiusMeters,
  }) async => const [
    SafePlace(
      id: 'library',
      name: 'Campus library',
      address: '1 Example Road',
      latitude: 19.08,
      longitude: 72.88,
      type: 'HELP_DESK',
    ),
  ];
  @override
  Future<String?> verifyQr(String payload) async =>
      payload == 'fixture-code' ? 'library' : null;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class ReportsFixture implements SafetyReportsRepository {
  String? submitted;
  @override
  Future<List<Json>> list() async => [
    {
      'description': 'Streetlight maintenance scheduled',
      'status': 'VERIFIED',
      'category': 'STREETLIGHT',
    },
  ];
  @override
  Future<void> submit(
    String requestId,
    String category,
    String description,
    LocationData? area,
  ) async {
    submitted = description;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class DeniedLocation implements LocationService {
  @override
  Future<LocationData> getCurrentLocation() async =>
      throw StateError('Location permission was denied.');
  @override
  Stream<LocationData> watchLocation() =>
      Stream.error(StateError('Location permission was denied.'));
}

void main() {
  testWidgets('profile setup forwards the name and Firebase identity', (
    tester,
  ) async {
    UserProfile? profile;
    await mount(
      tester,
      Scaffold(
        body: ProfileForm(
          user: const AuthUser(id: 'owner', email: 'owner@example.test'),
          save: (value) async {
            profile = value;
          },
        ),
      ),
    );
    await capture(tester, '07-profile');
    await tester.enterText(find.byType(TextField).first, 'Aarohi');
    await tester.tap(find.text('Save profile'));
    await tester.pumpAndSettle();
    expect(profile?.userId, 'owner');
    expect(profile?.displayName, 'Aarohi');
  });

  testWidgets(
    'local profile setup collects an email and callback number without a password',
    (tester) async {
      UserProfile? profile;
      await mount(
        tester,
        Scaffold(
          body: ProfileForm(
            user: const AuthUser(id: 'anonymous-owner', email: ''),
            local: true,
            save: (value) async {
              profile = value;
            },
          ),
        ),
      );
      await tester.enterText(find.byType(TextField).at(0), 'Local reporter');
      await tester.enterText(find.byType(TextField).at(1), 'local@example.test');
      await tester.enterText(find.byType(TextField).at(2), '+1 202-555-0199');
      await tester.ensureVisible(find.text('Save profile'));
      await tester.tap(find.text('Save profile'));
      await tester.pumpAndSettle();
      expect(profile?.email, 'local@example.test');
      expect(profile?.phoneNumber, '+1 202-555-0199');
    },
  );

  testWidgets(
    'safe place directory shows approved nearby places and verifies scanned text',
    (tester) async {
      await mount(
        tester,
        Scaffold(
          body: SafetyScreen(
            repo: PlacesFixture(),
            location: LocationFixture(),
            demo: false,
            openMessages: () {},
            openReports: () {},
          ),
        ),
      );
      await tester.tap(find.text('Use my location to search'));
      await tester.pumpAndSettle();
      expect(find.text('Campus library'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'fixture-code');
      await tester.tap(find.text('Verify code'));
      await tester.pumpAndSettle();
      expect(
        find.text('QR verified for an approved safe place.'),
        findsOneWidget,
      );
      await capture(tester, '08-safe-places');
    },
  );

  testWidgets(
    'reports acknowledge submission as pending and show moderated results separately',
    (tester) async {
      final repo = ReportsFixture();
      await mount(
        tester,
        ReportsScreen(repo: repo, location: LocationFixture()),
      );
      await tester.enterText(
        find.byType(TextField),
        'Broken light outside the campus.',
      );
      await tester.tap(find.text('Submit report'));
      await tester.pumpAndSettle();
      expect(repo.submitted, 'Broken light outside the campus.');
      expect(find.text('Awaiting moderation.'), findsOneWidget);
      expect(
        find.textContaining('Streetlight maintenance scheduled'),
        findsOneWidget,
      );
      await capture(tester, '09-reports');
    },
  );

  testWidgets(
    'permission failure still offers a deliberate SOS without location',
    (tester) async {
      final emergency = EmergencyFixture();
      await mount(
        tester,
        Scaffold(
          body: HomeScreen(
            profile: const UserProfile(userId: 'owner', displayName: 'Aarohi'),
            repo: emergency,
            location: DeniedLocation(),
            demo: false,
            api: ApiFixture(),
            openIncident: (_) {},
            openTab: (_) {},
            openInbox: () {},
          ),
        ),
      );
      await tester.tap(find.text('Share live location'));
      await tester.pumpAndSettle();
      await tester.longPress(find.text('Hold to alert'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Location permission was denied.'), findsOneWidget);
      expect(emergency.created, 0);
      await tester.tap(find.text('Alert without location'));
      await tester.pumpAndSettle();
      expect(emergency.created, 1);
      expect(emergency.submitted, isNull);
    },
  );
}
