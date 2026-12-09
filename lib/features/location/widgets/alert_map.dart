import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../../data/models/location_data.dart';

LatLng mapPoint(LocationData fix) => LatLng(fix.latitude, fix.longitude);

class AlertMap extends StatefulWidget {
  const AlertMap({
    super.key,
    required this.fix,
    this.alert = false,
    this.responder,
    this.route = const [],
    this.height = 250,
  });
  final LocationData fix;
  final bool alert;
  final LocationData? responder;
  final List<LatLng> route;
  final double height;

  @override
  State<AlertMap> createState() => _AlertMapState();
}

class _AlertMapState extends State<AlertMap>
    with SingleTickerProviderStateMixin {
  static const _device = MethodChannel('safecircle/device');
  static final _configured = _device
      .invokeMethod<bool>('isMapsConfigured')
      .catchError((Object _) => false);
  late final AnimationController _pulse;
  GoogleMapController? _controller;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_controller != null &&
        widget.alert &&
        !MediaQuery.disableAnimationsOf(context) &&
        !_pulse.isAnimating) {
      _pulse.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant AlertMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.alert != oldWidget.alert) {
      if (_controller != null &&
          widget.alert &&
          !MediaQuery.disableAnimationsOf(context)) {
        _pulse.repeat();
      } else {
        _pulse.stop();
      }
    }
    if (widget.route != oldWidget.route && widget.route.length > 1) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _fitRoute();
      });
    } else if (mapPoint(widget.fix) != mapPoint(oldWidget.fix) &&
        widget.route.isEmpty) {
      _controller?.moveCamera(CameraUpdate.newLatLng(mapPoint(widget.fix)));
    }
  }

  void _fitRoute() {
    final points = widget.route;
    if (points.length < 2) return;
    double south = points.first.latitude, north = south;
    double west = points.first.longitude, east = west;
    for (final point in points) {
      if (point.latitude < south) south = point.latitude;
      if (point.latitude > north) north = point.latitude;
      if (point.longitude < west) west = point.longitude;
      if (point.longitude > east) east = point.longitude;
    }
    if (north - south < .0001) north += .0001;
    if (east - west < .0001) east += .0001;
    _controller?.animateCamera(
      CameraUpdate.newLatLngBounds(
        LatLngBounds(
          southwest: LatLng(south, west),
          northeast: LatLng(north, east),
        ),
        55,
      ),
    );
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final point = mapPoint(widget.fix);
    final color = widget.alert
        ? const Color(0xffff4264)
        : const Color(0xff64ebcc);
    return ClipRRect(
      borderRadius: BorderRadius.circular(25),
      child: SizedBox(
        height: widget.height,
        child: FutureBuilder<bool?>(
          future: _configured,
          builder: (context, state) {
            final maps = state.data == true;
            return ColoredBox(
              color: const Color(0xff101d30),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (maps)
                    AnimatedBuilder(
                      animation: _pulse,
                      builder: (context, _) {
                        final pulse = (_pulse.value * 14).floor() / 14;
                        return GoogleMap(
                          initialCameraPosition: CameraPosition(
                            target: point,
                            zoom: 16,
                          ),
                          onMapCreated: (controller) {
                            _controller = controller;
                            if (widget.alert &&
                                !MediaQuery.disableAnimationsOf(context)) {
                              _pulse.repeat();
                            }
                            if (widget.route.isNotEmpty) _fitRoute();
                          },
                          mapToolbarEnabled: false,
                          rotateGesturesEnabled: false,
                          tiltGesturesEnabled: false,
                          zoomControlsEnabled: false,
                          compassEnabled: false,
                          markers: {
                            Marker(
                              markerId: const MarkerId('target'),
                              position: point,
                              icon: BitmapDescriptor.defaultMarkerWithHue(
                                widget.alert ? 0 : 162,
                              ),
                              infoWindow: InfoWindow(
                                title: widget.alert
                                    ? 'Alert location'
                                    : 'Your location',
                              ),
                            ),
                            if (widget.responder case final LocationData fix)
                              Marker(
                                markerId: const MarkerId('responder'),
                                position: mapPoint(fix),
                                icon: BitmapDescriptor.defaultMarkerWithHue(
                                  205,
                                ),
                                infoWindow: const InfoWindow(
                                  title: 'Your route origin',
                                ),
                              ),
                          },
                          circles: {
                            if (widget.alert)
                              Circle(
                                circleId: const CircleId('alert-pulse'),
                                center: point,
                                radius: 36 + 115 * pulse,
                                strokeWidth: 2,
                                strokeColor: color.withValues(
                                  alpha: .85 - pulse * .7,
                                ),
                                fillColor: color.withValues(
                                  alpha: .24 - pulse * .2,
                                ),
                              ),
                          },
                          polylines: {
                            if (widget.route.isNotEmpty) ...{
                              Polyline(
                                polylineId: const PolylineId('route-outline'),
                                points: widget.route,
                                color: const Color(0xff10243b),
                                width: 11,
                              ),
                              Polyline(
                                polylineId: const PolylineId('route'),
                                points: widget.route,
                                color: const Color(0xff26d9c1),
                                width: 6,
                                zIndex: 1,
                              ),
                            },
                          },
                        );
                      },
                    )
                  else
                    Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            widget.alert
                                ? Icons.emergency_outlined
                                : Icons.my_location,
                            color: color,
                            size: 42,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            '${point.latitude.toStringAsFixed(5)}, ${point.longitude.toStringAsFixed(5)}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'Map tiles require Android Maps configuration',
                            style: TextStyle(
                              color: Color(0xffaab9ca),
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  Positioned(
                    top: 12,
                    left: 12,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: const Color(0xff101c2e).withValues(alpha: .90),
                        borderRadius: BorderRadius.circular(30),
                        border: Border.all(color: color.withValues(alpha: .45)),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.circle, color: color, size: 8),
                            const SizedBox(width: 7),
                            Text(
                              widget.alert ? 'ALERT LOCATION' : 'YOUR LOCATION',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                letterSpacing: 1.1,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

List<LatLng> decodeRoute(String value) {
  var position = 0, latitude = 0, longitude = 0;
  final points = <LatLng>[];
  int next() {
    var bits = 0, shift = 0;
    while (position < value.length && shift <= 30) {
      final char = value.codeUnitAt(position++) - 63;
      if (char < 0 || char > 63) break;
      bits |= (char & 31) << shift;
      if (char < 32) return (bits & 1) == 1 ? ~(bits >> 1) : bits >> 1;
      shift += 5;
    }
    throw const FormatException('Incomplete route');
  }

  while (position < value.length) {
    latitude += next();
    longitude += next();
    if (latitude.abs() > 9000000 || longitude.abs() > 18000000) {
      throw const FormatException('Invalid route coordinates');
    }
    points.add(LatLng(latitude / 100000, longitude / 100000));
  }
  return points;
}
