import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import '../../../core/widgets/screen_widgets.dart';
import '../../../data/models/location_data.dart';
import '../../../data/models/safe_place.dart';
import '../../location/services/location_service.dart';
import '../data/firebase_safe_places_repository.dart';

class SafetyScreen extends StatefulWidget {
  const SafetyScreen({
    super.key,
    required this.repo,
    required this.location,
    required this.demo,
    required this.openMessages,
    required this.openReports,
  });
  final FirebaseSafePlacesRepository repo;
  final LocationService location;
  final bool demo;
  final VoidCallback openMessages;
  final VoidCallback openReports;
  @override
  State<SafetyScreen> createState() => _SafetyScreenState();
}

class _SafetyScreenState extends State<SafetyScreen> {
  final _qr = TextEditingController();
  List<SafePlace>? _places;
  LocationData? _origin;
  String? _qrResult;
  bool _busy = false;

  @override
  void dispose() {
    _qr.dispose();
    super.dispose();
  }

  Future<void> _nearby() async {
    setState(() => _busy = true);
    await runAction(context, () async {
      final origin = widget.demo
          ? LocationData(
              latitude: 19.076,
              longitude: 72.8777,
              capturedAt: DateTime.now(),
              accuracyMeters: 15,
            )
          : await widget.location.getCurrentLocation();
      final places = await widget.repo.getNearbySafePlaces(
        origin: origin,
        radiusMeters: 5000,
      );
      if (mounted) {
        setState(() {
          _origin = origin;
          _places = places;
        });
      }
    });
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _verify(String payload) async {
    setState(() {
      _qrResult = null;
      _busy = true;
    });
    await runAction(context, () async {
      final id = await widget.repo.verifyQr(payload);
      if (mounted) {
        setState(
          () => _qrResult = id == null
              ? 'This code is unknown, expired or inactive.'
              : 'QR verified for an approved safe place.',
        );
      }
    });
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _scan() async {
    final payload = await Navigator.of(
      context,
    ).push<String>(MaterialPageRoute(builder: (_) => const _QrCamera()));
    if (mounted && payload != null) {
      _qr.text = payload;
      await _verify(payload);
    }
  }

  @override
  Widget build(BuildContext context) => ScreenList(
    children: [
      Text('Safety tools', style: Theme.of(context).textTheme.headlineMedium),
      Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: widget.openMessages,
              icon: const Icon(Icons.translate),
              label: const Text('Message review'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton.icon(
              onPressed: widget.openReports,
              icon: const Icon(Icons.flag_outlined),
              label: const Text('Safety reports'),
            ),
          ),
        ],
      ),
      Text('Nearby safe places', style: Theme.of(context).textTheme.titleLarge),
      const Text(
        'Share a single location fix to look up approved places within 5 km.',
      ),
      FilledButton.icon(
        onPressed: _busy ? null : _nearby,
        icon: const Icon(Icons.my_location),
        label: Text(
          widget.demo
              ? 'Search near demo location'
              : 'Use my location to search',
        ),
      ),
      if (_busy) const LinearProgressIndicator(),
      if (_places?.isEmpty == true)
        const InfoCard(
          title: 'No approved places nearby',
          body: 'Search again from another location.',
          icon: Icons.place_outlined,
        ),
      for (final place in _places ?? const <SafePlace>[])
        InfoCard(
          title: place.name,
          icon: Icons.verified_outlined,
          body:
              '${place.address}\n${place.type?.replaceAll('_', ' ').toLowerCase() ?? 'Approved place'} · '
              '${(Geolocator.distanceBetween(_origin!.latitude, _origin!.longitude, place.latitude, place.longitude) / 1000).toStringAsFixed(1)} km',
        ),
      Text(
        'Verify a safe-place QR',
        style: Theme.of(context).textTheme.titleLarge,
      ),
      OutlinedButton.icon(
        onPressed: _busy ? null : _scan,
        icon: const Icon(Icons.qr_code_scanner),
        label: const Text('Scan a QR code'),
      ),
      if (widget.demo)
        OutlinedButton(
          onPressed: _busy
              ? null
              : () => runAction(context, () async {
                  final seed = await widget.repo.api.map('prepareDemo');
                  if (mounted) await _verify(seed['qrPayload'] as String);
                }),
          child: const Text('Verify demo QR'),
        ),
      TextField(
        controller: _qr,
        decoration: const InputDecoration(labelText: 'Or enter QR text'),
      ),
      OutlinedButton(
        onPressed: _busy ? null : () => _verify(_qr.text),
        child: const Text('Verify code'),
      ),
      if (_qrResult case final String text)
        InfoCard(
          title: 'Verification result',
          body: text,
          icon: Icons.qr_code_2,
        ),
    ],
  );
}

class _QrCamera extends StatefulWidget {
  const _QrCamera();
  @override
  State<_QrCamera> createState() => _QrCameraState();
}

class _QrCameraState extends State<_QrCamera> {
  bool _scanned = false;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Scan safe-place QR')),
    body: MobileScanner(
      onDetect: (capture) {
        if (_scanned || capture.barcodes.isEmpty) return;
        final text = capture.barcodes.first.rawValue;
        if (text == null) return;
        _scanned = true;
        Navigator.pop(context, text);
      },
      errorBuilder: (_, _) => const Center(
        child: Text('Camera unavailable. You can enter QR text manually.'),
      ),
    ),
  );
}
