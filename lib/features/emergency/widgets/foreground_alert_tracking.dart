import 'dart:async';
import 'package:flutter/material.dart';

import '../../../core/errors/user_error.dart';
import '../../../data/models/location_data.dart';
import '../../location/services/location_service.dart';
import '../data/firebase_emergency_repository.dart';

class ForegroundAlertTracking extends StatefulWidget {
  const ForegroundAlertTracking({
    super.key,
    required this.id,
    required this.repo,
    required this.location,
  });
  final String id;
  final FirebaseEmergencyRepository repo;
  final LocationService location;

  @override
  State<ForegroundAlertTracking> createState() =>
      _ForegroundAlertTrackingState();
}

class _ForegroundAlertTrackingState extends State<ForegroundAlertTracking> {
  late final AppLifecycleListener _lifecycle;
  StreamSubscription<LocationData>? _positions;
  DateTime? _sentAt;
  Object? _error;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        if (state == AppLifecycleState.resumed) {
          _start();
        } else {
          _stop();
        }
      },
    );
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
      _start();
    }
  }

  void _start() {
    if (_positions != null) return;
    _positions = widget.location.watchLocation().listen(
      (point) async {
        final now = DateTime.now();
        if (_positions == null ||
            _sending ||
            (_sentAt != null &&
                now.difference(_sentAt!) < const Duration(seconds: 12))) {
          return;
        }
        _sending = true;
        _sentAt = now;
        try {
          await widget.repo.updateLocation(widget.id, point);
          if (mounted && _error != null) setState(() => _error = null);
        } catch (error) {
          if (mounted) setState(() => _error = error);
        } finally {
          _sending = false;
        }
      },
      onError: (Object error) {
        _stop();
        if (mounted) setState(() => _error = error);
      },
    );
  }

  void _stop() {
    unawaited(_positions?.cancel());
    _positions = null;
  }

  @override
  void dispose() {
    _stop();
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(
        _error != null ? Icons.location_off_outlined : Icons.sensors,
        size: 17,
        color: _error != null ? Colors.deepOrange : const Color(0xff08695c),
      ),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          _error == null
              ? 'Sharing updates while this alert is open in the foreground.'
              : 'Location updates paused. ${userError(_error!)}',
        ),
      ),
      if (_error != null)
        TextButton(
          onPressed: () {
            _stop();
            _start();
          },
          child: const Text('Retry'),
        ),
    ],
  );
}
