import 'dart:async';
import 'package:flutter/material.dart';

import '../../../core/errors/user_error.dart';
import '../../../data/models/location_data.dart';
import '../services/location_service.dart';
import 'alert_map.dart';

class LocalPositionCard extends StatefulWidget {
  const LocalPositionCard({
    super.key,
    required this.service,
    required this.onFix,
  });
  final LocationService service;
  final ValueChanged<LocationData?> onFix;

  @override
  State<LocalPositionCard> createState() => _LocalPositionCardState();
}

class _LocalPositionCardState extends State<LocalPositionCard> {
  StreamSubscription<LocationData>? _updates;
  late final AppLifecycleListener _lifecycle;
  LocationData? _fix;
  Object? _error;
  bool _requested = false;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        if (state == AppLifecycleState.resumed && _requested) _follow();
        if (state == AppLifecycleState.paused ||
            state == AppLifecycleState.hidden) {
          _stop();
        }
      },
    );
  }

  void _follow() {
    if (_updates != null) return;
    _updates = widget.service.watchLocation().listen(
      (fix) {
        if (!mounted) return;
        setState(() {
          _fix = fix;
          _error = null;
          _loading = false;
        });
        widget.onFix(fix);
      },
      onError: (Object error) {
        if (!mounted) return;
        setState(() {
          _error = error;
          _loading = false;
          _requested = false;
        });
        _stop();
      },
    );
  }

  void _stop() {
    unawaited(_updates?.cancel());
    _updates = null;
  }

  Future<void> _start() async {
    setState(() {
      _requested = true;
      _loading = true;
      _error = null;
    });
    try {
      final fix = await widget.service.getCurrentLocation();
      if (!mounted || !_requested) return;
      setState(() {
        _fix = fix;
        _loading = false;
      });
      widget.onFix(fix);
      if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        _follow();
      }
    } catch (error) {
      if (!mounted || !_requested) return;
      setState(() {
        _error = error;
        _loading = false;
        _requested = false;
      });
    }
  }

  @override
  void dispose() {
    _stop();
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fix = _fix;
    if (fix != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AlertMap(fix: fix, height: 210),
          if (_error case final Object error) Text(userError(error)),
          TextButton.icon(
            onPressed: () {
              _requested = false;
              _stop();
              setState(() {
                _fix = null;
                _error = null;
              });
              widget.onFix(null);
            },
            icon: const Icon(Icons.location_off_outlined),
            label: const Text('Hide my location'),
          ),
        ],
      );
    }
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: const Color(0xff132237),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xff33536a)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.my_location, color: Color(0xff65ebd3)),
              SizedBox(width: 10),
              Text(
                'Your location',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            _error == null
                ? 'See your position privately. You choose whether to share it during an alert.'
                : userError(_error!),
            style: const TextStyle(color: Color(0xffbcd1df)),
          ),
          const SizedBox(height: 12),
          FilledButton.tonal(
            onPressed: _loading ? null : _start,
            child: Text(_loading ? 'Finding location…' : 'Show my location'),
          ),
        ],
      ),
    );
  }
}
