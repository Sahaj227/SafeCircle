import 'dart:async';
import 'package:flutter/material.dart';
import '../../../core/widgets/screen_widgets.dart';
import '../../../data/models/journey.dart';
import '../../../data/models/location_data.dart';
import '../../location/services/location_service.dart';
import '../data/journey_repository.dart';

class JourneyScreen extends StatefulWidget {
  const JourneyScreen({
    super.key,
    required this.repo,
    required this.location,
    required this.openIncident,
  });
  final JourneyRepository repo;
  final LocationService location;
  final void Function(String) openIncident;
  @override
  State<JourneyScreen> createState() => _JourneyScreenState();
}

class _JourneyScreenState extends State<JourneyScreen> {
  final _destination = TextEditingController();
  final _duration = TextEditingController(text: '30');
  int _interval = 10;
  bool _share = false;
  bool _escalate = false;
  bool _loading = true;
  bool _busy = false;
  bool _foreground = true;
  bool _sendingLocation = false;
  String? _trackingId;
  DateTime? _sentAt;
  Journey? _active;
  Object? _error;
  Object? _locationError;
  StreamSubscription<LocationData>? _tracking;
  late final StreamSubscription<Journey?> _journeys;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        _foreground = state == AppLifecycleState.resumed;
        _syncTracking();
      },
    );
    _journeys = widget.repo.watchActiveJourney().listen(
      (journey) {
        if (!mounted) return;
        setState(() {
          _active = journey;
          _loading = false;
          _error = null;
        });
        _syncTracking();
      },
      onError: (Object error) {
        if (!mounted) return;
        setState(() {
          _loading = false;
          _active = null;
          _error = error;
        });
        _syncTracking();
      },
    );
  }

  void _syncTracking() {
    final journey = _active;
    final target =
        _foreground &&
            journey?.shareLocation == true &&
            journey?.status == JourneyStatus.active
        ? journey?.id
        : null;
    if (target == _trackingId) return;
    _tracking?.cancel();
    _tracking = null;
    _trackingId = target;
    _sentAt = null;
    if (target == null) return;
    _tracking = widget.location.watchLocation().listen(
      (point) async {
        if (_trackingId != target ||
            _sendingLocation ||
            (_sentAt != null &&
                DateTime.now().difference(_sentAt!) <
                    const Duration(seconds: 40))) {
          return;
        }
        _sentAt = DateTime.now();
        _sendingLocation = true;
        try {
          await widget.repo.updateLocation(target, point);
          if (mounted && _locationError != null) {
            setState(() => _locationError = null);
          }
        } catch (error) {
          if (mounted) setState(() => _locationError = error);
        } finally {
          _sendingLocation = false;
        }
      },
      onError: (Object error) {
        if (mounted) setState(() => _locationError = error);
      },
    );
  }

  @override
  void dispose() {
    _tracking?.cancel();
    _journeys.cancel();
    _lifecycle.dispose();
    _destination.dispose();
    _duration.dispose();
    super.dispose();
  }

  Future<void> _act(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    await runAction(context, action);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final journey = _active;
    return ScreenList(
      children: [
        Text('Walk With Me', style: Theme.of(context).textTheme.headlineMedium),
        if (_loading)
          const LinearProgressIndicator()
        else if (_error != null)
          InfoCard(
            title: 'Walk With Me needs setup',
            body:
                'Journeys cannot sync or send reminders until SafeCircle’s Firebase functions and Firestore rules are deployed.',
            icon: Icons.cloud_off_outlined,
          )
        else if (journey == null) ...[
          const InfoCard(
            title: 'Set a check-in',
            body: 'SafeCircle reminds you when a check-in is due.',
            icon: Icons.route_outlined,
          ),
          TextField(
            controller: _destination,
            decoration: const InputDecoration(labelText: 'Destination'),
          ),
          TextField(
            controller: _duration,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Expected arrival in minutes',
            ),
          ),
          DropdownButtonFormField<int>(
            initialValue: _interval,
            decoration: const InputDecoration(labelText: 'Check-in every'),
            items: [
              for (final n in [1, 5, 10, 20, 30, 60])
                DropdownMenuItem(value: n, child: Text('$n min')),
            ],
            onChanged: (value) => setState(() => _interval = value ?? 10),
          ),
          SwitchListTile(
            value: _share,
            onChanged: (value) => setState(() => _share = value),
            title: const Text('Share updates while the app is open'),
            subtitle: const Text(
              'SafeCircle keeps the latest fix during this journey.',
            ),
          ),
          SwitchListTile(
            value: _escalate,
            onChanged: (value) => setState(() => _escalate = value),
            title: const Text('Authorize escalation'),
            subtitle: const Text(
              'Create an alert only if you miss the reminder and two-minute grace period.',
            ),
          ),
          FilledButton(
            onPressed: _busy
                ? null
                : () => _act(() async {
                    await widget.repo.startJourney(
                      destination: _destination.text.trim(),
                      expectedMinutes: int.tryParse(_duration.text.trim()) ?? 0,
                      checkInInterval: Duration(minutes: _interval),
                      locationConsent: _share,
                      autoEscalate: _escalate,
                    );
                  }),
            child: const Text('Start journey'),
          ),
        ] else ...[
          InfoCard(
            title: journey.destination,
            icon: Icons.route_outlined,
            body:
                'Expected at ${localTime(context, journey.expectedArrivalAt)} · check in at ${localTime(context, journey.checkInDueAt)}',
          ),
          InfoCard(
            title: switch (journey.checkInStatus) {
              'GRACE' => 'Check-in overdue',
              'MISSED' => 'Check-in missed',
              'ESCALATED' => 'Alert created',
              _ => 'Journey active',
            },
            body: journey.shareLocation
                ? 'Location updates run while SafeCircle is in the foreground.'
                : 'Journey location updates are off.',
            icon: Icons.schedule,
          ),
          if (journey.shareLocation && _locationError != null)
            LoadError(_locationError!),
          if (journey.incidentId case final String id)
            OutlinedButton(
              onPressed: () => widget.openIncident(id),
              child: const Text('Open incident'),
            ),
          FilledButton(
            onPressed: _busy
                ? null
                : () => _act(() => widget.repo.checkIn(journey.id)),
            child: const Text('Check in'),
          ),
          OutlinedButton(
            onPressed: _busy
                ? null
                : () => _act(() => widget.repo.endJourney(journey.id)),
            child: const Text('End journey'),
          ),
        ],
      ],
    );
  }
}
