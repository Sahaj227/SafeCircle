import 'dart:async';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import '../core/services/notifications/firebase_notifications.dart';
import '../core/widgets/screen_widgets.dart';
import '../data/datasources/firebase_api.dart';
import '../features/ai/data/firebase_ai_repository.dart';
import '../features/ai/screens/message_review_screen.dart';
import '../features/auth/data/firebase_auth_repository.dart';
import '../features/auth/models/auth_user.dart';
import '../features/emergency/data/firebase_emergency_repository.dart';
import '../features/emergency/screens/home_screen.dart';
import '../features/emergency/screens/incident_screen.dart';
import '../features/journey/data/firebase_journey_repository.dart';
import '../features/journey/screens/journey_screen.dart';
import '../features/location/services/device_location_service.dart';
import '../features/profile/data/firebase_profile_repository.dart';
import '../features/profile/models/user_profile.dart';
import '../features/profile/screens/profile_screen.dart';
import '../features/responder/data/responder_repository.dart';
import '../features/responder/screens/responder_screen.dart';
import '../features/safe_places/data/firebase_safe_places_repository.dart';
import '../features/safe_places/screens/safety_screen.dart';
import '../features/safety_reports/data/safety_reports_repository.dart';
import '../features/safety_reports/screens/reports_screen.dart';
import 'theme.dart';

class SessionHome extends StatefulWidget {
  const SessionHome({
    super.key,
    required this.user,
    required this.profile,
    required this.profileRepo,
    required this.auth,
    required this.api,
    required this.demo,
  });
  final AuthUser user;
  final UserProfile profile;
  final FirebaseProfileRepository profileRepo;
  final FirebaseAuthRepository auth;
  final FirebaseApi api;
  final bool demo;
  @override
  State<SessionHome> createState() => _SessionHomeState();
}

class _SessionHomeState extends State<SessionHome> {
  final _location = const DeviceLocationService();
  late final _emergency = FirebaseEmergencyRepository(
    widget.api,
    widget.user.id,
    localProfile: widget.demo ? null : widget.profileRepo.getProfile,
  );
  late final _journey = FirebaseJourneyRepository(widget.api, widget.user.id);
  late final _ai = FirebaseAiRepository(widget.api);
  late final _places = FirebaseSafePlacesRepository(widget.api);
  late final _reports = SafetyReportsRepository(widget.api);
  late final _responders = ResponderRepository(widget.api, widget.user.id);
  late final _notifications = FirebaseNotifications(widget.api, widget.user.id);
  int _index = 0;
  bool _offline = false;
  final List<StreamSubscription<dynamic>> _subscriptions = [];

  @override
  void initState() {
    super.initState();
    _subscriptions.add(
      Connectivity().onConnectivityChanged.listen((results) {
        if (mounted) {
          setState(
            () => _offline = results.every((r) => r == ConnectivityResult.none),
          );
        }
      }),
    );
    if (!widget.demo) {
      _subscriptions.add(FirebaseMessaging.onMessage.listen(_receive));
      _subscriptions.add(
        FirebaseMessaging.onMessageOpenedApp.listen((message) {
          _openPush(message);
        }),
      );
      unawaited(
        FirebaseMessaging.instance
            .getInitialMessage()
            .then((message) {
              if (mounted && message != null) _openPush(message);
            })
            .catchError((Object _) {}),
      );
      _subscriptions.add(
        _notifications.watchTokenRefresh().listen((token) async {
          if (mounted) {
            await runAction(context, () => _notifications.registerToken(token));
          }
        }),
      );
    }
  }

  @override
  void dispose() {
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    super.dispose();
  }

  void _receive(RemoteMessage message) {
    final id = message.data['notificationId'];
    if (mounted && id is String) {
      runAction(context, () => _notifications.recordDelivery(id));
    }
  }

  void _openPush(RemoteMessage message) {
    _receive(message);
    if (!mounted) return;
    final id = message.data['incidentId'];
    if (id is String && id.isNotEmpty) {
      _openIncident(id);
    } else {
      _openInbox(false);
    }
  }

