import type { IDatabaseAdapter } from '../contracts/database.ts';
import { OrderPricingCalculator } from '../domain/pricing.ts';
import { buildThermalReceipt, type ThermalReceiptPayload } from '../domain/receipt_builder.ts';
import { BranchRoutingService, haversineDistanceKm } from '../domain/routing.ts';
import {
  OrderStateMachine,
  OrderTransitionError,
  sanitizeOrderForRole,
} from '../domain/state_machine.ts';
import type { OrderStatus, RequestedOrderItem, UserRecord } from '../domain/types.ts';
import { constantTimeEqual, generateNumericCode } from '../security/crypto.ts';
import { PushEventService } from '../services/push_event_service.ts';
import { CatalogRepository } from './catalog_repository.ts';

export class OrderRepository {
  private readonly db: IDatabaseAdapter;
  private readonly catalog: CatalogRepository;
  private readonly pushEvents: PushEventService;
  private readonly routing: BranchRoutingService;
  private readonly pricing: OrderPricingCalculator;
  private readonly stateMachine: OrderStateMachine;

  constructor(db: IDatabaseAdapter, catalog: CatalogRepository, pushEvents?: PushEventService) {
    this.db = db;
    this.catalog = catalog;
    this.pushEvents = pushEvents ?? new PushEventService(db);
    this.routing = new BranchRoutingService();
    this.pricing = new OrderPricingCalculator();
    this.stateMachine = new OrderStateMachine();
  }

  /** One query for the items of many orders (kills the old N+1 pattern). */
  private async itemsByOrderId(
    orderIds: readonly string[],
  ): Promise<Map<string, Array<Record<string, unknown>>>> {
    const map = new Map<string, Array<Record<string, unknown>>>();
    if (orderIds.length === 0) return map;
    const placeholders = orderIds.map(() => '?').join(', ');
    const rows = await this.db.queryAll<Record<string, unknown>>(
      `SELECT * FROM order_items WHERE order_id IN (${placeholders}) ORDER BY id ASC`,
      [...orderIds],
    );
    for (const row of rows) {
      const key = String(row.order_id);
      const list = map.get(key) ?? [];
      list.push(row);
      map.set(key, list);
    }
    return map;
  }

