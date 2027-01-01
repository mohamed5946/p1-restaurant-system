import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../contracts/location_models.dart';
import '../formatting/p1_formatters.dart';
import 'qadora_brand.dart';

/// Free map stack: flutter_map (pure Dart, Android + Windows) with
/// OpenStreetMap raster tiles — no paid API key anywhere.
/// Tile policy: visible attribution below, identifying user agent, built-in
/// tile caching, no bulk/offline prefetch. If tiles fail (offline), the
/// pin still moves over the plain background and coordinates keep working.
const String kQadoraOsmTileUrl =
    'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
const String kQadoraMapUserAgent = 'com.mohamed.qadora';
const String kQadoraMapAttribution = '© OpenStreetMap contributors';

/// Cairo fallback centre when no pin/GPS fix exists yet.
const GeoPoint kQadoraDefaultMapCenter =
    GeoPoint(lat: 30.0444, lng: 31.2357);

typedef QadoraLocateMe = Future<GeoPoint?> Function();

/// Movable-pin map: drag the map under the fixed centre pin (or tap to jump
/// the pin there) to place it exactly on the building. Works for a manual
/// pin anywhere — the user does not need to be at the location.
class QadoraMapPinPicker extends StatefulWidget {
  final GeoPoint? initialPoint;
  final ValueChanged<GeoPoint> onPinChanged;

  /// GPS/current-location shortcut; return null when unavailable/denied.
  final QadoraLocateMe? onLocateMe;
  final double height;
  final bool readOnly;
  final String pinLabelAr;

  /// Tests disable network tiles; production always shows them.
  final bool showTiles;

  const QadoraMapPinPicker({
    super.key,
    required this.initialPoint,
    required this.onPinChanged,
    this.onLocateMe,
    this.height = 260,
    this.readOnly = false,
    this.pinLabelAr = 'حرّك الخريطة وحط الدبوس على العمارة بالظبط',
    this.showTiles = true,
  });

  @override
  State<QadoraMapPinPicker> createState() => _QadoraMapPinPickerState();
}

