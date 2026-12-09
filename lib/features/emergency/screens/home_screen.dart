import 'dart:math';
import 'package:flutter/material.dart';
import '../../../app/theme.dart';
import '../../../core/errors/user_error.dart';
import '../../../core/widgets/screen_widgets.dart';
import '../../../data/datasources/firebase_api.dart';
import '../../../data/models/location_data.dart';
import '../../location/services/location_service.dart';
import '../../location/widgets/local_position_card.dart';
import '../../profile/models/user_profile.dart';
import '../data/firebase_emergency_repository.dart';
import '../widgets/hold_alert_control.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.profile,
    required this.repo,
    required this.location,
    required this.demo,
    required this.api,
    required this.openIncident,
    required this.openTab,
    required this.openInbox,
  });
  final UserProfile profile;
  final FirebaseEmergencyRepository repo;
  final LocationService location;
  final bool demo;
  final FirebaseApi api;
  final void Function(String) openIncident;
  final void Function(int) openTab;
  final VoidCallback openInbox;
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final Stream<String?> _active = widget.repo.watchActiveIncident();
  bool _share = false;
  bool _busy = false;
  LocationData? _demoLocation;
  LocationData? _localFix;
  String? _pendingRequestId;
  LocationData? _pendingFix;

  Future<bool> _confirm(String title, String message, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _send() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (_pendingRequestId == null) {
        if (_share) {
          try {
            final local = _localFix;
            _pendingFix = _demoLocation != null
                ? LocationData(
                    latitude: _demoLocation!.latitude,
                    longitude: _demoLocation!.longitude,
                    capturedAt: DateTime.now(),
                    accuracyMeters: _demoLocation!.accuracyMeters,
                  )
                : local != null &&
                      DateTime.now().difference(local.capturedAt) <
                          const Duration(seconds: 45)
                ? local
                : await widget.location.getCurrentLocation();
          } catch (error) {
            if (!mounted ||
                !await _confirm(
                  'Location unavailable',
                  userError(error),
                  'Alert without location',
                )) {
              return;
            }
          }
        }
        _pendingRequestId =
            'sos-${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(1 << 31)}';
      }
      final incident = await widget.repo.createIncident(
        requestId: _pendingRequestId!,
        location: _pendingFix,
        consent: _pendingFix != null,
      );
      _pendingRequestId = null;
      _pendingFix = null;
      if (mounted) widget.openIncident(incident.id);
    } catch (error) {
      if (mounted) showNotice(context, userError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _prepareDemo() => runAction(context, () async {
    final row = await widget.api.map('prepareDemo');
    if (mounted) {
      setState(() {
        _demoLocation = LocationData.fromJson(json(row['location']));
        _share = true;
      });
      showNotice(context, 'Demo contact, responder and location are ready.');
    }
  });

  @override
  Widget build(BuildContext context) {
    final hour = DateTime.now().hour;
    final greeting = hour < 12
        ? 'Good morning'
        : hour < 18
        ? 'Good afternoon'
        : 'Good evening';
    return StreamBuilder<String?>(
      stream: _active,
      builder: (context, snapshot) => ScreenList(
        children: [
          Text(
            '$greeting, ${widget.profile.displayName}',
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          if (snapshot.hasError)
            InfoCard(
              title: 'Live alerts need setup',
              body:
                  'SOS dispatch is unavailable until SafeCircle’s Firebase functions and Firestore rules are deployed.',
              icon: Icons.cloud_off_outlined,
            )
          else if (snapshot.connectionState == ConnectionState.waiting)
            const LinearProgressIndicator()
          else
            InfoCard(
              title: snapshot.data == null
                  ? 'No active alert'
                  : 'You have an active incident',
              body: snapshot.data == null
                  ? 'Your circle can receive an alert when you activate SOS.'
                  : 'Open the incident for delivery and acknowledgement updates.',
              icon: snapshot.data == null
                  ? Icons.shield_outlined
                  : Icons.notification_important_outlined,
            ),
          if (snapshot.data case final String id)
            FilledButton.icon(
              onPressed: () => widget.openIncident(id),
              icon: const Icon(Icons.open_in_new),
              label: const Text('Open active incident'),
            )
          else ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 20),
                child: Column(
                  children: [
                    HoldAlertControl(
                      onHold: _send,
                      onConfirm: () async {
                        final confirmed = await _confirm(
                          'Activate SOS?',
                          _share
                              ? 'SafeCircle will try to share your location with assigned responders during the alert.'
                              : 'SafeCircle will create an incident. Location and responder alerts need the live backend to be deployed.',
                          'Activate SOS',
                        );
                        if (mounted && confirmed) await _send();
                      },
                      busy: _busy,
                    ),
                    const SizedBox(height: 13),
                    const Text(
                      'Emergency alert',
                      style: TextStyle(color: ink, fontWeight: FontWeight.w700),
                    ),
                    const Padding(
                      padding: EdgeInsets.fromLTRB(20, 6, 20, 2),
                      child: Text(
                        'Assigned responders can see your name and profile callback number during the alert.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12, color: muted),
                      ),
                    ),
                    SwitchListTile(
                      value: _share,
                      onChanged: _busy
                          ? null
                          : (value) => setState(() {
                              _share = value;
                              _pendingRequestId = null;
                              _pendingFix = null;
                            }),
                      title: const Text('Share live location'),
                      subtitle: const Text(
                        'Location updates while the alert is open in the foreground. Assigned responders only.',
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (widget.demo)
              OutlinedButton.icon(
                onPressed: _busy ? null : _prepareDemo,
                icon: const Icon(Icons.science_outlined),
                label: const Text('Set up demo circle'),
              ),
          ],
          LocalPositionCard(
            service: widget.location,
            onFix: (fix) => _localFix = fix,
          ),
          Row(
            children: [
              Expanded(
                child: _shortcut(
                  'Walk With Me',
                  Icons.route_outlined,
                  () => widget.openTab(1),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _shortcut(
                  'Safe places',
                  Icons.place_outlined,
                  () => widget.openTab(2),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _shortcut(
                  'My circle',
                  Icons.people_outline,
                  () => widget.openTab(3),
                ),
              ),
            ],
          ),
          OutlinedButton.icon(
            onPressed: widget.openInbox,
            icon: const Icon(Icons.inbox_outlined),
            label: const Text('Open alert inbox'),
          ),
        ],
      ),
    );
  }

  Widget _shortcut(String text, IconData icon, VoidCallback action) => Card(
    child: InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: action,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 6),
        child: Column(
          children: [
            Icon(icon, color: teal),
            const SizedBox(height: 8),
            Text(
              text,
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    ),
  );
}
