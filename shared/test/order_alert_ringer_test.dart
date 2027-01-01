import 'package:flutter_test/flutter_test.dart';
import 'package:p1_shared/p1_shared.dart';

class _FakePlayer implements OrderAlertPlayer {
  int starts = 0;
  int stops = 0;
  String lastTitle = '';

  @override
  Future<void> start({required String titleAr, required String bodyAr}) async {
    starts++;
    lastTitle = titleAr;
  }

  @override
  Future<void> stop() async {
    stops++;
  }
}

OrderModel _order(String id, OrderStatus status,
        {String branchId = 'b1', String? courierId}) =>
    OrderModel.fromJson(<String, dynamic>{
      'id': id,
      'status': status.name == 'ready' ? 'ready' : 'preparing',
      'branch_id': branchId,
      'courier_id': courierId,
    });

void main() {
  group('OrderAlertRinger single-stream state machine', () {
    test('starts once, updates text without overlap, stops when handled',
        () async {
      final player = _FakePlayer();
      final ringer = OrderAlertRinger(player);
      await ringer.sync(
          activeIds: {'o1'}, titleAr: 'طلب جديد', bodyAr: 'اقبل أو ارفض');
      expect(player.starts, 1);
      expect(ringer.isRinging, isTrue);
      // Same set + same text: no restart (no overlapping streams).
      await ringer.sync(
          activeIds: {'o1'}, titleAr: 'طلب جديد', bodyAr: 'اقبل أو ارفض');
      expect(player.starts, 1);
      // Second pending order: text refresh only.
      await ringer.sync(
          activeIds: {'o1', 'o2'}, titleAr: 'طلبان', bodyAr: 'اقبل أو ارفض');
      expect(player.starts, 2);
      expect(player.stops, 0);
      // One handled, one remains: keeps ringing.
      await ringer.sync(
          activeIds: {'o2'}, titleAr: 'طلب جديد', bodyAr: 'اقبل أو ارفض');
      expect(ringer.isRinging, isTrue);
      expect(player.stops, 0);
      // Last handled/expired/cancelled: stops immediately.
      await ringer.sync(activeIds: {}, titleAr: '', bodyAr: '');
      expect(player.stops, 1);
      expect(ringer.isRinging, isFalse);
      // Stopping again is a no-op.
      await ringer.stop();
      expect(player.stops, 1);
    });
  });

  group('courier ready eligibility', () {
    final ready = [
      _order('o1', OrderStatus.ready),
      _order('o2', OrderStatus.ready, branchId: 'b2'),
      _order('o3', OrderStatus.ready, courierId: 'other'),
      _order('o4', OrderStatus.preparing),
    ];

    test('online, free, own branch, unclaimed only', () {
      expect(
        eligibleReadyOrderIds(
          readyOrders: ready,
          isOnline: true,
          hasActiveOrder: false,
          courierId: 'me',
          courierBranchId: 'b1',
        ),
        {'o1'},
      );
    });

    test('offline or busy never rings', () {
      expect(
        eligibleReadyOrderIds(
          readyOrders: ready,
          isOnline: false,
          hasActiveOrder: false,
          courierId: 'me',
          courierBranchId: 'b1',
        ),
        isEmpty,
      );
      expect(
        eligibleReadyOrderIds(
          readyOrders: ready,
          isOnline: true,
          hasActiveOrder: true,
          courierId: 'me',
          courierBranchId: 'b1',
        ),
        isEmpty,
      );
    });

    test('claimed by me still rings; claimed by another stops', () {
      final mine = [_order('o1', OrderStatus.ready, courierId: 'me')];
      expect(
        eligibleReadyOrderIds(
          readyOrders: mine,
          isOnline: true,
          hasActiveOrder: false,
          courierId: 'me',
          courierBranchId: 'b1',
        ),
        {'o1'},
      );
      expect(
        eligibleReadyOrderIds(
          readyOrders: mine,
          isOnline: true,
          hasActiveOrder: false,
          courierId: 'someone-else',
          courierBranchId: 'b1',
        ),
        isEmpty,
      );
    });
  });

  test('branch approval window is 10 minutes in UI copy', () {
    expect(kBranchApprovalWindowMinutes, 10);
    final now = DateTime.now().millisecondsSinceEpoch;
    final label = QadoraLayout.formatAcceptDelayAr(
      acceptDeadlineAtMs: now + 10 * 60 * 1000,
      isOverdue: false,
      nowMs: now,
    );
    expect(label, contains('10:00'));
    expect(label, contains('مهلة الاعتماد 10 دقائق'));
  });
}