class _QadoraMapPinPickerState extends State<QadoraMapPinPicker> {
  final MapController _mapController = MapController();
  late GeoPoint _pin;
  bool _locating = false;
  String? _locateErrorAr;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialPoint;
    _pin = (initial != null && initial.isValid)
        ? initial
        : kQadoraDefaultMapCenter;
  }

  @override
  void didUpdateWidget(QadoraMapPinPicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = widget.initialPoint;
    // External move (e.g. GPS fix captured by the parent): recentre + pin.
    if (next != null && next.isValid && next != _pin) {
      _pin = next;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _mapController.move(LatLng(next.lat, next.lng), 17);
        }
      });
    }
  }

  void _emit(GeoPoint point) {
    final clean = GeoPoint(
      lat: clampLatitude(point.lat),
      lng: clampLongitude(point.lng),
      accuracyMeters: point.accuracyMeters,
    );
    if (clean == _pin && clean.accuracyMeters == _pin.accuracyMeters) {
      return;
    }
    setState(() => _pin = clean);
    widget.onPinChanged(clean);
  }

  Future<void> _locateMe() async {
    final locate = widget.onLocateMe;
    if (locate == null || _locating) return;
    setState(() {
      _locating = true;
      _locateErrorAr = null;
    });
    try {
      final point = await locate();
      if (!mounted) return;
      if (point == null || !point.isValid) {
        setState(() => _locateErrorAr =
            'تعذر تحديد موقعك الحالي — حرّك الدبوس يدويًا على الخريطة');
        return;
      }
      _mapController.move(LatLng(point.lat, point.lng), 17);
      _emit(point);
    } catch (_) {
      if (mounted) {
        setState(() => _locateErrorAr =
            'تعذر تحديد موقعك الحالي — حرّك الدبوس يدويًا على الخريطة');
      }
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: SizedBox(
            height: widget.height,
            child: Stack(
              children: [
                FlutterMap(
                  mapController: _mapController,
                  options: MapOptions(
                    initialCenter: LatLng(_pin.lat, _pin.lng),
                    initialZoom: 16,
                    minZoom: 5,
                    maxZoom: 19,
                    interactionOptions: InteractionOptions(
                      flags: widget.readOnly
                          ? InteractiveFlag.pinchZoom |
                              InteractiveFlag.doubleTapZoom
                          : InteractiveFlag.all &
                              ~InteractiveFlag.rotate,
                    ),
                    onTap: widget.readOnly
                        ? null
                        : (tapPosition, point) {
                            _mapController.move(point, _mapController.camera.zoom);
                            _emit(GeoPoint(
                                lat: point.latitude,
                                lng: point.longitude));
                          },
                    onPositionChanged: widget.readOnly
                        ? null
                        : (camera, hasGesture) {
                            if (!hasGesture) return;
                            _emit(GeoPoint(
                              lat: camera.center.latitude,
                              lng: camera.center.longitude,
                            ));
                          },
                  ),
                  children: [
                    if (widget.showTiles)
                      TileLayer(
                        urlTemplate: kQadoraOsmTileUrl,
                        userAgentPackageName: kQadoraMapUserAgent,
                        maxNativeZoom: 19,
                      ),
                    MarkerLayer(
                      markers: <Marker>[
                        Marker(
                          point: LatLng(_pin.lat, _pin.lng),
                          width: 44,
                          height: 44,
                          alignment: Alignment.topCenter,
                          child: const Icon(
                            Icons.location_on_rounded,
                            size: 42,
                            color: QadoraPalette.royalPurple,
                            shadows: <Shadow>[
                              Shadow(color: Colors.black38, blurRadius: 6),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                // Visible OSM attribution (tile licence requirement).
                PositionedDirectional(
                  start: 8,
                  bottom: 6,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 7, vertical: 3),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.88),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Text(
                      kQadoraMapAttribution,
                      key: ValueKey<String>('qadora_map_attribution'),
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: QadoraPalette.bodyInk,
                      ),
                    ),
                  ),
                ),
                if (!widget.readOnly && widget.onLocateMe != null)
                  PositionedDirectional(
                    end: 10,
                    bottom: 10,
                    child: FloatingActionButton.small(
                      key: const ValueKey<String>('qadora_map_locate_btn'),
                      heroTag: null,
                      tooltip: 'موقعي الحالي',
                      backgroundColor: Colors.white,
                      foregroundColor: QadoraPalette.royalPurple,
                      onPressed: _locating ? null : _locateMe,
                      child: _locating
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.2,
                                color: QadoraPalette.royalPurple,
                              ),
                            )
                          : const Icon(Icons.my_location_rounded),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            const Icon(Icons.push_pin_rounded,
                size: 17, color: QadoraPalette.royalPurple),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                widget.readOnly
                    ? 'الموقع المثبت على الخريطة'
                    : widget.pinLabelAr,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: QadoraPalette.bodyInk,
                ),
              ),
            ),
            Directionality(
              textDirection: TextDirection.ltr,
              child: Text(
                P1Formatters.toWesternDigits(formatGeoPointAr(_pin)),
                key: const ValueKey<String>('qadora_map_pin_coords'),
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: QadoraPalette.mutedInk,
                ),
              ),
            ),
          ],
        ),
        if (_locateErrorAr != null) ...[
          const SizedBox(height: 6),
          Text(
            _locateErrorAr!,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: QadoraPalette.crimson,
            ),
          ),
        ],
      ],
    );
  }
}

/// Read-only branch/location map with the pin on the branch.
class QadoraLocationMapView extends StatelessWidget {
  final GeoPoint point;
  final String titleAr;
  final String subtitleAr;
  final bool showTiles;

  const QadoraLocationMapView({
    super.key,
    required this.point,
    required this.titleAr,
    this.subtitleAr = '',
    this.showTiles = true,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          titleAr,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
        ),
        if (subtitleAr.trim().isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            subtitleAr,
            style: const TextStyle(
              fontSize: 12.5,
              color: QadoraPalette.mutedInk,
              height: 1.4,
            ),
          ),
        ],
        const SizedBox(height: 12),
        QadoraMapPinPicker(
          initialPoint: point,
          onPinChanged: (_) {},
          readOnly: true,
          height: 300,
          showTiles: showTiles,
        ),
      ],
    );
  }
}