  Future<void> _enablePush() async {
    if (widget.demo) {
      showNotice(context, 'Demo alerts appear in the in-app inbox.');
      return;
    }
    if (!await _notifications.requestPermission()) {
      if (mounted) {
        showNotice(
          context,
          'Notification permission was denied. Open the inbox to read alerts.',
        );
      }
      return;
    }
    final token = await _notifications.getDeviceToken();
    if (token == null) {
      throw StateError('Push is unavailable. Open the inbox to read alerts.');
    }
    await _notifications.registerToken(token);
    if (mounted) showNotice(context, 'Push alerts enabled.');
  }

  Future<void> _signOut() async {
    if (!widget.demo) {
      try {
        await _notifications
            .registerToken(null)
            .timeout(const Duration(seconds: 5));
      } catch (_) {
        // The recipient must sign in to open a generic push notification.
      }
    }
    await widget.auth.logout();
  }

  void _open(Widget screen) => Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => screen));

  void _openIncident(String id) => _open(
    IncidentScreen(
      id: id,
      uid: widget.user.id,
      repo: _emergency,
      ai: _ai,
      locale: widget.profile.preferredLocale ?? 'en',
      demo: widget.demo,
      location: _location,
    ),
  );

  void _openInbox(bool responderOnly) => _open(
    ResponderScreen(
      repo: _responders,
      notifications: _notifications,
      location: _location,
      openIncident: _openIncident,
      responderOnly: responderOnly,
      enablePush: _enablePush,
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Row(
        children: [
          Icon(Icons.shield_outlined, color: teal),
          SizedBox(width: 9),
          Text(
            'SafeCircle',
            style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: -.4),
          ),
        ],
      ),
      actions: [
        IconButton(
          tooltip: 'Responder dashboard',
          onPressed: () => _openInbox(true),
          icon: const Icon(Icons.health_and_safety_outlined),
        ),
        if (widget.demo)
          TextButton(
            onPressed: () => runAction(context, () async {
              await widget.api.call('runDemoTimers');
              if (context.mounted) {
                showNotice(
                  context,
                  'Due demo reminders and escalations checked.',
                );
              }
            }),
            child: const Text('Demo timers'),
          ),
        IconButton(
          tooltip: 'Alert inbox',
          onPressed: () => _openInbox(false),
          icon: const Icon(Icons.notifications_none),
        ),
      ],
    ),
    body: Column(
      children: [
        if (widget.demo)
          const SizedBox(
            width: double.infinity,
            child: ColoredBox(
              color: softTeal,
              child: Padding(
                padding: EdgeInsets.all(7),
                child: Text(
                  'DEMO MODE · SIMULATED ALERTS',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12),
                ),
              ),
            ),
          ),
        if (_offline)
          const Padding(
            padding: EdgeInsets.all(8),
            child: Text('No network connection. Live updates may be delayed.'),
          ),
        Expanded(
          child: IndexedStack(
            index: _index,
            children: [
              HomeScreen(
                profile: widget.profile,
                repo: _emergency,
                location: _location,
                demo: widget.demo,
                api: widget.api,
                openIncident: _openIncident,
                openTab: (value) => setState(() => _index = value),
                openInbox: () => _openInbox(false),
              ),
              JourneyScreen(
                repo: _journey,
                location: _location,
                openIncident: _openIncident,
              ),
              SafetyScreen(
                repo: _places,
                location: _location,
                demo: widget.demo,
                openMessages: () => _open(MessageReviewScreen(repo: _ai)),
                openReports: () =>
                    _open(ReportsScreen(repo: _reports, location: _location)),
              ),
              ProfileScreen(
                user: widget.user,
                profile: widget.profile,
                repo: widget.profileRepo,
                demo: widget.demo,
                verifyEmail: widget.auth.sendVerification,
                openResponders: () => _openInbox(true),
                enablePush: _enablePush,
                signOut: _signOut,
              ),
            ],
          ),
        ),
      ],
    ),
    bottomNavigationBar: NavigationBar(
      selectedIndex: _index,
      onDestinationSelected: (value) => setState(() => _index = value),
      destinations: const [
        NavigationDestination(
          icon: Icon(Icons.home_outlined),
          selectedIcon: Icon(Icons.home),
          label: 'Home',
        ),
        NavigationDestination(
          icon: Icon(Icons.route_outlined),
          label: 'Journey',
        ),
        NavigationDestination(
          icon: Icon(Icons.shield_outlined),
          label: 'Safety',
        ),
        NavigationDestination(
          icon: Icon(Icons.person_outline),
          label: 'Profile',
        ),
      ],
    ),
  );
}
