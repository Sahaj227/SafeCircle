import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:safecircle/app/app.dart';
import 'package:safecircle/app/theme.dart';
import 'package:safecircle/core/services/notifications/firebase_notifications.dart';
import 'package:safecircle/data/datasources/firebase_api.dart';
import 'package:safecircle/data/models/incident.dart';
import 'package:safecircle/data/models/journey.dart';
import 'package:safecircle/data/models/location_data.dart';
import 'package:safecircle/features/ai/data/firebase_ai_repository.dart';
import 'package:safecircle/features/ai/screens/message_review_screen.dart';
import 'package:safecircle/features/auth/data/auth_repository.dart';
import 'package:safecircle/features/auth/models/auth_user.dart';
import 'package:safecircle/features/auth/screens/auth_screen.dart';
import 'package:safecircle/features/emergency/data/firebase_emergency_repository.dart';
import 'package:safecircle/features/emergency/models/incident_event.dart';
import 'package:safecircle/features/emergency/screens/home_screen.dart';
import 'package:safecircle/features/emergency/screens/incident_screen.dart';
import 'package:safecircle/features/journey/data/journey_repository.dart';
import 'package:safecircle/features/journey/screens/journey_screen.dart';
import 'package:safecircle/features/location/services/location_service.dart';
import 'package:safecircle/features/profile/models/user_profile.dart';
import 'package:safecircle/features/responder/data/responder_repository.dart';
import 'package:safecircle/features/responder/screens/responder_screen.dart';

const _preview = bool.fromEnvironment('CAPTURE_UI');
const _user = AuthUser(id: 'test-user', email: 'user@example.test');
const _profile = UserProfile(userId: 'test-user', displayName: 'Aarohi');
final _now = DateTime.utc(2026, 12, 9, 10);
final _fix = LocationData(
  latitude: 19.076,
  longitude: 72.8777,
  capturedAt: _now,
);
const _screen = ValueKey('preview-screen');