  async createOrder(params: {
    readonly customer: UserRecord;
    readonly idempotencyKey: string;
    readonly lat?: number | null;
    readonly lng?: number | null;
    readonly label: string;
    readonly area: string;
    readonly street: string;
    readonly landmark?: string;
    readonly manualBranchId?: string | null;
    readonly voucherCode?: string | null;
    readonly customerNote?: string;
    readonly items: readonly RequestedOrderItem[];
    readonly slaAcceptSeconds: number;
    readonly nowMs?: number;
  }): Promise<{ readonly order: Record<string, unknown>; readonly deduplicated: boolean }> {
    const idemKey = params.idempotencyKey.trim();
    if (idemKey.length < 4 || idemKey.length > 128) {
      throw new OrderTransitionError('مفتاح منع تكرار الطلب (Idempotency-Key) مطلوب وغير صالح', 400);
    }

    // 1. Idempotency check BEFORE creating anything
    const existing = await this.db.queryFirst<Record<string, unknown>>(
      'SELECT * FROM orders WHERE customer_id = ? AND idempotency_key = ?',
      [params.customer.id, idemKey],
    );
    if (existing) {
      const full = await this.getOrderDetail(String(existing.id), params.customer);
      return { order: full, deduplicated: true };
    }

    const street = params.street.trim();
    const area = params.area.trim() || 'القاهرة';
    const label = params.label.trim() || 'عنوان التوصيل';
    const landmark = (params.landmark ?? '').trim().slice(0, 160);
    if (street.length < 3) {
      throw new OrderTransitionError('من فضلك أدخل عنوان التوصيل بالتفصيل', 400);
    }

    const nowMs = params.nowMs ?? Date.now();

    // 2. Deterministic server-side branch routing
    const branches = await this.catalog.listBranches();
    const menusByBranch = await this.catalog.getMenusByBranchMap(branches);
    const decision = this.routing.resolve({
      branches,
      menusByBranchId: menusByBranch,
      lat: params.lat,
      lng: params.lng,
      area,
      street,
      manualBranchId: params.manualBranchId,
      requiredItemIds: params.items.map((i) => i.itemId),
    });

    const selectedBranch = decision.selectedBranch;
    const branchMenu = menusByBranch.get(selectedBranch.id);
    if (!branchMenu) {
      throw new OrderTransitionError('تعذر تحميل منيو الفرع المختار', 500);
    }

    // 3. Deterministic server-side integer piaster pricing (never trust client price!)
    const voucher =
      params.voucherCode && params.voucherCode.trim().length > 0
        ? await this.catalog.findVoucher(params.voucherCode)
        : null;
    if (params.voucherCode && params.voucherCode.trim().length > 0 && !voucher) {
      throw new OrderTransitionError('كود الخصم غير صالح أو منتهي', 400);
    }
    const alreadyUsed = voucher
      ? await this.catalog.isVoucherRedeemedByCustomer(params.customer.id, voucher.code)
      : false;

    const breakdown = this.pricing.calculate({
      requestedItems: params.items,
      branchMenuById: branchMenu,
      branchDeliveryFeePiasters: selectedBranch.deliveryFeePiasters,
      voucher,
      voucherAlreadyUsed: alreadyUsed,
    });

    // 4. Generate unique Qadora human-readable order number (QD-*) + 4-digit delivery PIN
    const orderId = `ord_${crypto.randomUUID()}`;
    const shortSeq = String(nowMs % 100000).padStart(5, '0');
    const randSuffix = generateNumericCode(2);
    const orderNumber = `QD-${shortSeq}${randSuffix}`;
    const deliveryPin = generateNumericCode(4);
    const acceptDeadlineAt = nowMs + params.slaAcceptSeconds * 1000;

    const statements: Array<{ sql: string; params: Array<string | number | null> }> = [
      {
        sql: `INSERT INTO orders (
                id, order_number, customer_id, customer_name, customer_phone,
                idempotency_key, branch_id, routed_automatically, routing_reason,
                distance_km, eta_minutes, delivery_label, delivery_street, delivery_area,
                delivery_landmark, delivery_lat, delivery_lng, status, subtotal_piasters,
                discount_piasters, delivery_fee_piasters, total_piasters, voucher_code,
                payment_method, customer_note, delivery_pin, accept_deadline_at, created_at, updated_at
              ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'pending_acceptance', ?, ?, ?, ?, ?, 'cod', ?, ?, ?, ?, ?)`,
        params: [
          orderId,
          orderNumber,
          params.customer.id,
          params.customer.name,
          params.customer.phone,
          idemKey,
          selectedBranch.id,
          decision.routedAutomatically ? 1 : 0,
          decision.routingReasonAr,
          decision.distanceKm,
          decision.etaMinutes,
          label,
          street,
          area,
          landmark,
          params.lat ?? null,
          params.lng ?? null,
          breakdown.subtotalPiasters,
          breakdown.discountPiasters,
          breakdown.deliveryFeePiasters,
          breakdown.totalPiasters,
          breakdown.appliedVoucherCode,
          (params.customerNote ?? '').trim().slice(0, 300),
          deliveryPin,
          acceptDeadlineAt,
          nowMs,
          nowMs,
        ],
      },
    ];

    for (const line of breakdown.lines) {
      statements.push({
        sql: `INSERT INTO order_items (
                id, order_id, item_id, name_ar, image_url_snapshot, item_note,
                mods_summary_ar, options_snapshot_json, unit_price_piasters, qty, line_total_piasters
              ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
        params: [
          `oli_${crypto.randomUUID()}`,
          orderId,
          line.itemId,
          line.nameAr,
          line.imageUrlSnapshot,
          line.itemNote,
          line.modsSummaryAr,
          line.optionsSnapshotJson,
          line.unitPricePiasters,
          line.qty,
          line.lineTotalPiasters,
        ],
      });
    }

    if (breakdown.appliedVoucherCode) {
      statements.push({
        sql: `INSERT INTO voucher_redemptions (customer_id, voucher_code, order_id, redeemed_at)
              VALUES (?, ?, ?, ?)`,
        params: [params.customer.id, breakdown.appliedVoucherCode, orderId, nowMs],
      });
    }

    statements.push({
      sql: `INSERT INTO order_audit_logs (
              id, order_id, actor_id, actor_role, action, from_status, to_status,
              from_branch_id, to_branch_id, reason, meta_json, created_at
            ) VALUES (?, ?, ?, 'customer', 'order_created_and_routed', NULL, 'pending_acceptance', NULL, ?, ?, ?, ?)`,
      params: [
        `aud_${crypto.randomUUID()}`,
        orderId,
        params.customer.id,
        selectedBranch.id,
        decision.routingReasonAr,
        JSON.stringify({
          distanceKm: decision.distanceKm,
          etaMinutes: decision.etaMinutes,
          routedAutomatically: decision.routedAutomatically,
          totalPiasters: breakdown.totalPiasters,
        }),
        nowMs,
      ],
    });

    statements.push({
      sql: `INSERT INTO customer_notifications (id, user_id, order_id, title_ar, body_ar, is_read, created_at)
            VALUES (?, ?, ?, ?, ?, 0, ?)`,
      params: [
        `ntf_${crypto.randomUUID()}`,
        params.customer.id,
        orderId,
        `تم استلام طلبك ${orderNumber}`,
        `تم توجيه الطلب إلى «${selectedBranch.nameAr}» — الزمن المتوقع ${decision.etaMinutes} دقيقة.`,
        nowMs,
      ],
    });

    try {
      await this.db.batch(statements);
    } catch (err) {
      const raceExisting = await this.db.queryFirst<Record<string, unknown>>(
        'SELECT * FROM orders WHERE customer_id = ? AND idempotency_key = ?',
        [params.customer.id, idemKey],
      );
      if (raceExisting) {
        const full = await this.getOrderDetail(String(raceExisting.id), params.customer);
        return { order: full, deduplicated: true };
      }
      throw err;
    }

    await this.pushEvents.emit({
      eventType: 'order_created',
      orderId,
      branchId: selectedBranch.id,
      customerId: params.customer.id,
      targetRoles: ['branch_staff', 'owner'],
      titleAr: `طلب جديد ${orderNumber}`,
      bodyAr: `طلب جديد على «${selectedBranch.nameAr}» بقيمة ${Math.floor(breakdown.totalPiasters / 100)} ج.م بانتظار القبول`,
      soundKey: 'urgent_order',
      nowMs,
    });

    const created = await this.getOrderDetail(orderId, params.customer, nowMs);
    return { order: created, deduplicated: false };
  }

  async getOrderDetail(
    orderId: string,
    viewer: UserRecord,
    nowMs: number = Date.now(),
  ): Promise<Record<string, unknown>> {
    const raw = await this.db.queryFirst<Record<string, unknown>>(
      `SELECT o.*, b.name_ar AS branch_name_ar, b.address_ar AS branch_address_ar,
              b.lat AS branch_lat, b.lng AS branch_lng,
              b.printer_ip AS branch_printer_ip, b.printer_port AS branch_printer_port
       FROM orders o
       JOIN branches b ON b.id = o.branch_id
       WHERE o.id = ?`,
      [orderId],
    );
    if (!raw) {
      throw new OrderTransitionError('الطلب غير موجود', 404);
    }

    this.assertCanViewOrder(raw, viewer);

    const [items, audits] = await Promise.all([
      this.db.queryAll<Record<string, unknown>>(
        'SELECT * FROM order_items WHERE order_id = ? ORDER BY id ASC',
        [orderId],
      ),
      this.db.queryAll<Record<string, unknown>>(
        'SELECT * FROM order_audit_logs WHERE order_id = ? ORDER BY created_at ASC',
        [orderId],
      ),
    ]);

    const sanitized = sanitizeOrderForRole(raw, viewer.role, nowMs, viewer.id);
    let receipt: ThermalReceiptPayload | null = null;
    if (viewer.role === 'branch_staff' || viewer.role === 'owner') {
      receipt = buildThermalReceipt({
        order: raw,
        items,
        branch: {
          nameAr: String(raw.branch_name_ar),
          addressAr: String(raw.branch_address_ar),
          printerIp: String(raw.branch_printer_ip ?? ''),
          printerPort: Number(raw.branch_printer_port ?? 9100),
        },
      });
    }

    return {
      ...sanitized,
      items,
      auditLogs: audits,
      ...(receipt ? { receipt } : {}),
    };
  }

  private assertCanViewOrder(rawOrder: Record<string, unknown>, viewer: UserRecord): void {
    if (viewer.role === 'owner') return;
    if (viewer.role === 'customer' && String(rawOrder.customer_id) === viewer.id) return;
    if (viewer.role === 'branch_staff') {
      if (viewer.branchId && String(rawOrder.branch_id) === viewer.branchId) return;
    }
    if (viewer.role === 'courier') {
      const status = String(rawOrder.status);
      if ((status === 'ready' && viewer.isOnline) || String(rawOrder.courier_id ?? '') === viewer.id) {
        return;
      }
    }
    throw new OrderTransitionError('غير مصرح لك بالوصول إلى بيانات هذا الطلب', 403);
  }

  async listOrdersForViewer(params: {
    readonly viewer: UserRecord;
    readonly branchIdFilter?: string | null;
    readonly statusFilter?: string | null;
    readonly nowMs?: number;
  }): Promise<Array<Record<string, unknown>>> {
    const nowMs = params.nowMs ?? Date.now();
    const clauses: string[] = [];
    const sqlParams: Array<string | number | null> = [];

    if (params.viewer.role === 'customer') {
      clauses.push('o.customer_id = ?');
      sqlParams.push(params.viewer.id);
    } else if (params.viewer.role === 'branch_staff') {
      const bId = params.viewer.branchId;
      if (bId) {
        clauses.push('o.branch_id = ?');
        sqlParams.push(bId);
      } else {
        clauses.push('1 = 0');
      }
      // Cancelled-before-acceptance orders disappear from the branch's active list
      if (!params.statusFilter) {
        clauses.push("o.status != 'cancelled'");
      }
    } else if (params.viewer.role === 'courier') {
      clauses.push('o.courier_id = ?');
      sqlParams.push(params.viewer.id);
    } else if (params.viewer.role === 'owner') {
      if (params.branchIdFilter) {
        clauses.push('o.branch_id = ?');
        sqlParams.push(params.branchIdFilter);
      }
    }

    if (params.statusFilter) {
      clauses.push('o.status = ?');
      sqlParams.push(params.statusFilter);
    }

    const whereSql = clauses.length > 0 ? `WHERE ${clauses.join(' AND ')}` : '';
    const rows = await this.db.queryAll<Record<string, unknown>>(
      `SELECT o.*, b.name_ar AS branch_name_ar, b.address_ar AS branch_address_ar,
              b.lat AS branch_lat, b.lng AS branch_lng
       FROM orders o
       JOIN branches b ON b.id = o.branch_id
       ${whereSql}
       ORDER BY o.created_at DESC
       LIMIT 100`,
      sqlParams,
    );

    const itemsMap = await this.itemsByOrderId(rows.map((r) => String(r.id)));
    return rows.map((r) => ({
      ...sanitizeOrderForRole(r, params.viewer.role, nowMs, params.viewer.id),
      items: itemsMap.get(String(r.id)) ?? [],
    }));
  }

  /**
   * Customer atomic cancellation BEFORE branch acceptance (`pending_acceptance` only).
   * Resolves race conditions deterministically with `WHERE id = ? AND status = 'pending_acceptance'`.
   * Restores redeemed voucher if one was applied to this order.
   */
  async cancelOrderByCustomer(params: {
    readonly orderId: string;
    readonly customer: UserRecord;
    readonly reason?: string;
    readonly nowMs?: number;
  }): Promise<Record<string, unknown>> {
    if (params.customer.role !== 'customer') {
      throw new OrderTransitionError('إلغاء الطلب متاح للعميل صاحب الطلب فقط', 403);
    }

    const nowMs = params.nowMs ?? Date.now();
    const raw = await this.db.queryFirst<Record<string, unknown>>(
      'SELECT o.*, b.name_ar AS branch_name_ar FROM orders o JOIN branches b ON b.id = o.branch_id WHERE o.id = ?',
      [params.orderId],
    );
    if (!raw) throw new OrderTransitionError('الطلب غير موجود', 404);
    if (String(raw.customer_id) !== params.customer.id) {
      throw new OrderTransitionError('لا يمكنك إلغاء طلب لا يخص حسابك', 403);
    }

    this.stateMachine.assertCanTransition({
      from: String(raw.status) as OrderStatus,
      to: 'cancelled',
      actorRole: params.customer.role,
    });

    const cleanReason = (params.reason ?? '').trim().slice(0, 200) || 'إلغاء من العميل قبل قبول الفرع';

    const updateRes = await this.db.execute(
      `UPDATE orders
       SET status = 'cancelled',
           cancelled_at = ?,
           cancelled_by_role = 'customer',
           cancel_reason = ?,
           updated_at = ?
       WHERE id = ? AND customer_id = ? AND status = 'pending_acceptance'`,
      [nowMs, cleanReason, nowMs, params.orderId, params.customer.id],
    );

    if (updateRes.changes === 0) {
      throw new OrderTransitionError(
        'تعذر إلغاء الطلب لأن الفرع قبله وبدأ التحضير بالفعل',
        409,
      );
    }

    const followUpStmts: Array<{ sql: string; params: Array<string | number | null> }> = [
      {
        sql: `INSERT INTO order_audit_logs (
                id, order_id, actor_id, actor_role, action, from_status, to_status,
                from_branch_id, to_branch_id, reason, meta_json, created_at
              ) VALUES (?, ?, ?, 'customer', 'customer_cancelled_before_accept', 'pending_acceptance', 'cancelled', ?, ?, ?, ?, ?)`,
        params: [
          `aud_${crypto.randomUUID()}`,
          params.orderId,
          params.customer.id,
          String(raw.branch_id),
          String(raw.branch_id),
          cleanReason,
          JSON.stringify({ voucherRestored: Boolean(raw.voucher_code) }),
          nowMs,
        ],
      },
      {
        sql: `INSERT INTO customer_notifications (id, user_id, order_id, title_ar, body_ar, is_read, created_at)
              VALUES (?, ?, ?, ?, ?, 0, ?)`,
        params: [
          `ntf_${crypto.randomUUID()}`,
          params.customer.id,
          params.orderId,
          `تم إلغاء طلبك ${raw.order_number}`,
          raw.voucher_code
            ? `تم إلغاء الطلب قبل قبول الفرع واسترجاع الكوبون ${raw.voucher_code} لحسابك.`
            : 'تم إلغاء الطلب بنجاح قبل قبول الفرع.',
          nowMs,
        ],
      },
    ];

    if (raw.voucher_code) {
      followUpStmts.push({
        sql: 'DELETE FROM voucher_redemptions WHERE customer_id = ? AND order_id = ?',
        params: [params.customer.id, params.orderId],
      });
    }

    await this.db.batch(followUpStmts);

    await this.pushEvents.emit({
      eventType: 'order_cancelled',
      orderId: params.orderId,
      branchId: String(raw.branch_id),
      customerId: params.customer.id,
      targetRoles: ['branch_staff', 'owner', 'customer'],
      titleAr: `تم إلغاء الطلب ${raw.order_number}`,
      bodyAr: `ألغى العميل الطلب ${raw.order_number} قبل قبول الفرع وتمت إزالته من قائمة الانتظار.`,
      soundKey: 'alert_warning',
      nowMs,
    });

    return this.getOrderDetail(params.orderId, params.customer, nowMs);
  }

  async acceptOrder(params: {
    readonly orderId: string;
    readonly actor: UserRecord;
    readonly nowMs?: number;
  }): Promise<{ readonly order: Record<string, unknown>; readonly receipt: ThermalReceiptPayload }> {
    const nowMs = params.nowMs ?? Date.now();
    const raw = await this.db.queryFirst<Record<string, unknown>>(
      `SELECT o.*, b.name_ar AS branch_name_ar, b.address_ar AS branch_address_ar,
              b.printer_ip AS branch_printer_ip, b.printer_port AS branch_printer_port
       FROM orders o JOIN branches b ON b.id = o.branch_id WHERE o.id = ?`,
      [params.orderId],
    );
    if (!raw) throw new OrderTransitionError('الطلب غير موجود', 404);

    if (
      params.actor.role === 'branch_staff' &&
      params.actor.branchId !== String(raw.branch_id)
    ) {
      throw new OrderTransitionError('لا يمكنك قبول طلب موجه لفرع آخر', 403);
    }

    this.stateMachine.assertCanTransition({
      from: String(raw.status) as OrderStatus,
      to: 'preparing',
      actorRole: params.actor.role,
    });

    // Atomic state transition resolving concurrent accept/cancel race!
    const updateRes = await this.db.execute(
      `UPDATE orders
       SET status = 'preparing',
           accepted_by = ?,
           accepted_at = ?,
           receipt_printed_at = NULL,
           updated_at = ?
       WHERE id = ? AND status = 'pending_acceptance'`,
      [params.actor.name, nowMs, nowMs, params.orderId],
    );

    if (updateRes.changes === 0) {
      throw new OrderTransitionError(
        'تعذر قبول الطلب — تم إلغاؤه من العميل أو قبوله مسبقًا',
        409,
      );
    }

    await this.db.batch([
      {
        sql: `INSERT INTO order_audit_logs (
                id, order_id, actor_id, actor_role, action, from_status, to_status,
                from_branch_id, to_branch_id, reason, meta_json, created_at
              ) VALUES (?, ?, ?, ?, 'branch_accepted_receipt_prepared', 'pending_acceptance', 'preparing', ?, ?, ?, '{}', ?)`,
        params: [
          `aud_${crypto.randomUUID()}`,
          params.orderId,
          params.actor.id,
          params.actor.role,
          String(raw.branch_id),
          String(raw.branch_id),
          `تم قبول الطلب وتجهيز إيصال الطباعة بواسطة ${params.actor.name} — حالة الطباعة الفعلية تظهر في برنامج الفرع`,
          nowMs,
        ],
      },
      {
        sql: `INSERT INTO customer_notifications (id, user_id, order_id, title_ar, body_ar, is_read, created_at)
              VALUES (?, ?, ?, ?, ?, 0, ?)`,
        params: [
          `ntf_${crypto.randomUUID()}`,
          String(raw.customer_id),
          params.orderId,
          `جارٍ تحضير طلبك ${raw.order_number}`,
          `قبل «${raw.branch_name_ar}» طلبك وبدأ المطبخ في التحضير الآن.`,
          nowMs,
        ],
      },
    ]);

    await this.pushEvents.emit({
      eventType: 'order_accepted',
      orderId: params.orderId,
      branchId: String(raw.branch_id),
      customerId: String(raw.customer_id),
      targetRoles: ['customer', 'branch_staff', 'owner'],
      titleAr: `جارٍ تحضير طلبك ${raw.order_number}`,
      bodyAr: `قبل «${raw.branch_name_ar}» طلبك وبدأ التحضير`,
      soundKey: 'order_update',
      nowMs,
    });

    const items = await this.db.queryAll<Record<string, unknown>>(
      'SELECT * FROM order_items WHERE order_id = ?',
      [params.orderId],
    );
    const receipt = buildThermalReceipt({
      order: raw,
      items,
      branch: {
        nameAr: String(raw.branch_name_ar),
        addressAr: String(raw.branch_address_ar),
        printerIp: String(raw.branch_printer_ip ?? ''),
        printerPort: Number(raw.branch_printer_port ?? 9100),
      },
    });
    const order = await this.getOrderDetail(params.orderId, params.actor, nowMs);
    return { order, receipt };
  }

  async markOrderReady(params: {
    readonly orderId: string;
    readonly actor: UserRecord;
    readonly nowMs?: number;
  }): Promise<Record<string, unknown>> {
    const nowMs = params.nowMs ?? Date.now();
    const raw = await this.db.queryFirst<Record<string, unknown>>(
      'SELECT o.*, b.name_ar AS branch_name_ar FROM orders o JOIN branches b ON b.id = o.branch_id WHERE o.id = ?',
      [params.orderId],
    );
    if (!raw) throw new OrderTransitionError('الطلب غير موجود', 404);

    if (
      params.actor.role === 'branch_staff' &&
      params.actor.branchId !== String(raw.branch_id)
    ) {
      throw new OrderTransitionError('لا يمكنك تعديل طلب خاص بفرع آخر', 403);
    }

    this.stateMachine.assertCanTransition({
      from: String(raw.status) as OrderStatus,
      to: 'ready',
      actorRole: params.actor.role,
    });

    const updateRes = await this.db.execute(
      `UPDATE orders SET status = 'ready', ready_at = ?, updated_at = ? WHERE id = ? AND status = 'preparing'`,
      [nowMs, nowMs, params.orderId],
    );
    if (updateRes.changes === 0) {
      throw new OrderTransitionError('تعذر تحديث حالة الطلب إلى جاهز', 409);
    }

    await this.db.batch([
      {
        sql: `INSERT INTO order_audit_logs (
                id, order_id, actor_id, actor_role, action, from_status, to_status,
                from_branch_id, to_branch_id, reason, meta_json, created_at
              ) VALUES (?, ?, ?, ?, 'order_marked_ready', 'preparing', 'ready', ?, ?, ?, '{}', ?)`,
        params: [
          `aud_${crypto.randomUUID()}`,
          params.orderId,
          params.actor.id,
          params.actor.role,
          String(raw.branch_id),
          String(raw.branch_id),
          `تم تجهيز الطلب للاستلام في ${raw.branch_name_ar}`,
          nowMs,
        ],
      },
      {
        sql: `INSERT INTO customer_notifications (id, user_id, order_id, title_ar, body_ar, is_read, created_at)
              VALUES (?, ?, ?, ?, ?, 0, ?)`,
        params: [
          `ntf_${crypto.randomUUID()}`,
          String(raw.customer_id),
          params.orderId,
          `طلبك ${raw.order_number} جاهز لاستلام الدليفري`,
          `الطلب جاهز الآن على الكاونتر وبانتظار استلام مندوب التوصيل.`,
          nowMs,
        ],
      },
    ]);

    await this.pushEvents.emit({
      eventType: 'order_ready',
      orderId: params.orderId,
      branchId: String(raw.branch_id),
      customerId: String(raw.customer_id),
      targetRoles: ['courier', 'customer', 'branch_staff', 'owner'],
      titleAr: `طلب جاهز للاستلام ${raw.order_number}`,
      bodyAr: `طلب جاهز في «${raw.branch_name_ar}» بانتظار استلام المندوب`,
      soundKey: 'ready_pickup',
      nowMs,
    });

    return this.getOrderDetail(params.orderId, params.actor, nowMs);
  }

  async transferOrderBranch(params: {
    readonly orderId: string;
    readonly targetBranchId: string;
    readonly reason: string;
    readonly actor: UserRecord;
    readonly slaAcceptSeconds: number;
    readonly nowMs?: number;
  }): Promise<Record<string, unknown>> {
    if (params.actor.role !== 'owner' && params.actor.role !== 'branch_staff') {
      throw new OrderTransitionError('غير مصرح بتحويل الطلب', 403);
    }

    const nowMs = params.nowMs ?? Date.now();
    const raw = await this.db.queryFirst<Record<string, unknown>>(
      'SELECT * FROM orders WHERE id = ?',
      [params.orderId],
    );
    if (!raw) throw new OrderTransitionError('الطلب غير موجود', 404);

    const status = String(raw.status) as OrderStatus;
    if (status !== 'pending_acceptance' && status !== 'preparing') {
      throw new OrderTransitionError('لا يمكن تحويل الطلب بعد تجهيزه أو خروجه مع الدليفري', 409);
    }
    if (
      params.actor.role === 'branch_staff' &&
      params.actor.branchId !== String(raw.branch_id)
    ) {
      throw new OrderTransitionError('لا يمكنك تحويل طلب خاص بفرع آخر', 403);
    }
    if (String(raw.branch_id) === params.targetBranchId) {
      throw new OrderTransitionError('الطلب موجه بالفعل لهذا الفرع', 400);
    }

    const targetBranch = await this.catalog.getBranchById(params.targetBranchId);
    if (!targetBranch) throw new OrderTransitionError('الفرع المستهدف غير موجود', 404);
    if (!targetBranch.isOpen) {
      throw new OrderTransitionError(`لا يمكن التحويل لأن «${targetBranch.nameAr}» مغلق حاليًا`, 400);
    }

    const hasCoords = raw.delivery_lat !== null && raw.delivery_lng !== null;
    const newDistKm = hasCoords
      ? haversineDistanceKm(
          Number(raw.delivery_lat),
          Number(raw.delivery_lng),
          targetBranch.lat,
          targetBranch.lng,
        )
      : 3.5;
    const newEtaMinutes =
      targetBranch.prepBaseMinutes +
      Math.max(6, Math.ceil(newDistKm * 2.8)) +
      Math.floor(targetBranch.activeOrdersCount / 5) * 3;
    const newDeadline = nowMs + params.slaAcceptSeconds * 1000;
    const cleanReason =
      params.reason.trim() || `تحويل إداري إلى «${targetBranch.nameAr}» لسرعة التحضير`;

    const updateRes = await this.db.execute(
      `UPDATE orders
       SET branch_id = ?,
           status = 'pending_acceptance',
           accepted_by = NULL,
           accepted_at = NULL,
           distance_km = ?,
           eta_minutes = ?,
           routing_reason = ?,
           accept_deadline_at = ?,
           updated_at = ?
       WHERE id = ? AND status IN ('pending_acceptance', 'preparing')`,
      [
        targetBranch.id,
        newDistKm,
        newEtaMinutes,
        cleanReason,
        newDeadline,
        nowMs,
        params.orderId,
      ],
    );
    if (updateRes.changes === 0) {
      throw new OrderTransitionError('تعذر تحويل الطلب لأن حالته تغيرت للتو', 409);
    }

    await this.db.batch([
      {
        sql: `INSERT INTO order_audit_logs (
                id, order_id, actor_id, actor_role, action, from_status, to_status,
                from_branch_id, to_branch_id, reason, meta_json, created_at
              ) VALUES (?, ?, ?, ?, 'branch_transferred', ?, 'pending_acceptance', ?, ?, ?, ?, ?)`,
        params: [
          `aud_${crypto.randomUUID()}`,
          params.orderId,
          params.actor.id,
          params.actor.role,
          status,
          String(raw.branch_id),
          targetBranch.id,
          cleanReason,
          JSON.stringify({ newEtaMinutes, newDistKm }),
          nowMs,
        ],
      },
      {
        sql: `INSERT INTO customer_notifications (id, user_id, order_id, title_ar, body_ar, is_read, created_at)
              VALUES (?, ?, ?, ?, ?, 0, ?)`,
        params: [
          `ntf_${crypto.randomUUID()}`,
          String(raw.customer_id),
          params.orderId,
          `تم تحويل طلبك ${raw.order_number} لفرع آخر`,
          `تم تحويل تحضير الطلب إلى «${targetBranch.nameAr}» — الزمن المتوقع الجديد ${newEtaMinutes} دقيقة.`,
          nowMs,
        ],
      },
    ]);

    await this.pushEvents.emit({
      eventType: 'order_transferred',
      orderId: params.orderId,
      branchId: targetBranch.id,
      customerId: String(raw.customer_id),
      targetRoles: ['branch_staff', 'owner', 'customer'],
      titleAr: `طلب محوّل ${raw.order_number}`,
      bodyAr: `تم تحويل الطلب إلى «${targetBranch.nameAr}» — الزمن الجديد ${newEtaMinutes} دقيقة`,
      soundKey: 'urgent_order',
      nowMs,
    });

    return this.getOrderDetail(params.orderId, params.actor, nowMs);
  }

  async sweepAndEscalateOverdueOrders(params: {
    readonly autoTransferAfterMs: number;
    readonly slaAcceptSeconds: number;
    readonly nowMs?: number;
  }): Promise<{
    readonly overdueOrders: Array<Record<string, unknown>>;
    readonly autoTransferredIds: string[];
  }> {
    const nowMs = params.nowMs ?? Date.now();
    const pendingRows = await this.db.queryAll<Record<string, unknown>>(
      `SELECT o.*, b.name_ar AS branch_name_ar
       FROM orders o
       JOIN branches b ON b.id = o.branch_id
       WHERE o.status = 'pending_acceptance' AND o.accept_deadline_at < ?
       ORDER BY o.accept_deadline_at ASC`,
      [nowMs],
    );

    if (pendingRows.length === 0) {
      return { overdueOrders: [], autoTransferredIds: [] };
    }
    const needsTransferCheck = pendingRows.some(
      (row) => nowMs - Number(row.accept_deadline_at) >= params.autoTransferAfterMs,
    );
    const branches = needsTransferCheck ? await this.catalog.listBranches() : [];
    const autoTransferredIds: string[] = [];

    for (const row of pendingRows) {
      const overdueDuration = nowMs - Number(row.accept_deadline_at);
      if (overdueDuration >= params.autoTransferAfterMs) {
        const alternate = branches.find(
          (b) =>
            b.id !== String(row.branch_id) &&
            b.isOpen &&
            b.activeOrdersCount < b.maxActiveOrders,
        );
        if (alternate) {
          const systemOwner: UserRecord = {
            id: 'system_watchdog',
            name: 'نظام المراقبة التلقائي',
            phone: '01000000000',
            role: 'owner',
            branchId: null,
            isOnline: true,
            lat: null,
            lng: null,
            verifiedIdentity: true,
            verifiedUntil: nowMs + 60_000,
            createdAt: nowMs,
          };
          await this.transferOrderBranch({
            orderId: String(row.id),
            targetBranchId: alternate.id,
            reason: `تحويل تلقائي لتأخر «${row.branch_name_ar}» عن قبول الطلب في المهلة المحددة`,
            actor: systemOwner,
            slaAcceptSeconds: params.slaAcceptSeconds,
            nowMs,
          });
          autoTransferredIds.push(String(row.id));
        }
      }
    }

    // Only re-query when a transfer actually changed the pending set.
    const remainingOverdue =
      autoTransferredIds.length === 0
        ? pendingRows
        : await this.db.queryAll<Record<string, unknown>>(
            `SELECT o.*, b.name_ar AS branch_name_ar
             FROM orders o
             JOIN branches b ON b.id = o.branch_id
             WHERE o.status = 'pending_acceptance' AND o.accept_deadline_at < ?
             ORDER BY o.accept_deadline_at ASC`,
            [nowMs],
          );

    return {
      overdueOrders: remainingOverdue.map((r) =>
        sanitizeOrderForRole({ ...r, isOverdue: true }, 'owner', nowMs, 'system_watchdog'),
      ),
      autoTransferredIds,
    };
  }

  async listReadyOrdersForCourier(params: {
    readonly courier: UserRecord;
    readonly lat?: number | null;
    readonly lng?: number | null;
    readonly nowMs?: number;
  }): Promise<Array<Record<string, unknown>>> {
    // Offline / non-ready couriers never receive ready orders!
    if (!params.courier.isOnline) {
      return [];
    }

    const nowMs = params.nowMs ?? Date.now();
    const cLat = params.lat ?? params.courier.lat;
    const cLng = params.lng ?? params.courier.lng;

    const rows = await this.db.queryAll<Record<string, unknown>>(
      `SELECT o.*, b.name_ar AS branch_name_ar, b.address_ar AS branch_address_ar,
              b.lat AS branch_lat, b.lng AS branch_lng
       FROM orders o
       JOIN branches b ON b.id = o.branch_id
       WHERE o.status = 'ready'
       ORDER BY o.ready_at ASC`,
    );

    const itemsMap = await this.itemsByOrderId(rows.map((r) => String(r.id)));
    const enriched: Array<Record<string, unknown>> = rows.map((r) => ({
      ...sanitizeOrderForRole(r, 'courier', nowMs, params.courier.id),
      pickupDistanceKm:
        typeof cLat === 'number' && typeof cLng === 'number'
          ? haversineDistanceKm(cLat, cLng, Number(r.branch_lat), Number(r.branch_lng))
          : Number(r.distance_km ?? 1.5),
      items: itemsMap.get(String(r.id)) ?? [],
    }));

    enriched.sort((a, b) => Number(a.pickupDistanceKm) - Number(b.pickupDistanceKm));
    return enriched;
  }

  async courierPickupOrder(params: {
    readonly orderId: string;
    readonly courier: UserRecord;
    readonly nowMs?: number;
  }): Promise<Record<string, unknown>> {
    const nowMs = params.nowMs ?? Date.now();

    if (!params.courier.isOnline) {
      throw new OrderTransitionError(
        'فعّل وضع الاستعداد أولًا قبل استلام الطلبات الجاهزة',
        409,
      );
    }

    // Enforce single active order per courier across BOTH out_for_delivery AND returning_to_branch!
    const active = await this.db.queryFirst<{ id: string; order_number: string; status: string }>(
      `SELECT id, order_number, status FROM orders
       WHERE courier_id = ? AND status IN ('out_for_delivery', 'returning_to_branch')`,
      [params.courier.id],
    );
    if (active) {
      const msg =
        active.status === 'returning_to_branch'
          ? `لديك طلب مرتجع (${active.order_number}) — يجب تأكيد تسليمه للفرع أولًا قبل استلام طلب جديد`
          : `لديك طلب نشط بالفعل (${active.order_number}) — يجب إنهاء توصيله أولًا قبل استلام طلب جديد`;
      throw new OrderTransitionError(msg, 409);
    }

    const raw = await this.db.queryFirst<Record<string, unknown>>(
      'SELECT * FROM orders WHERE id = ?',
      [params.orderId],
    );
    if (!raw) throw new OrderTransitionError('الطلب غير موجود', 404);

    this.stateMachine.assertCanTransition({
      from: String(raw.status) as OrderStatus,
      to: 'out_for_delivery',
      actorRole: params.courier.role,
    });

    const updateRes = await this.db.execute(
      `UPDATE orders
       SET status = 'out_for_delivery',
           courier_id = ?,
           courier_name = ?,
           courier_phone = ?,
           picked_up_at = ?,
           updated_at = ?
       WHERE id = ? AND status = 'ready'`,
      [
        params.courier.id,
        params.courier.name,
        params.courier.phone,
        nowMs,
        nowMs,
        params.orderId,
      ],
    );

    if (updateRes.changes === 0) {
      throw new OrderTransitionError('سبق استلام هذا الطلب بواسطة مندوب آخر', 409);
    }

    await this.db.batch([
      {
        sql: `INSERT INTO order_audit_logs (
                id, order_id, actor_id, actor_role, action, from_status, to_status,
                from_branch_id, to_branch_id, reason, meta_json, created_at
              ) VALUES (?, ?, ?, 'courier', 'courier_picked_up', 'ready', 'out_for_delivery', ?, ?, ?, '{}', ?)`,
        params: [
          `aud_${crypto.randomUUID()}`,
          params.orderId,
          params.courier.id,
          String(raw.branch_id),
          String(raw.branch_id),
          `استلم المندوب ${params.courier.name} الطلب من الفرع`,
          nowMs,
        ],
      },
      {
        sql: `INSERT INTO customer_notifications (id, user_id, order_id, title_ar, body_ar, is_read, created_at)
              VALUES (?, ?, ?, ?, ?, 0, ?)`,
        params: [
          `ntf_${crypto.randomUUID()}`,
          String(raw.customer_id),
          params.orderId,
          `طلبك ${raw.order_number} خرج للتوصيل`,
          `استلم المندوب ${params.courier.name} (${params.courier.phone}) طلبك وفي الطريق إليك.`,
          nowMs,
        ],
      },
    ]);

    await this.pushEvents.emit({
      eventType: 'order_picked_up',
      orderId: params.orderId,
      branchId: String(raw.branch_id),
      customerId: String(raw.customer_id),
      courierId: params.courier.id,
      targetRoles: ['customer', 'branch_staff', 'owner'],
      titleAr: `طلبك ${raw.order_number} خرج للتوصيل`,
      bodyAr: `المندوب ${params.courier.name} في الطريق إليك الآن`,
      soundKey: 'order_update',
      nowMs,
    });

    return this.getOrderDetail(params.orderId, params.courier, nowMs);
  }

  async courierDeliverOrder(params: {
    readonly orderId: string;
    readonly courier: UserRecord;
    readonly confirmationPin: string;
    readonly nowMs?: number;
  }): Promise<Record<string, unknown>> {
    const nowMs = params.nowMs ?? Date.now();
    const pin = params.confirmationPin.trim();
    if (!/^\d{4}$/.test(pin)) {
      throw new OrderTransitionError('كود التأكيد يجب أن يتكون من 4 أرقام صحيحة', 400);
    }

    const raw = await this.db.queryFirst<Record<string, unknown>>(
      'SELECT * FROM orders WHERE id = ?',
      [params.orderId],
    );
    if (!raw) throw new OrderTransitionError('الطلب غير موجود', 404);
    if (String(raw.courier_id ?? '') !== params.courier.id) {
      throw new OrderTransitionError('هذا الطلب غير مسند إلى حسابك', 403);
    }

    this.stateMachine.assertCanTransition({
      from: String(raw.status) as OrderStatus,
      to: 'delivered',
      actorRole: params.courier.role,
    });

    const pinValid = await constantTimeEqual(pin, String(raw.delivery_pin));
    if (!pinValid) {
      throw new OrderTransitionError(
        'كود تأكيد الاستلام (4 أرقام) غير صحيح — اطلب الكود الصحيح من العميل',
        400,
      );
    }

    const updateRes = await this.db.execute(
      `UPDATE orders
       SET status = 'delivered',
           delivered_at = ?,
           updated_at = ?
       WHERE id = ? AND courier_id = ? AND status = 'out_for_delivery'`,
      [nowMs, nowMs, params.orderId, params.courier.id],
    );
    if (updateRes.changes === 0) {
      throw new OrderTransitionError('تعذر تأكيد تسليم الطلب', 409);
    }

    await this.db.batch([
      {
        sql: `INSERT INTO order_audit_logs (
                id, order_id, actor_id, actor_role, action, from_status, to_status,
                from_branch_id, to_branch_id, reason, meta_json, created_at
              ) VALUES (?, ?, ?, 'courier', 'order_delivered_pin_verified', 'out_for_delivery', 'delivered', ?, ?, ?, ?, ?)`,
        params: [
          `aud_${crypto.randomUUID()}`,
          params.orderId,
          params.courier.id,
          String(raw.branch_id),
          String(raw.branch_id),
          'تم التسليم للعميل بكود تأكيد صحيح وتحصيل النقدية',
          JSON.stringify({ collectedCashPiasters: Number(raw.total_piasters) }),
          nowMs,
        ],
      },
      {
        sql: `INSERT INTO customer_notifications (id, user_id, order_id, title_ar, body_ar, is_read, created_at)
              VALUES (?, ?, ?, ?, ?, 0, ?)`,
        params: [
          `ntf_${crypto.randomUUID()}`,
          String(raw.customer_id),
          params.orderId,
          `تم تسليم طلبك ${raw.order_number} بنجاح`,
          'بالهنا والشفا! شكرًا لطلبك من قدورة.',
          nowMs,
        ],
      },
    ]);

    await this.pushEvents.emit({
      eventType: 'order_delivered',
      orderId: params.orderId,
      branchId: String(raw.branch_id),
      customerId: String(raw.customer_id),
      courierId: params.courier.id,
      targetRoles: ['customer', 'branch_staff', 'owner'],
      titleAr: `تم تسليم الطلب ${raw.order_number}`,
      bodyAr: 'تم تأكيد التسليم بالكود وتحصيل المبلغ نقدًا',
      soundKey: 'order_update',
      nowMs,
    });

    return this.getOrderDetail(params.orderId, params.courier, nowMs);
  }

  /**
   * Courier initiates failed delivery with a mandatory reason and optional note.
   * Transitions `out_for_delivery` -> `returning_to_branch`.
   * - Courier remains locked on this order until the branch confirms receiving the returned order.
   * - Customer phone is immediately redacted for the courier.
   * - Zero cash is added to courier custody or COD sales.
   */
  async courierReportDeliveryFailed(params: {
    readonly orderId: string;
    readonly courier: UserRecord;
    readonly reason: string;
    readonly note?: string;
    readonly nowMs?: number;
  }): Promise<Record<string, unknown>> {
    const nowMs = params.nowMs ?? Date.now();
    const cleanReason = params.reason.trim().slice(0, 160);
    const cleanNote = (params.note ?? '').trim().slice(0, 240);

    if (cleanReason.length < 3) {
      throw new OrderTransitionError('يجب اختيار أو كتابة سبب فشل التسليم أولًا', 400);
    }

    const raw = await this.db.queryFirst<Record<string, unknown>>(
      'SELECT o.*, b.name_ar AS branch_name_ar FROM orders o JOIN branches b ON b.id = o.branch_id WHERE o.id = ?',
      [params.orderId],
    );
    if (!raw) throw new OrderTransitionError('الطلب غير موجود', 404);
    if (String(raw.courier_id ?? '') !== params.courier.id) {
      throw new OrderTransitionError('هذا الطلب غير مسند إلى حسابك', 403);
    }

    this.stateMachine.assertCanTransition({
      from: String(raw.status) as OrderStatus,
      to: 'returning_to_branch',
      actorRole: params.courier.role,
    });

    const updateRes = await this.db.execute(
      `UPDATE orders
       SET status = 'returning_to_branch',
           failure_reason = ?,
           failure_note = ?,
           failed_at = ?,
           updated_at = ?
       WHERE id = ? AND courier_id = ? AND status = 'out_for_delivery'`,
      [cleanReason, cleanNote, nowMs, nowMs, params.orderId, params.courier.id],
    );
    if (updateRes.changes === 0) {
      throw new OrderTransitionError('تعذر تسجيل فشل التسليم لأن حالة الطلب تغيرت', 409);
    }

    const reasonDetail = cleanNote.length > 0 ? `${cleanReason} — ${cleanNote}` : cleanReason;

    await this.db.batch([
      {
        sql: `INSERT INTO order_audit_logs (
                id, order_id, actor_id, actor_role, action, from_status, to_status,
                from_branch_id, to_branch_id, reason, meta_json, created_at
              ) VALUES (?, ?, ?, 'courier', 'courier_reported_delivery_failed', 'out_for_delivery', 'returning_to_branch', ?, ?, ?, ?, ?)`,
        params: [
          `aud_${crypto.randomUUID()}`,
          params.orderId,
          params.courier.id,
          String(raw.branch_id),
          String(raw.branch_id),
          `فشل التوصيل (${reasonDetail}) — الطلب راجع للفرع مع ${params.courier.name}`,
          JSON.stringify({ failureReason: cleanReason, failureNote: cleanNote }),
          nowMs,
        ],
      },
      {
        sql: `INSERT INTO customer_notifications (id, user_id, order_id, title_ar, body_ar, is_read, created_at)
              VALUES (?, ?, ?, ?, ?, 0, ?)`,
        params: [
          `ntf_${crypto.randomUUID()}`,
          String(raw.customer_id),
          params.orderId,
          `تعذر تسليم طلبك ${raw.order_number}`,
          `تعذر إتمام التسليم (${cleanReason}) وجارٍ إرجاع الطلب إلى «${raw.branch_name_ar}».`,
          nowMs,
        ],
      },
    ]);

    await this.pushEvents.emit({
      eventType: 'delivery_failed',
      orderId: params.orderId,
      branchId: String(raw.branch_id),
      customerId: String(raw.customer_id),
      courierId: params.courier.id,
      targetRoles: ['branch_staff', 'owner', 'customer'],
      titleAr: `فشل توصيل ${raw.order_number} — راجع للفرع`,
      bodyAr: `المندوب ${params.courier.name} في طريقه لإرجاع الطلب للفرع (السبب: ${cleanReason})`,
      soundKey: 'alert_warning',
      nowMs,
    });

    return this.getOrderDetail(params.orderId, params.courier, nowMs);
  }

  /**
   * Branch (or Owner) confirms physical receipt of the returned order from the courier.
   * Transitions `returning_to_branch` -> `returned_to_branch` and frees the courier!
   */
  async branchConfirmReturnedOrder(params: {
    readonly orderId: string;
    readonly actor: UserRecord;
    readonly nowMs?: number;
  }): Promise<Record<string, unknown>> {
    const nowMs = params.nowMs ?? Date.now();
    const raw = await this.db.queryFirst<Record<string, unknown>>(
      'SELECT o.*, b.name_ar AS branch_name_ar FROM orders o JOIN branches b ON b.id = o.branch_id WHERE o.id = ?',
      [params.orderId],
    );
    if (!raw) throw new OrderTransitionError('الطلب غير موجود', 404);

    if (
      params.actor.role === 'branch_staff' &&
      params.actor.branchId !== String(raw.branch_id)
    ) {
      throw new OrderTransitionError('لا يمكنك تأكيد مرتجع خاص بفرع آخر', 403);
    }

    this.stateMachine.assertCanTransition({
      from: String(raw.status) as OrderStatus,
      to: 'returned_to_branch',
      actorRole: params.actor.role,
    });

    const updateRes = await this.db.execute(
      `UPDATE orders
       SET status = 'returned_to_branch',
           returned_confirmed_at = ?,
           returned_confirmed_by = ?,
           updated_at = ?
       WHERE id = ? AND status = 'returning_to_branch'`,
      [nowMs, params.actor.name, nowMs, params.orderId],
    );
    if (updateRes.changes === 0) {
      throw new OrderTransitionError('تم تأكيد استلام هذا المرتجع مسبقًا', 409);
    }

    await this.db.batch([
      {
        sql: `INSERT INTO order_audit_logs (
                id, order_id, actor_id, actor_role, action, from_status, to_status,
                from_branch_id, to_branch_id, reason, meta_json, created_at
              ) VALUES (?, ?, ?, ?, 'branch_confirmed_return', 'returning_to_branch', 'returned_to_branch', ?, ?, ?, '{}', ?)`,
        params: [
          `aud_${crypto.randomUUID()}`,
          params.orderId,
          params.actor.id,
          params.actor.role,
          String(raw.branch_id),
          String(raw.branch_id),
          `أكد «${raw.branch_name_ar}» (${params.actor.name}) استلام المرتجع وتحرير المندوب بدون احتساب كاش`,
          nowMs,
        ],
      },
      {
        sql: `INSERT INTO customer_notifications (id, user_id, order_id, title_ar, body_ar, is_read, created_at)
              VALUES (?, ?, ?, ?, ?, 0, ?)`,
        params: [
          `ntf_${crypto.randomUUID()}`,
          String(raw.customer_id),
          params.orderId,
          `تم إرجاع الطلب ${raw.order_number} للفرع`,
          `تم استلام الطلب المرتجع في «${raw.branch_name_ar}».`,
          nowMs,
        ],
      },
    ]);

    await this.pushEvents.emit({
      eventType: 'return_confirmed',
      orderId: params.orderId,
      branchId: String(raw.branch_id),
      customerId: String(raw.customer_id),
      courierId: raw.courier_id ? String(raw.courier_id) : null,
      targetRoles: ['courier', 'branch_staff', 'owner', 'customer'],
      titleAr: `تم تأكيد استلام المرتجع ${raw.order_number}`,
      bodyAr: `أكد «${raw.branch_name_ar}» استلام المرتجع وأصبح المندوب متاحًا للطلبات الجديدة`,
      soundKey: 'order_update',
      nowMs,
    });

    return this.getOrderDetail(params.orderId, params.actor, nowMs);
  }

  async getCourierCashSummary(courier: UserRecord): Promise<Record<string, unknown>> {
    // Strictly status = 'delivered' only! Failed/returned orders NEVER enter cash custody.
    const [unsettledOrders, settlements] = await Promise.all([
      this.db.queryAll<Record<string, unknown>>(
        `SELECT id, order_number, customer_name, delivery_area, total_piasters, delivered_at
         FROM orders
         WHERE courier_id = ? AND status = 'delivered' AND settled_id IS NULL
         ORDER BY delivered_at DESC`,
        [courier.id],
      ),
      this.db.queryAll<Record<string, unknown>>(
        'SELECT * FROM courier_settlements WHERE courier_id = ? ORDER BY created_at DESC LIMIT 30',
        [courier.id],
      ),
    ]);

    let unsettledCashPiasters = 0;
    for (const o of unsettledOrders) {
      unsettledCashPiasters += Number(o.total_piasters);
    }

    return {
      unsettledOrdersCount: unsettledOrders.length,
      unsettledCashPiasters,
      unsettledOrders: unsettledOrders.map((o) => ({
        ...o,
        customer_phone: null,
        customerPhoneRedacted: true,
      })),
      settlements,
    };
  }

  async settleCourierCash(params: {
    readonly courier: UserRecord;
    readonly notes?: string;
    readonly nowMs?: number;
  }): Promise<Record<string, unknown>> {
    const nowMs = params.nowMs ?? Date.now();
    const unsettled = await this.db.queryAll<{ id: string; total_piasters: number }>(
      `SELECT id, total_piasters FROM orders
       WHERE courier_id = ? AND status = 'delivered' AND settled_id IS NULL`,
      [params.courier.id],
    );

    if (unsettled.length === 0) {
      throw new OrderTransitionError('لا توجد مبالغ نقدية معلقة للتسوية حاليًا', 400);
    }

    let totalCashPiasters = 0;
    for (const o of unsettled) {
      totalCashPiasters += Number(o.total_piasters);
    }

    const settlementId = `stl_${crypto.randomUUID()}`;
    const stmts: Array<{ sql: string; params: Array<string | number | null> }> = [
      {
        sql: `INSERT INTO courier_settlements (
                id, courier_id, courier_name, orders_count, collected_cash_piasters, notes, created_at
              ) VALUES (?, ?, ?, ?, ?, ?, ?)`,
        params: [
          settlementId,
          params.courier.id,
          params.courier.name,
          unsettled.length,
          totalCashPiasters,
          (params.notes ?? '').trim().slice(0, 200),
          nowMs,
        ],
      },
    ];

    for (const o of unsettled) {
      stmts.push({
        sql: 'UPDATE orders SET settled_id = ?, updated_at = ? WHERE id = ?',
        params: [settlementId, nowMs, o.id],
      });
    }

    await this.db.batch(stmts);
    return this.getCourierCashSummary(params.courier);
  }

  async getOwnerDashboard(nowMs: number = Date.now()): Promise<Record<string, unknown>> {
    // Midnight of the current day (Cairo UTC+2 aligned)
    const cairoOffsetMs = 2 * 60 * 60 * 1000;
    const dayStartMs =
      Math.floor((nowMs + cairoOffsetMs) / (24 * 60 * 60 * 1000)) * (24 * 60 * 60 * 1000) -
      cairoOffsetMs;

    // All dashboard reads are independent: one parallel round-trip batch
    // instead of ~8 sequential D1 queries (the old 1.5s dashboard).
    const [
      branches,
      totals,
      branchSales,
      overdueOrders,
      failedAndReturnedOrders,
      pendingPriceOverrides,
      recentAudits,
      recentSettlements,
    ] = await Promise.all([
      this.catalog.listBranches(),
      this.db.queryFirst<Record<string, unknown>>(
        `SELECT
           COUNT(1) AS total_orders,
           COALESCE(SUM(CASE WHEN created_at >= ? AND status != 'cancelled' THEN 1 ELSE 0 END), 0) AS today_orders,
           COALESCE(SUM(CASE WHEN status NOT IN ('cancelled', 'returning_to_branch', 'returned_to_branch') THEN total_piasters ELSE 0 END), 0) AS gross_sales_piasters,
           COALESCE(SUM(CASE WHEN status = 'delivered' THEN total_piasters ELSE 0 END), 0) AS delivered_sales_piasters,
           COALESCE(SUM(CASE WHEN created_at >= ? AND status = 'delivered' THEN total_piasters ELSE 0 END), 0) AS today_delivered_sales_piasters,
           COALESCE(SUM(CASE WHEN status = 'pending_acceptance' THEN 1 ELSE 0 END), 0) AS pending_count,
           COALESCE(SUM(CASE WHEN status = 'preparing' THEN 1 ELSE 0 END), 0) AS preparing_count,
           COALESCE(SUM(CASE WHEN status = 'ready' THEN 1 ELSE 0 END), 0) AS ready_count,
           COALESCE(SUM(CASE WHEN status = 'out_for_delivery' THEN 1 ELSE 0 END), 0) AS out_for_delivery_count,
           COALESCE(SUM(CASE WHEN status = 'delivered' THEN 1 ELSE 0 END), 0) AS delivered_count,
           COALESCE(SUM(CASE WHEN status = 'cancelled' THEN 1 ELSE 0 END), 0) AS cancelled_count,
           COALESCE(SUM(CASE WHEN status = 'returning_to_branch' THEN 1 ELSE 0 END), 0) AS returning_count,
           COALESCE(SUM(CASE WHEN status = 'returned_to_branch' THEN 1 ELSE 0 END), 0) AS returned_count,
           AVG(CASE WHEN accepted_at IS NOT NULL AND accepted_at >= created_at THEN (accepted_at - created_at) / 60000.0 ELSE NULL END) AS avg_accept_minutes
         FROM orders`,
        [dayStartMs, dayStartMs],
      ),
      this.db.queryAll<Record<string, unknown>>(
        `SELECT branch_id,
                COUNT(1) AS orders_count,
                COALESCE(SUM(CASE WHEN created_at >= ? AND status != 'cancelled' THEN 1 ELSE 0 END), 0) AS today_orders_count,
                COALESCE(SUM(CASE WHEN status = 'delivered' THEN total_piasters ELSE 0 END), 0) AS delivered_revenue_piasters,
                COALESCE(SUM(CASE WHEN status NOT IN ('cancelled', 'returning_to_branch', 'returned_to_branch') THEN total_piasters ELSE 0 END), 0) AS revenue_piasters,
                COALESCE(SUM(CASE WHEN status = 'returning_to_branch' THEN 1 ELSE 0 END), 0) AS returning_orders_count
         FROM orders
         GROUP BY branch_id`,
        [dayStartMs],
      ),
      this.db.queryAll<Record<string, unknown>>(
        `SELECT o.*, b.name_ar AS branch_name_ar
         FROM orders o
         JOIN branches b ON b.id = o.branch_id
         WHERE o.status = 'pending_acceptance' AND o.accept_deadline_at < ?
         ORDER BY o.accept_deadline_at ASC
         LIMIT 50`,
        [nowMs],
      ),
      this.db.queryAll<Record<string, unknown>>(
        `SELECT o.id, o.order_number, o.status, o.customer_name, o.branch_id, b.name_ar AS branch_name_ar,
                o.courier_name, o.total_piasters, o.failure_reason, o.failure_note,
                o.failed_at, o.returned_confirmed_at, o.returned_confirmed_by
         FROM orders o
         JOIN branches b ON b.id = o.branch_id
         WHERE o.status IN ('returning_to_branch', 'returned_to_branch')
         ORDER BY o.updated_at DESC
         LIMIT 30`,
      ),
      this.catalog.listPendingPriceOverrides(),
      this.db.queryAll<Record<string, unknown>>(
        `SELECT a.id, a.order_id, a.actor_id, a.actor_role, a.action, a.from_status, a.to_status,
                a.from_branch_id, a.to_branch_id, a.reason, a.created_at, o.order_number
         FROM order_audit_logs a
         JOIN orders o ON o.id = a.order_id
         ORDER BY a.created_at DESC
         LIMIT 30`,
      ),
      this.db.queryAll<Record<string, unknown>>(
        'SELECT * FROM courier_settlements ORDER BY created_at DESC LIMIT 20',
      ),
    ]);

    const salesMap = new Map<
      string,
      {
        ordersCount: number;
        todayOrdersCount: number;
        deliveredRevenuePiasters: number;
        revenuePiasters: number;
        returningOrdersCount: number;
      }
    >();
    for (const row of branchSales) {
      salesMap.set(String(row.branch_id), {
        ordersCount: Number(row.orders_count),
        todayOrdersCount: Number(row.today_orders_count),
        deliveredRevenuePiasters: Number(row.delivered_revenue_piasters),
        revenuePiasters: Number(row.revenue_piasters),
        returningOrdersCount: Number(row.returning_orders_count),
      });
    }

    const dailyCapacityTarget = branches.reduce((acc, b) => acc + b.maxActiveOrders * 20, 0);
    const activeBranchesCount = branches.filter((b) => b.isOpen).length;
    const rawAvg = totals?.avg_accept_minutes;
    const avgAcceptMinutes =
      rawAvg !== null && rawAvg !== undefined
        ? Math.round(Number(rawAvg) * 10) / 10
        : null;

    return {
      kpis: {
        ...(totals ?? {}),
        daily_capacity_target: dailyCapacityTarget,
        active_branches_count: activeBranchesCount,
        total_branches_count: branches.length,
        avg_accept_minutes: avgAcceptMinutes,
      },
      branches: branches.map((b) => ({
        ...b,
        totalOrdersCount: salesMap.get(b.id)?.ordersCount ?? 0,
        todayOrdersCount: salesMap.get(b.id)?.todayOrdersCount ?? 0,
        deliveredRevenuePiasters: salesMap.get(b.id)?.deliveredRevenuePiasters ?? 0,
        revenuePiasters: salesMap.get(b.id)?.revenuePiasters ?? 0,
        returningOrdersCount: salesMap.get(b.id)?.returningOrdersCount ?? 0,
        printerConfigured: b.printerIp.trim().length > 0,
      })),
      overdueOrders: overdueOrders.map((o) =>
        sanitizeOrderForRole({ ...o, isOverdue: true }, 'owner', nowMs),
      ),
      failedAndReturnedOrders,
      pendingPriceOverrides,
      recentAudits,
      recentSettlements,
    };
  }
}
