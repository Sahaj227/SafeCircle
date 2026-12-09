import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:safecircle/features/location/widgets/alert_map.dart';

void main() {
  test('decodes a Google Routes encoded polyline', () {
    expect(decodeRoute(r'_p~iF~ps|U_ulLnnqC_mqNvxq`@'), [
      const LatLng(38.5, -120.2),
      const LatLng(40.7, -120.95),
      const LatLng(43.252, -126.453),
    ]);
  });

  test('rejects truncated encoded polylines', () {
    expect(() => decodeRoute('_p~iF'), throwsFormatException);
  });
}
