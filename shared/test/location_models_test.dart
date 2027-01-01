import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:p1_shared/p1_shared.dart';

class _FakeTransport implements ApiTransport {
  String? lastMethod;
  Uri? lastUri;
  String? lastBody;
  Map<String, dynamic> reply = <String, dynamic>{};

  @override
  Future<RawHttpResponse> send({
    required String method,
    required Uri uri,
    required Map<String, String> headers,
    String? bodyText,
    Uint8List? bodyBytes,
    Duration timeout = const Duration(seconds: 8),
  }) async {
    lastMethod = method;
    lastUri = uri;
    lastBody = bodyText;
    return RawHttpResponse(statusCode: 200, bodyText: jsonEncode(reply));
  }
}

P1HttpClient _client(_FakeTransport transport, DiagnosticsLogger logger) =>
    P1HttpClient(
      config: ServerConfigController(storagePrefix: 'test_loc', logger: logger),
      logger: logger,
      clientAppName: 'test',
      transport: transport,
    );

void main() {
  group('geo helpers', () {
    test('validates pins and rejects 0,0 sentinel', () {
      expect(isValidLatLng(30.04, 31.23), isTrue);
      expect(isValidLatLng(0, 0), isFalse);
      expect(isValidLatLng(91, 31), isFalse);
      expect(isValidLatLng(null, 31), isFalse);
    });

    test('haversine distance is sane', () {
      const a = GeoPoint(lat: 30.0444, lng: 31.2357);
      const b = GeoPoint(lat: 30.0544, lng: 31.2357); // ~1.11 km north
      expect(haversineMeters(a, b), closeTo(1112, 30));
      expect(haversineMeters(a, a), 0);
    });

    test('edit/manage role gates', () {
      expect(canEditOrderLocation(OrderStatus.outForDelivery), isTrue);
      expect(canEditOrderLocation(OrderStatus.delivered), isFalse);
      expect(canEditOrderLocation(OrderStatus.cancelled), isFalse);
      expect(canRoleManageOrderLocation(UserRole.owner), isTrue);
      expect(canRoleManageOrderLocation(UserRole.branchStaff), isTrue);
      expect(canRoleManageOrderLocation(UserRole.courier), isFalse);
      expect(canRoleManageOrderLocation(UserRole.customer), isFalse);
    });
  });

  group('quote parsing aliases', () {
    test('nested quote contract', () {
      final q = OrderLocationQuote.fromJson(<String, dynamic>{
        'ok': true,
        'quote': <String, dynamic>{
          'distanceKm': 7.5,
          'deliveryFeePiasters': 4500,
          'feeDifferencePiasters': 2000,
          'insideZone': false,
          'requiresBranchApproval': true,
        },
      });
      expect(q.distanceKm, 7.5);
      expect(q.feeDifferencePiasters, 2000);
      expect(q.hasExtraFee, isTrue);
      expect(q.insideZone, isFalse);
      expect(q.requiresBranchApproval, isTrue);
    });

    test('flat snake_case aliases, approval defaults from zone', () {
      final q = OrderLocationQuote.fromJson(<String, dynamic>{
        'distance_km': '2.0',
        'delivery_fee_piasters': 2500,
        'extra_fee_piasters': 0,
        'inside_zone': 0,
      });
      expect(q.insideZone, isFalse);
      expect(q.requiresBranchApproval, isTrue);
      expect(q.hasExtraFee, isFalse);
    });
  });

  group('pending location change parsing', () {
    test('nested pending change', () {
      final p = PendingLocationChange.tryParse(<String, dynamic>{
        'pendingLocationChange': <String, dynamic>{
          'lat': 30.1,
          'lng': 31.3,
          'label': 'الشغل',
          'area': 'مدينة نصر',
          'street': 'شارع مصطفى النحاس',
          'feeDifferencePiasters': 1500,
          'status': 'pending_approval',
        },
      });
      expect(p, isNotNull);
      expect(p!.isPending, isTrue);
      expect(p.point.lat, 30.1);
      expect(p.addressSummaryAr, contains('مدينة نصر'));
    });

    test('flat fields + rejected status; none when absent', () {
      final p = PendingLocationChange.tryParse(<String, dynamic>{
        'pending_lat': 30.1,
        'pending_lng': 31.3,
        'location_change_status': 'rejected',
        'reject_reason': 'خارج النطاق',
      });
      expect(p!.status, LocationChangeStatus.rejected);
      expect(p.rejectReason, 'خارج النطاق');
      expect(PendingLocationChange.tryParse(<String, dynamic>{}), isNull);
    });

    test('order model carries pending change', () {
      final order = OrderModel.fromJson(<String, dynamic>{
        'id': 'o1',
        'status': 'out_for_delivery',
        'delivery_lat': 30.0,
        'delivery_lng': 31.2,
        'pendingLocationChange': <String, dynamic>{
          'lat': 30.2,
          'lng': 31.4,
          'status': 'pending',
        },
      });
      expect(order.pendingLocationChange?.isPending, isTrue);
      expect(order.deliveryLat, 30.0);
    });
  });

  group('geofence rejection', () {
    test('parses distance/accuracy aliases and guides courier', () {
      final r = GeofenceRejection.fromDetails(<String, dynamic>{
        'distanceMeters': 850,
        'accuracyMeters': 25,
        'allowedRadiusMeters': 150,
      });
      expect(r.distanceMeters, 850);
      expect(r.guidanceAr, contains('850 متر'));
      expect(r.guidanceAr, contains('150 متر'));
      expect(r.guidanceAr, contains('قرّب'));
      expect(isGeofenceErrorCode('GEOFENCE_TOO_FAR'), isTrue);
      expect(isGeofenceErrorCode('OTP_VERIFICATION_REQUIRED'), isFalse);
    });
  });

  group('gateway contracts', () {
    test('customer quote/confirm endpoints + acceptExtraFee', () async {
      final transport = _FakeTransport()
        ..reply = <String, dynamic>{
          'quote': <String, dynamic>{
            'distanceKm': 6,
            'deliveryFeePiasters': 4000,
            'feeDifferencePiasters': 1500,
            'insideZone': false,
            'requiresBranchApproval': true,
          },
        };
      final gateway = RemoteCustomerGateway(_client(transport, DiagnosticsLogger()));
      final quote = await gateway.quoteOrderLocationChange(
        orderId: 'o1',
        point: const GeoPoint(lat: 30.1, lng: 31.3),
        label: 'البيت',
        area: 'المنطقة',
        street: 'شارع 1',
      );
      expect(transport.lastUri!.path, '/api/v1/orders/o1/location/quote');
      expect(quote.feeDifferencePiasters, 1500);

      transport.reply = <String, dynamic>{
        'order': <String, dynamic>{'id': 'o1', 'status': 'preparing'},
      };
      await gateway.confirmOrderLocationChange(
        orderId: 'o1',
        point: const GeoPoint(lat: 30.1, lng: 31.3),
        label: 'البيت',
        area: 'المنطقة',
        street: 'شارع 1',
        acceptExtraFee: true,
      );
      expect(transport.lastUri!.path, '/api/v1/orders/o1/location/confirm');
      final body = jsonDecode(transport.lastBody!) as Map<String, dynamic>;
      expect(body['acceptExtraFee'], isTrue);
      expect(body['lat'], 30.1);
    });

    test('branch approve/reject + geofence override endpoints', () async {
      final transport = _FakeTransport()
        ..reply = <String, dynamic>{
          'order': <String, dynamic>{'id': 'o1', 'status': 'preparing'},
        };
      final gateway = RemoteBranchGateway(_client(transport, DiagnosticsLogger()));
      await gateway.decideOrderLocationChange(orderId: 'o1', approve: true);
      expect(transport.lastUri!.path,
          '/api/v1/admin/orders/o1/location-change/approve');
      await gateway.decideOrderLocationChange(
          orderId: 'o1', approve: false, reason: 'خارج النطاق');
      expect(transport.lastUri!.path,
          '/api/v1/admin/orders/o1/location-change/reject');
      await gateway.overrideDeliveryGeofence(
          orderId: 'o1', reason: 'العميل استلم عند البوابة', pin: '1234');
      expect(transport.lastUri!.path,
          '/api/v1/admin/orders/o1/deliver-override');
      final body = jsonDecode(transport.lastBody!) as Map<String, dynamic>;
      expect(body['reason'], 'العميل استلم عند البوابة');
      expect(body['pin'], '1234');
    });

    test('courier deliver sends GPS + accuracy', () async {
      final transport = _FakeTransport()
        ..reply = <String, dynamic>{
          'order': <String, dynamic>{'id': 'o1', 'status': 'delivered'},
        };
      final gateway =
          RemoteCourierGateway(_client(transport, DiagnosticsLogger()));
      await gateway.deliverOrderWithPin(
        orderId: 'o1',
        pin: '1234',
        lat: 30.1,
        lng: 31.3,
        accuracyMeters: 12,
      );
      final body = jsonDecode(transport.lastBody!) as Map<String, dynamic>;
      expect(body['lat'], 30.1);
      expect(body['accuracyMeters'], 12);
    });
  });

  group('map pin picker widget', () {
    testWidgets('shows pin, attribution, coords; locate-me moves pin',
        (tester) async {
      GeoPoint? emitted;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: QadoraMapPinPicker(
            initialPoint: const GeoPoint(lat: 30.0444, lng: 31.2357),
            showTiles: false,
            onLocateMe: () async =>
                const GeoPoint(lat: 30.1, lng: 31.3, accuracyMeters: 9),
            onPinChanged: (p) => emitted = p,
          ),
        ),
      ));
      await tester.pump();
      expect(find.byKey(const ValueKey<String>('qadora_map_attribution')),
          findsOneWidget);
      expect(find.text(kQadoraMapAttribution), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('qadora_map_pin_coords')),
          findsOneWidget);
      await tester.tap(find.byKey(const ValueKey<String>('qadora_map_locate_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(emitted?.lat, 30.1);
      expect(emitted?.accuracyMeters, 9);
    });

    testWidgets('read-only branch view shows title + pin', (tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
          body: QadoraLocationMapView(
            point: GeoPoint(lat: 30.05, lng: 31.33),
            titleAr: 'قدورة — الفرع الأول',
            subtitleAr: 'الشارع الرئيسي',
            showTiles: false,
          ),
        ),
      ));
      await tester.pump();
      expect(find.text('قدورة — الفرع الأول'), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('qadora_map_locate_btn')),
          findsNothing);
    });
  });
}