Future<void> mount(WidgetTester tester, Widget screen) async {
  tester.view.physicalSize = const Size(430, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  var theme = buildAppTheme();
  if (_preview && Platform.isWindows) {
    final font = File('${Platform.environment['WINDIR']}\\Fonts\\segoeui.ttf');
    final artifacts = File(Platform.resolvedExecutable).parent.parent.parent;
    final icons = File(
      '${artifacts.path}/material_fonts/materialicons-regular.otf',
    );
    if (icons.existsSync()) {
      await tester.runAsync(() async {
        await (FontLoader('MaterialIcons')..addFont(
              Future.value(ByteData.sublistView(icons.readAsBytesSync())),
            ))
            .load();
      });
    }
    if (font.existsSync()) {
      await tester.runAsync(() async {
        await (FontLoader('PreviewText')..addFont(
              Future.value(ByteData.sublistView(font.readAsBytesSync())),
            ))
            .load();
      });
      theme = theme.copyWith(
        textTheme: theme.textTheme.apply(fontFamily: 'PreviewText'),
      );
    }
  }
  await tester.pumpWidget(
    MaterialApp(
      theme: theme,
      home: RepaintBoundary(key: _screen, child: screen),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> capture(WidgetTester tester, String name) async {
  if (!_preview) return;
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_screen),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage();
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    await Directory('build/screen-check').create(recursive: true);
    await File(
      'build/screen-check/$name.png',
    ).writeAsBytes(data!.buffer.asUint8List());
    image.dispose();
  });
}

class AuthFixture implements AuthRepository {
  String? email;
  @override
  Future<AuthUser> login({
    required String email,
    required String password,
  }) async {
    this.email = email;
    return _user;
  }

  @override
  AuthUser? getCurrentUser() => null;
  @override
  Stream<AuthUser?> watchAuthState() => Stream.value(null);
  @override
  Future<AuthUser> register({
    required String email,
    required String password,
  }) async => _user;
  @override
  Future<void> sendPasswordReset(String email) async {}
  @override
  Future<void> logout() async {}
}

class ApiFixture implements FirebaseApi {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class LocationFixture implements LocationService {
  @override
  Future<LocationData> getCurrentLocation() async => _fix;
  @override
  Stream<LocationData> watchLocation() => Stream.value(_fix);
}

class EmergencyFixture implements FirebaseEmergencyRepository {
  final snapshots = StreamController<Incident>();
  int created = 0;
  LocationData? submitted;
  @override
  Stream<String?> watchActiveIncident() => Stream.value(null);
  @override
  Stream<Incident> watchIncident(String incidentId) => snapshots.stream;
  @override
  Stream<List<IncidentEvent>> watchHistory(String id) => Stream.value([
    IncidentEvent(
      id: 'event',
      incidentId: id,
      type: 'ACTIVE',
      actorUserId: _user.id,
      createdAt: _now,
    ),
  ]);
  @override
  Future<Incident> createIncident({
    required String requestId,
    LocationData? location,
    bool consent = false,
  }) async {
    created++;
    submitted = location;
    return incident(IncidentStatus.active);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Incident incident(IncidentStatus status) => Incident(
  id: 'inc-prototype',
  userId: _user.id,
  status: status,
  createdAt: _now,
  contactCount: 1,
  responderCount: 1,
  contactsReached: 1,
  locationSharingStatus: 'SHARED',
  location: _fix,
  acknowledgedBy: status == IncidentStatus.acknowledged
      ? 'verified-responder'
      : null,
);

class AiFixture implements FirebaseAiRepository {
  @override
  Future<Json> format(String message, String language, String category) async =>
      {
        'originalMessage': message,
        'formattedMessage': message.trim(),
        'usedFallback': true,
      };
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class JourneyFixture implements JourneyRepository {
  final changes = StreamController<Journey?>();
  int checkIns = 0;
  @override
  Stream<Journey?> watchActiveJourney() => changes.stream;
  @override
  Future<void> checkIn(String journeyId) async {
    checkIns++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class ResponderFixture implements ResponderRepository {
  @override
  Stream<Json?> watchStatus() => Stream.value({
    'isVerified': true,
    'isOptedIn': true,
    'isAvailable': true,
  });
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class NotificationFixture implements FirebaseNotifications {
  String? received;
  @override
  Stream<List<InboxAlert>> inbox() => Stream.value([
    InboxAlert(
      'alert',
      'incident-1',
      'RESPONDER_ALERT',
      'SENT',
      true,
      false,
      _now,
    ),
  ]);
  @override
  Future<void> recordDelivery(String id) async {
    received = id;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('opens setup without configured Firebase', (tester) async {
    await tester.pumpWidget(const SafeCircleApp(ready: false, demo: false));
    expect(find.text('Firebase setup required'), findsOneWidget);
  });

  testWidgets('login passes entered credentials through the auth repository', (
    tester,
  ) async {
    final auth = AuthFixture();
    await mount(tester, AuthScreen(auth: auth, demo: true));
    await capture(tester, '01-login');
    await tester.enterText(find.byType(TextField).first, _user.email);
    await tester.enterText(find.byType(TextField).last, 'sample-fixture-pass');
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    expect(auth.email, _user.email);
  });

  testWidgets(
    'home requires a hold or confirmation and submits SOS without location by default',
    (tester) async {
      final repo = EmergencyFixture();
      String? opened;
      await mount(
        tester,
        Scaffold(
          body: HomeScreen(
            profile: _profile,
            repo: repo,
            location: LocationFixture(),
            demo: true,
            api: ApiFixture(),
            openIncident: (id) => opened = id,
            openTab: (_) {},
            openInbox: () {},
          ),
        ),
      );
      await capture(tester, '02-home');
      await tester.tap(find.text('Hold to alert'));
      await tester.pumpAndSettle();
      expect(find.text('Activate SOS?'), findsOneWidget);
      expect(repo.created, 0);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await tester.longPress(find.text('Hold to alert'));
      await tester.pumpAndSettle();
      expect(repo.created, 1);
      expect(repo.submitted, isNull);
      expect(opened, 'inc-prototype');
    },
  );

  testWidgets('incident view updates when the live stream acknowledges', (
    tester,
  ) async {
    final repo = EmergencyFixture();
    await tester.pumpWidget(
      MaterialApp(
        home: IncidentScreen(
          id: 'inc-prototype',
          uid: _user.id,
          repo: repo,
          ai: AiFixture(),
          locale: 'en',
          demo: true,
        ),
      ),
    );
    repo.snapshots.add(incident(IncidentStatus.notificationPending));
    await tester.pumpAndSettle();
    expect(find.text('Emergency alert active'), findsOneWidget);
    repo.snapshots.add(incident(IncidentStatus.acknowledged));
    await tester.pumpAndSettle();
    expect(find.text('Responder acknowledged'), findsWidgets);
    expect(find.text('Help is coming'), findsNothing);
    await repo.snapshots.close();
  });

  testWidgets('incident preview fits a mobile screen', (tester) async {
    final repo = EmergencyFixture();
    repo.snapshots.add(incident(IncidentStatus.acknowledged));
    await mount(
      tester,
      IncidentScreen(
        id: 'inc-prototype',
        uid: _user.id,
        repo: repo,
        ai: AiFixture(),
        locale: 'en',
        demo: true,
      ),
    );
    await capture(tester, '03-incident');
    await repo.snapshots.close();
  });

  testWidgets('AI review requires approval before exposing the copy action', (
    tester,
  ) async {
    await mount(tester, MessageReviewScreen(repo: AiFixture()));
    await tester.enterText(find.byType(TextField), 'I feel unsafe.');
    await tester.tap(find.text('Review suggestion'));
    await tester.pumpAndSettle();
    expect(find.text('Standard fallback'), findsOneWidget);
    expect(find.text('Copy approved message'), findsNothing);
    final use = find.text('Use message');
    final list = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(use, 100, scrollable: list);
    await tester.tap(use);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Copy approved message'),
      100,
      scrollable: list,
    );
    expect(find.text('Copy approved message'), findsOneWidget);
    await capture(tester, '04-message-review');
  });

  testWidgets(
    'responder dashboard opens an assigned alert after confirming receipt',
    (tester) async {
      final notifications = NotificationFixture();
      String? opened;
      await mount(
        tester,
        ResponderScreen(
          repo: ResponderFixture(),
          notifications: notifications,
          location: LocationFixture(),
          openIncident: (id) => opened = id,
        ),
      );
      await capture(tester, '05-responder');
      final tile = find.text('Responder assignment');
      await tester.scrollUntilVisible(tile, 100);
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(notifications.received, 'alert');
      expect(opened, 'incident-1');
    },
  );

  testWidgets('active journey renders the destination and records check-in', (
    tester,
  ) async {
    final repo = JourneyFixture();
    repo.changes.add(
      Journey(
        id: 'journey',
        userId: _user.id,
        destination: 'Campus library',
        status: JourneyStatus.active,
        startedAt: _now,
        checkInDueAt: _now.add(const Duration(minutes: 5)),
        expectedArrivalAt: _now.add(const Duration(minutes: 15)),
      ),
    );
    await mount(
      tester,
      Scaffold(
        body: JourneyScreen(
          repo: repo,
          location: LocationFixture(),
          openIncident: (_) {},
        ),
      ),
    );
    expect(find.text('Campus library'), findsOneWidget);
    await tester.tap(find.text('Check in'));
    await tester.pumpAndSettle();
    expect(repo.checkIns, 1);
    await capture(tester, '06-journey');
    await repo.changes.close();
  });
}
