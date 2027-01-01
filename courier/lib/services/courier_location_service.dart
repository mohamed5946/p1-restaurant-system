import 'package:geolocator/geolocator.dart';
import 'package:p1_shared/p1_shared.dart';

class CourierGpsResult {
  final double? lat;
  final double? lng;
  final double? accuracyMeters;
  final bool acquired;
  final String statusAr;

  const CourierGpsResult({
    this.lat,
    this.lng,
    this.accuracyMeters,
    required this.acquired,
    required this.statusAr,
  });
}

/// SOLID Dependency Inversion Principle (DIP):
/// Abstracts device GPS resolution so ViewModel never couples directly to platform Geolocator channels.
abstract class CourierLocationProvider {
  Future<CourierGpsResult> resolveCurrentLocation();
}

class GeolocatorCourierLocationProvider implements CourierLocationProvider {
  const GeolocatorCourierLocationProvider();

  @override
  Future<CourierGpsResult> resolveCurrentLocation() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        return const CourierGpsResult(
          acquired: false,
          statusAr:
              'خدمة الموقع (GPS) غير مفعلة — يتم ترتيب الطلبات بدون إحداثيات حية',
        );
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return const CourierGpsResult(
          acquired: false,
          statusAr:
              'صلاحية الموقع غير ممنوحة — يمكنك العمل واستلام الطلبات بشكل طبيعي',
        );
      }

      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 6),
        ),
      );

      final coordsText = P1Formatters.toWesternDigits(
        '${pos.latitude.toStringAsFixed(4)}, ${pos.longitude.toStringAsFixed(4)}',
      );
      return CourierGpsResult(
        lat: pos.latitude,
        lng: pos.longitude,
        accuracyMeters: pos.accuracy,
        acquired: true,
        statusAr: 'تم تحديث موقعك بدقة ($coordsText)',
      );
    } catch (_) {
      return const CourierGpsResult(
        acquired: false,
        statusAr:
            'تعذر التقاط إشارة GPS حاليًا — يتم عرض كافة الطلبات الجاهزة',
      );
    }
  }
}
