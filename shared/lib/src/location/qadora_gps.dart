import 'package:geolocator/geolocator.dart';

import '../contracts/location_models.dart';

/// Device GPS fix for pin placement and courier completion.
/// Returns null (never throws) when the service is off, permission is
/// denied, or the fix times out — callers fall back to the manual pin.
class QadoraGps {
  const QadoraGps._();

  static Future<GeoPoint?> locate({
    Duration timeout = const Duration(seconds: 8),
  }) async {
    try {
      final enabled = await Geolocator.isLocationServiceEnabled();
      if (!enabled) return null;
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return null;
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: timeout,
        ),
      );
      final point = GeoPoint(
        lat: pos.latitude,
        lng: pos.longitude,
        accuracyMeters: pos.accuracy,
      );
      return point.isValid ? point : null;
    } catch (_) {
      return null;
    }
  }
}
