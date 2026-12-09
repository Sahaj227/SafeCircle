import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/errors/user_error.dart';
import '../../../core/widgets/screen_widgets.dart';
import '../../../data/models/location_data.dart';
import '../../location/services/location_service.dart';
import '../../location/widgets/alert_map.dart';
import '../data/firebase_emergency_repository.dart';

class RespondingMap extends StatefulWidget {
  const RespondingMap({
    super.key,
    required this.destination,
    required this.incidentId,
    required this.repo,
    required this.location,
  });
  final LocationData destination;
  final String incidentId;
  final FirebaseEmergencyRepository repo;
  final LocationService location;

  @override
  State<RespondingMap> createState() => _RespondingMapState();
}

class _RespondingMapState extends State<RespondingMap> {
  LocationData? _origin;
  List<LatLng> _route = const [];
  LocationData? _routedTo;
  bool _busy = false;
  String? _status;
  DateTime? _lastRequest;

  double _distance(LocationData a, LocationData b) =>
      Geolocator.distanceBetween(
        a.latitude,
        a.longitude,
        b.latitude,
        b.longitude,
      );

  @override
  void didUpdateWidget(covariant RespondingMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_routedTo != null &&
        _distance(_routedTo!, widget.destination) >= 60 &&
        !_busy &&
        _lastRequest != null &&
        DateTime.now().difference(_lastRequest!) >
            const Duration(seconds: 25)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _getRoute();
      });
    }
  }

  Future<void> _getRoute() async {
    if (_busy) return;
    final destination = widget.destination;
    setState(() {
      _busy = true;
      _status = null;
    });
    _lastRequest = DateTime.now();
    try {
      final origin = await widget.location.getCurrentLocation();
      if (!mounted) return;
      final result = await widget.repo.drivingRoute(widget.incidentId, origin);
      if (!mounted) return;
      final polyline = result['encodedPolyline'] as String?;
      setState(() {
        _origin = origin;
        _routedTo = destination;
        _route = polyline == null ? const [] : decodeRoute(polyline);
        final meters = result['distanceMeters'] as num?;
        final seconds = num.tryParse(
          (result['duration'] as String? ?? '').replaceAll('s', ''),
        );
        _status = meters == null
            ? 'This demo uses simulated alerts. Open Google Maps to see a driving route.'
            : '${(meters / 1000).toStringAsFixed(1)} km${seconds == null ? '' : ' · ${(seconds / 60).ceil()} min'}';
      });
    } catch (error) {
      if (mounted) setState(() => _status = userError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openMaps() => runAction(context, () async {
    final fix = widget.destination;
    final url = Uri.https('www.google.com', '/maps/dir/', {
      'api': '1',
      'destination': '${fix.latitude},${fix.longitude}',
      'travelmode': 'driving',
      'dir_action': 'navigate',
    });
    if (!await launchUrl(url, mode: LaunchMode.externalApplication)) {
      throw StateError('Google Maps could not be opened.');
    }
  });

  @override
  Widget build(BuildContext context) {
    final isStale =
        _routedTo != null && _distance(_routedTo!, widget.destination) >= 60;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AlertMap(
          fix: widget.destination,
          alert: true,
          responder: _origin,
          route: isStale ? const [] : _route,
          height: 320,
        ),
        if (_status != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              isStale
                  ? 'Alert location moved. Refresh the driving route.'
                  : _status!,
            ),
          ),
        Wrap(
          spacing: 8,
          children: [
            FilledButton.icon(
              onPressed: _busy ? null : _getRoute,
              icon: const Icon(Icons.route),
              label: Text(
                _busy
                    ? 'Finding route…'
                    : _route.isEmpty
                    ? 'Draw driving route'
                    : 'Refresh route',
              ),
            ),
            OutlinedButton(
              onPressed: _openMaps,
              child: const Text('Open Google Maps'),
            ),
          ],
        ),
      ],
    );
  }
}
