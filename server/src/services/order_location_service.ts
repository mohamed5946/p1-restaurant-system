import type { IDatabaseAdapter } from '../contracts/database.ts';
import {
  haversineDistanceMeters,
  normalizePinSource,
  requireValidPin,
  type DeliveryPinSource,
} from '../domain/geo.ts';
import { OrderTransitionError } from '../domain/state_machine.ts';
import type { UserRecord } from '../domain/types.ts';
import type { CatalogRepository } from '../repositories/catalog_repository.ts';
import type { OrderRepository } from '../repositories/order_repository.ts';
import type { PushEventService } from './push_event_service.ts';

/**
 * Active-order delivery-location edit contract (Flutter):
 *
 * POST /api/v1/orders/:id/location/quote        (customer, own order)
 *   body {lat, lng, label?, area?, street?, landmark?, pinSource?}
 *   -> {ok:true, quote:{quoteId, orderId, status:'quoted', expiresAt,
 *        oldLocation:{lat,lng,label,area,street,landmark},
 *        newLocation:{lat,lng,label,area,street,landmark},
 *        oldDistanceKm, newDistanceKm, branchRadiusKm, outsideZone,
 *        requiresBranchApproval, oldDeliveryFeePiasters,
 *        newDeliveryFeePiasters, extraFeePiasters, oldTotalPiasters,
 *        newTotalPiasters, editsUsed, editsRemaining}}
 * POST /api/v1/orders/:id/location/confirm      (customer, own order)
 *   body {quoteId, acceptExtraFee:boolean}
 *   -> applied immediately when inside the branch zone:
 *        {ok:true, locationChange:{...status:'applied'}, order}
 *   -> outside zone: stored as pending branch approval, order unchanged:
 *        {ok:true, locationChange:{...status:'pending_branch_approval'}, order}
 *   -> extraFee>0 without acceptExtraFee:true:
 *        409 {code:'LOCATION_FEE_CONFIRMATION_REQUIRED', ...quote fields}
 * POST /api/v1/admin/orders/:id/location-change/approve (owner / own-branch staff)
 *   body {changeId?, reason?} -> applies the pending change
 * POST /api/v1/admin/orders/:id/location-change/reject  (owner / own-branch staff)
 *   body {changeId?, reason} (reason mandatory) -> order keeps old location;
 *        if the customer is then unreachable the courier uses the existing
 *        fail-delivery / return-to-branch flow.
 * GET  /api/v1/orders/:id/location-changes
 *   (owning customer / owner / own-branch staff) full history, newest first.
 *
 * Rules:
 * - Editable only while pending_acceptance | preparing | ready |
 *   out_for_delivery. Never delivered/cancelled/returning/returned.
 * - The branch does not change (food may already be preparing); distance,
 *   zone and fee are recalculated against the order's branch pin/radius.
 * - Inside zone: delivery fee unchanged (voucher effect preserved).
 *   Outside zone: extra fee = ceil(extraKm * perKmPiasters / 100) * 100
 *   (whole EGP, integer piasters; perKm default 500 = 5 EGP/km, env
 *   LOCATION_EDIT_EXTRA_FEE_PER_KM_PIASTERS), added to fee + COD total.
 * - Max 3 applied edits per order, 60s cooldown between applied edits,
 *   one pending approval at a time, quote expires in 5 minutes, pending
 *   approval expires in 15 minutes (lazy expiry on access).
 * - Original + every updated location/fee/total are preserved in
 *   order_location_changes + order_audit_logs. Realtime events
 *   order_location_changed / order_location_change_requested /
 *   order_location_change_rejected notify branch + assigned courier +
 *   customer; payloads never contain coordinates (no live tracking).
 */

export const LOCATION_EDIT_MAX_APPLIED = 3;
export const LOCATION_EDIT_COOLDOWN_MS = 60_000;
export const LOCATION_QUOTE_TTL_MS = 5 * 60_000;
export const LOCATION_PENDING_TTL_MS = 15 * 60_000;
export const DEFAULT_EXTRA_FEE_PER_KM_PIASTERS = 500;

const EDITABLE_STATUSES = ['pending_acceptance', 'preparing', 'ready', 'out_for_delivery'];

interface ChangeRow extends Record<string, unknown> {
  id: string;
  order_id: string;
  customer_id: string;
  branch_id: string;
  status: string;
  expires_at: number;
  created_at: number;
}

export interface LocationEditInput {
  readonly lat: unknown;
  readonly lng: unknown;
  readonly label?: string;
  readonly area?: string;
  readonly street?: string;
  readonly landmark?: string;
  readonly pinSource?: DeliveryPinSource;
}

function locationOf(row: Record<string, unknown>, prefix: 'old' | 'new'): Record<string, unknown> {
  return {
    lat: row[`${prefix}_lat`] === null || row[`${prefix}_lat`] === undefined
      ? null
      : Number(row[`${prefix}_lat`]),
    lng: row[`${prefix}_lng`] === null || row[`${prefix}_lng`] === undefined
      ? null
      : Number(row[`${prefix}_lng`]),
    label: String(row[`${prefix}_label`] ?? ''),
    area: String(row[`${prefix}_area`] ?? ''),
    street: String(row[`${prefix}_street`] ?? ''),
    landmark: String(row[`${prefix}_landmark`] ?? ''),
  };
}

export function mapLocationChange(row: Record<string, unknown>): Record<string, unknown> {
  return {
    changeId: String(row.id),
    quoteId: String(row.id),
    orderId: String(row.order_id),
    branchId: String(row.branch_id),
    status: String(row.status),
    oldLocation: locationOf(row, 'old'),
    newLocation: locationOf(row, 'new'),
    pinSource: String(row.pin_source ?? 'manual'),
    oldDistanceKm: Number(row.old_distance_km),
    newDistanceKm: Number(row.new_distance_km),
    branchRadiusKm: Number(row.branch_radius_km),
    outsideZone: Number(row.outside_zone) === 1,
    requiresBranchApproval: Number(row.requires_branch_approval) === 1,
    oldDeliveryFeePiasters: Number(row.old_delivery_fee_piasters),
    newDeliveryFeePiasters: Number(row.new_delivery_fee_piasters),
    extraFeePiasters: Number(row.extra_fee_piasters),
    oldTotalPiasters: Number(row.old_total_piasters),
    newTotalPiasters: Number(row.new_total_piasters),
    customerConfirmedAt:
      row.customer_confirmed_at === null || row.customer_confirmed_at === undefined
        ? null
        : Number(row.customer_confirmed_at),
    decidedBy: row.decided_by ? String(row.decided_by) : null,
    decisionReason: String(row.decision_reason ?? ''),
    expiresAt: Number(row.expires_at),
    appliedAt:
      row.applied_at === null || row.applied_at === undefined ? null : Number(row.applied_at),
    createdAt: Number(row.created_at),
    updatedAt: Number(row.updated_at),
  };
}

export class OrderLocationService {
  private readonly db: IDatabaseAdapter;
  private readonly catalog: CatalogRepository;
  private readonly orders: OrderRepository;
  private readonly pushEvents: PushEventService;
  private readonly extraFeePerKmPiasters: number;

  constructor(
    db: IDatabaseAdapter,
    deps: {
      readonly catalog: CatalogRepository;
      readonly orders: OrderRepository;
      readonly pushEvents: PushEventService;
      readonly extraFeePerKmPiasters?: number;
    },
  ) {
    this.db = db;
    this.catalog = deps.catalog;
    this.orders = deps.orders;
    this.pushEvents = deps.pushEvents;
    const perKm = deps.extraFeePerKmPiasters;
    this.extraFeePerKmPiasters =
      typeof perKm === 'number' && Number.isFinite(perKm) && perKm >= 0 && perKm <= 100_000
        ? Math.floor(perKm)
        : DEFAULT_EXTRA_FEE_PER_KM_PIASTERS;
  }

  private async loadOrder(orderId: string): Promise<Record<string, unknown>> {
    const raw = await this.db.queryFirst<Record<string, unknown>>(
      'SELECT * FROM orders WHERE id = ?',
      [orderId],
    );
    if (!raw) throw new OrderTransitionError('الطلب غير موجود', 404);
    return raw;
  }

  private assertEditable(raw: Record<string, unknown>): void {
    if (!EDITABLE_STATUSES.includes(String(raw.status))) {
      throw new OrderTransitionError(
        'لا يمكن تعديل موقع التوصيل بعد تسليم الطلب أو إلغائه أو إرجاعه للفرع',
        409,
        'LOCATION_EDIT_NOT_ALLOWED',
        { orderStatus: String(raw.status) },
      );
    }
  }

  /** Lazily expire stale quoted/pending changes for one order. */
  private async expireStale(orderId: string, nowMs: number): Promise<void> {
    await this.db.execute(
      `UPDATE order_location_changes
       SET status = 'expired', updated_at = ?
       WHERE order_id = ? AND status IN ('quoted', 'pending_branch_approval')
         AND expires_at <= ?`,
      [nowMs, orderId, nowMs],
    );
  }

  private async pendingChange(orderId: string): Promise<ChangeRow | null> {
    return this.db.queryFirst<ChangeRow>(
      `SELECT * FROM order_location_changes
       WHERE order_id = ? AND status = 'pending_branch_approval'
       ORDER BY created_at DESC LIMIT 1`,
      [orderId],
    );
  }

  async quote(params: {
    readonly orderId: string;
    readonly customer: UserRecord;
    readonly input: LocationEditInput;
    readonly nowMs: number;
  }): Promise<Record<string, unknown>> {
    const nowMs = params.nowMs;
    const raw = await this.loadOrder(params.orderId);
    if (String(raw.customer_id) !== params.customer.id) {
      throw new OrderTransitionError('لا يمكنك تعديل موقع طلب لا يخص حسابك', 403);
    }
    this.assertEditable(raw);
    await this.expireStale(params.orderId, nowMs);
    if (await this.pendingChange(params.orderId)) {
      throw new OrderTransitionError(
        'يوجد طلب تعديل موقع بانتظار موافقة الفرع — انتظر قرار الفرع أولًا',
        409,
        'LOCATION_CHANGE_PENDING',
      );
    }
    const editsUsed = Number(raw.location_edit_count ?? 0);
    if (editsUsed >= LOCATION_EDIT_MAX_APPLIED) {
      throw new OrderTransitionError(
        `وصلت للحد الأقصى لتعديل موقع التوصيل (${LOCATION_EDIT_MAX_APPLIED} مرات) — تواصل مع الفرع`,
        409,
        'LOCATION_EDIT_LIMIT_REACHED',
        { editsUsed, editsRemaining: 0 },
      );
    }
    const lastEditAt = raw.last_location_edit_at ? Number(raw.last_location_edit_at) : 0;
    if (lastEditAt > 0 && nowMs - lastEditAt < LOCATION_EDIT_COOLDOWN_MS) {
      const waitSec = Math.ceil((LOCATION_EDIT_COOLDOWN_MS - (nowMs - lastEditAt)) / 1000);
      throw new OrderTransitionError(
        `انتظر ${waitSec} ثانية قبل تعديل موقع التوصيل مرة أخرى`,
        429,
        'LOCATION_EDIT_COOLDOWN',
        { retryAfterSec: waitSec },
      );
    }

    const pin = requireValidPin(params.input.lat, params.input.lng, 'موقع التوصيل الجديد');
    const branch = await this.catalog.getBranchById(String(raw.branch_id));
    if (!branch) throw new OrderTransitionError('فرع الطلب غير موجود', 404);

    const newLabel = (params.input.label ?? String(raw.delivery_label ?? '')).trim().slice(0, 80);
    const newArea = (params.input.area ?? String(raw.delivery_area ?? '')).trim().slice(0, 120);
    const newStreet = (params.input.street ?? String(raw.delivery_street ?? '')).trim().slice(0, 200);
    const newLandmark = (params.input.landmark ?? String(raw.delivery_landmark ?? ''))
      .trim()
      .slice(0, 160);
    if (newStreet.length < 3) {
      throw new OrderTransitionError('من فضلك أدخل عنوان التوصيل الجديد بالتفصيل', 400);
    }

    const oldLat = raw.delivery_lat === null || raw.delivery_lat === undefined
      ? null
      : Number(raw.delivery_lat);
    const oldLng = raw.delivery_lng === null || raw.delivery_lng === undefined
      ? null
      : Number(raw.delivery_lng);
    if (
      oldLat !== null &&
      oldLng !== null &&
      haversineDistanceMeters(oldLat, oldLng, pin.lat, pin.lng) < 10 &&
      newStreet === String(raw.delivery_street ?? '') &&
      newArea === String(raw.delivery_area ?? '')
    ) {
      throw new OrderTransitionError(
        'الموقع الجديد هو نفسه موقع التوصيل الحالي',
        400,
        'LOCATION_UNCHANGED',
      );
    }

    const newDistanceKm =
      Math.round((haversineDistanceMeters(pin.lat, pin.lng, branch.lat, branch.lng) / 1000) * 100) /
      100;
    const outsideZone = newDistanceKm > branch.deliveryRadiusKm;
    const extraKm = Math.max(0, newDistanceKm - branch.deliveryRadiusKm);
    const extraFeePiasters = outsideZone
      ? Math.ceil((extraKm * this.extraFeePerKmPiasters) / 100) * 100
      : 0;
    const oldFee = Number(raw.delivery_fee_piasters);
    const oldTotal = Number(raw.total_piasters);

    // A fresh quote supersedes any earlier unconfirmed quote.
    await this.db.execute(
      `UPDATE order_location_changes SET status = 'superseded', updated_at = ?
       WHERE order_id = ? AND status = 'quoted'`,
      [nowMs, params.orderId],
    );

    const changeId = `loc_${crypto.randomUUID()}`;
    await this.db.execute(
      `INSERT INTO order_location_changes (
         id, order_id, customer_id, branch_id, status,
         old_lat, old_lng, old_label, old_area, old_street, old_landmark,
         new_lat, new_lng, new_label, new_area, new_street, new_landmark,
         pin_source, old_distance_km, new_distance_km, branch_radius_km,
         outside_zone, requires_branch_approval,
         old_delivery_fee_piasters, new_delivery_fee_piasters, extra_fee_piasters,
         old_total_piasters, new_total_piasters,
         expires_at, created_at, updated_at
       ) VALUES (?, ?, ?, ?, 'quoted', ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      [
        changeId,
        params.orderId,
        params.customer.id,
        String(raw.branch_id),
        oldLat,
        oldLng,
        String(raw.delivery_label ?? ''),
        String(raw.delivery_area ?? ''),
        String(raw.delivery_street ?? ''),
        String(raw.delivery_landmark ?? ''),
        pin.lat,
        pin.lng,
        newLabel,
        newArea,
        newStreet,
        newLandmark,
        normalizePinSource(params.input.pinSource ?? 'manual'),
        Number(raw.distance_km ?? 0),
        newDistanceKm,
        branch.deliveryRadiusKm,
        outsideZone ? 1 : 0,
        outsideZone ? 1 : 0,
        oldFee,
        oldFee + extraFeePiasters,
        extraFeePiasters,
        oldTotal,
        oldTotal + extraFeePiasters,
        nowMs + LOCATION_QUOTE_TTL_MS,
        nowMs,
        nowMs,
      ],
    );

    const row = await this.db.queryFirst<Record<string, unknown>>(
      'SELECT * FROM order_location_changes WHERE id = ?',
      [changeId],
    );
    return {
      ...mapLocationChange(row ?? {}),
      editsUsed,
      editsRemaining: LOCATION_EDIT_MAX_APPLIED - editsUsed,
    };
  }

  async confirm(params: {
    readonly orderId: string;
    readonly customer: UserRecord;
    readonly quoteId: string;
    readonly acceptExtraFee: boolean;
    readonly nowMs: number;
  }): Promise<{ locationChange: Record<string, unknown>; order: Record<string, unknown> }> {
    const nowMs = params.nowMs;
    const raw = await this.loadOrder(params.orderId);
    if (String(raw.customer_id) !== params.customer.id) {
      throw new OrderTransitionError('لا يمكنك تعديل موقع طلب لا يخص حسابك', 403);
    }
    this.assertEditable(raw);
    await this.expireStale(params.orderId, nowMs);

    const change = await this.db.queryFirst<ChangeRow>(
      'SELECT * FROM order_location_changes WHERE id = ? AND order_id = ?',
      [params.quoteId, params.orderId],
    );
    if (!change) {
      throw new OrderTransitionError('عرض تعديل الموقع غير موجود — اطلب عرضًا جديدًا', 404, 'LOCATION_QUOTE_NOT_FOUND');
    }
    if (String(change.status) === 'expired') {
      throw new OrderTransitionError(
        'انتهت صلاحية عرض تعديل الموقع — اطلب عرضًا جديدًا',
        410,
        'LOCATION_QUOTE_EXPIRED',
      );
    }
    if (String(change.status) !== 'quoted') {
      throw new OrderTransitionError(
        'عرض تعديل الموقع لم يعد صالحًا — اطلب عرضًا جديدًا',
        409,
        'LOCATION_QUOTE_NOT_ACTIVE',
        { locationChangeStatus: String(change.status) },
      );
    }
    const extraFee = Number(change.extra_fee_piasters);
    if (extraFee > 0 && !params.acceptExtraFee) {
      throw new OrderTransitionError(
        `الموقع الجديد خارج نطاق الفرع وسيضيف ${Math.floor(extraFee / 100)} ج.م لرسوم التوصيل عند الاستلام — أكد قبول الفرق أولًا`,
        409,
        'LOCATION_FEE_CONFIRMATION_REQUIRED',
        { ...mapLocationChange(change) },
      );
    }

    if (Number(change.requires_branch_approval) === 1) {
      const res = await this.db.execute(
        `UPDATE order_location_changes
         SET status = 'pending_branch_approval', customer_confirmed_at = ?,
             expires_at = ?, updated_at = ?
         WHERE id = ? AND status = 'quoted'`,
        [nowMs, nowMs + LOCATION_PENDING_TTL_MS, nowMs, params.quoteId],
      );
      if (res.changes === 0) {
        throw new OrderTransitionError('تغيرت حالة عرض تعديل الموقع — حاول مرة أخرى', 409);
      }
      await this.audit(raw, params.customer.id, 'customer', 'order_location_change_requested',
        'طلب العميل تعديل موقع التوصيل خارج نطاق الفرع بانتظار موافقة الفرع', change, nowMs);
      await this.pushEvents.emit({
        eventType: 'order_location_change_requested',
        orderId: params.orderId,
        branchId: String(raw.branch_id),
        customerId: params.customer.id,
        courierId: raw.courier_id ? String(raw.courier_id) : null,
        targetRoles: ['branch_staff', 'owner', 'customer'],
        titleAr: `طلب تعديل موقع ${raw.order_number}`,
        bodyAr: 'طلب العميل تعديل موقع التوصيل خارج نطاق الفرع — بانتظار قرار الفرع',
        soundKey: 'alert_warning',
        nowMs,
      });
      const updated = await this.db.queryFirst<Record<string, unknown>>(
        'SELECT * FROM order_location_changes WHERE id = ?',
        [params.quoteId],
      );
      return {
        locationChange: mapLocationChange(updated ?? {}),
        order: await this.orders.getOrderDetail(params.orderId, params.customer, nowMs),
      };
    }

    const applied = await this.applyChange({
      change,
      raw,
      actorId: params.customer.id,
      actorRole: 'customer',
      nowMs,
      fromStatus: 'quoted',
      customerConfirmedAt: nowMs,
    });
    return {
      locationChange: applied,
      order: await this.orders.getOrderDetail(params.orderId, params.customer, nowMs),
    };
  }

  async decide(params: {
    readonly orderId: string;
    readonly actor: UserRecord;
    readonly changeId?: string;
    readonly approve: boolean;
    readonly reason?: string;
    readonly nowMs: number;
  }): Promise<{ locationChange: Record<string, unknown>; order: Record<string, unknown> }> {
    const nowMs = params.nowMs;
    if (params.actor.role !== 'owner' && params.actor.role !== 'branch_staff') {
      throw new OrderTransitionError('قرار تعديل الموقع متاح لمدير الفرع أو المالك فقط', 403);
    }
    const raw = await this.loadOrder(params.orderId);
    if (
      params.actor.role === 'branch_staff' &&
      params.actor.branchId !== String(raw.branch_id)
    ) {
      throw new OrderTransitionError('لا يمكنك اتخاذ قرار في طلب خاص بفرع آخر', 403);
    }
    await this.expireStale(params.orderId, nowMs);
    const change = params.changeId
      ? await this.db.queryFirst<ChangeRow>(
          'SELECT * FROM order_location_changes WHERE id = ? AND order_id = ?',
          [params.changeId, params.orderId],
        )
      : await this.pendingChange(params.orderId);
    if (!change || String(change.status) !== 'pending_branch_approval') {
      throw new OrderTransitionError(
        'لا يوجد طلب تعديل موقع بانتظار قرار الفرع لهذا الطلب',
        409,
        'LOCATION_CHANGE_NOT_PENDING',
      );
    }

    if (!params.approve) {
      const reason = (params.reason ?? '').trim().slice(0, 300);
      if (reason.length < 3) {
        throw new OrderTransitionError('سبب رفض تعديل الموقع مطلوب', 400, 'LOCATION_REJECT_REASON_REQUIRED');
      }
      const res = await this.db.execute(
        `UPDATE order_location_changes
         SET status = 'rejected', decided_by = ?, decided_by_role = ?,
             decision_reason = ?, updated_at = ?
         WHERE id = ? AND status = 'pending_branch_approval'`,
        [params.actor.id, params.actor.role, reason, nowMs, String(change.id)],
      );
      if (res.changes === 0) {
        throw new OrderTransitionError('تغيرت حالة طلب تعديل الموقع — حاول مرة أخرى', 409);
      }
      await this.audit(raw, params.actor.id, params.actor.role, 'order_location_change_rejected',
        `رفض الفرع تعديل موقع التوصيل: ${reason}`, change, nowMs);
      await this.db.execute(
        `INSERT INTO customer_notifications (id, user_id, order_id, title_ar, body_ar, is_read, created_at)
         VALUES (?, ?, ?, ?, ?, 0, ?)`,
        [
          `ntf_${crypto.randomUUID()}`,
          String(raw.customer_id),
          params.orderId,
          `تعذر تعديل موقع طلبك ${raw.order_number}`,
          `رفض الفرع تعديل موقع التوصيل (${reason}) وسيتم التوصيل للموقع الأصلي.`,
          nowMs,
        ],
      );
      await this.pushEvents.emit({
        eventType: 'order_location_change_rejected',
        orderId: params.orderId,
        branchId: String(raw.branch_id),
        customerId: String(raw.customer_id),
        courierId: raw.courier_id ? String(raw.courier_id) : null,
        targetRoles: ['customer', 'branch_staff', 'owner', 'courier'],
        titleAr: `تم رفض تعديل موقع ${raw.order_number}`,
        bodyAr: 'رفض الفرع تعديل موقع التوصيل وسيتم التوصيل للموقع الأصلي',
        soundKey: 'alert_warning',
        nowMs,
      });
      const updated = await this.db.queryFirst<Record<string, unknown>>(
        'SELECT * FROM order_location_changes WHERE id = ?',
        [String(change.id)],
      );
      return {
        locationChange: mapLocationChange(updated ?? {}),
        order: await this.orders.getOrderDetail(params.orderId, params.actor, nowMs),
      };
    }

    this.assertEditable(raw);
    const applied = await this.applyChange({
      change,
      raw,
      actorId: params.actor.id,
      actorRole: params.actor.role,
      nowMs,
      fromStatus: 'pending_branch_approval',
      decidedBy: params.actor.id,
      decidedByRole: params.actor.role,
      decisionReason: (params.reason ?? '').trim().slice(0, 300),
    });
    return {
      locationChange: applied,
      order: await this.orders.getOrderDetail(params.orderId, params.actor, nowMs),
    };
  }

  async history(params: {
    readonly orderId: string;
    readonly viewer: UserRecord;
    readonly nowMs: number;
  }): Promise<Array<Record<string, unknown>>> {
    const raw = await this.loadOrder(params.orderId);
    const viewer = params.viewer;
    const allowed =
      viewer.role === 'owner' ||
      (viewer.role === 'customer' && String(raw.customer_id) === viewer.id) ||
      (viewer.role === 'branch_staff' && viewer.branchId === String(raw.branch_id));
    if (!allowed) {
      throw new OrderTransitionError('غير مصرح لك بعرض سجل تعديلات موقع هذا الطلب', 403);
    }
    await this.expireStale(params.orderId, params.nowMs);
    const rows = await this.db.queryAll<Record<string, unknown>>(
      'SELECT * FROM order_location_changes WHERE order_id = ? ORDER BY created_at DESC, rowid DESC',
      [params.orderId],
    );
    return rows.map(mapLocationChange);
  }

  /** Pending change summary for order detail (customer/branch/owner only). */
  async pendingForOrder(orderId: string, nowMs: number): Promise<Record<string, unknown> | null> {
    await this.expireStale(orderId, nowMs);
    const pending = await this.pendingChange(orderId);
    return pending ? mapLocationChange(pending) : null;
  }

  private async applyChange(params: {
    readonly change: ChangeRow;
    readonly raw: Record<string, unknown>;
    readonly actorId: string;
    readonly actorRole: string;
    readonly nowMs: number;
    readonly fromStatus: string;
    readonly customerConfirmedAt?: number;
    readonly decidedBy?: string;
    readonly decidedByRole?: string;
    readonly decisionReason?: string;
  }): Promise<Record<string, unknown>> {
    const { change, raw, nowMs } = params;
    this.assertEditable(raw);
    if (Number(raw.location_edit_count ?? 0) >= LOCATION_EDIT_MAX_APPLIED) {
      throw new OrderTransitionError(
        `وصل الطلب للحد الأقصى لتعديل موقع التوصيل (${LOCATION_EDIT_MAX_APPLIED} مرات)`,
        409,
        'LOCATION_EDIT_LIMIT_REACHED',
      );
    }
    const branch = await this.catalog.getBranchById(String(raw.branch_id));
    const travelMinutes = Math.max(6, Math.ceil(Number(change.new_distance_km) * 2.8));
    const etaMinutes =
      String(raw.status) === 'out_for_delivery'
        ? travelMinutes
        : (branch?.prepBaseMinutes ?? 15) + travelMinutes;

    // CAS the change first; only the winner may mutate the order snapshot.
    const cas = await this.db.execute(
      `UPDATE order_location_changes
       SET status = 'applied', applied_at = ?, updated_at = ?,
           customer_confirmed_at = COALESCE(?, customer_confirmed_at),
           decided_by = COALESCE(?, decided_by),
           decided_by_role = COALESCE(?, decided_by_role),
           decision_reason = CASE WHEN ? != '' THEN ? ELSE decision_reason END
       WHERE id = ? AND status = ?`,
      [
        nowMs,
        nowMs,
        params.customerConfirmedAt ?? null,
        params.decidedBy ?? null,
        params.decidedByRole ?? null,
        params.decisionReason ?? '',
        params.decisionReason ?? '',
        String(change.id),
        params.fromStatus,
      ],
    );
    if (cas.changes === 0) {
      throw new OrderTransitionError('تغيرت حالة طلب تعديل الموقع — حاول مرة أخرى', 409);
    }

    const orderUpdate = await this.db.execute(
      `UPDATE orders
       SET delivery_lat = ?, delivery_lng = ?, delivery_label = ?,
           delivery_area = ?, delivery_street = ?, delivery_landmark = ?,
           delivery_pin_source = ?, distance_km = ?, eta_minutes = ?,
           delivery_fee_piasters = ?, total_piasters = ?,
           location_edit_count = location_edit_count + 1,
           last_location_edit_at = ?, updated_at = ?
       WHERE id = ? AND status IN ('pending_acceptance', 'preparing', 'ready', 'out_for_delivery')`,
      [
        Number(change.new_lat),
        Number(change.new_lng),
        String(change.new_label ?? ''),
        String(change.new_area ?? ''),
        String(change.new_street ?? ''),
        String(change.new_landmark ?? ''),
        String(change.pin_source ?? 'manual'),
        Number(change.new_distance_km),
        etaMinutes,
        Number(change.new_delivery_fee_piasters),
        Number(change.new_total_piasters),
        nowMs,
        nowMs,
        String(raw.id),
      ],
    );
    if (orderUpdate.changes === 0) {
      // Order finished between quote and apply: compensate, never half-apply.
      await this.db.execute(
        `UPDATE order_location_changes SET status = 'expired', applied_at = NULL, updated_at = ?
         WHERE id = ? AND status = 'applied'`,
        [nowMs, String(change.id)],
      );
      throw new OrderTransitionError(
        'لا يمكن تعديل موقع التوصيل لأن حالة الطلب تغيرت',
        409,
        'LOCATION_EDIT_NOT_ALLOWED',
      );
    }

    await this.audit(raw, params.actorId, params.actorRole, 'order_location_changed',
      Number(change.extra_fee_piasters) > 0
        ? `تم تعديل موقع التوصيل خارج نطاق الفرع بفرق رسوم ${Math.floor(Number(change.extra_fee_piasters) / 100)} ج.م عند الاستلام`
        : 'تم تعديل موقع التوصيل داخل نطاق الفرع بدون فرق رسوم',
      change, nowMs);
    await this.db.execute(
      `INSERT INTO customer_notifications (id, user_id, order_id, title_ar, body_ar, is_read, created_at)
       VALUES (?, ?, ?, ?, ?, 0, ?)`,
      [
        `ntf_${crypto.randomUUID()}`,
        String(raw.customer_id),
        String(raw.id),
        `تم تحديث موقع توصيل طلبك ${raw.order_number}`,
        Number(change.extra_fee_piasters) > 0
          ? `سيتم التوصيل للموقع الجديد بفرق رسوم ${Math.floor(Number(change.extra_fee_piasters) / 100)} ج.م عند الاستلام.`
          : 'سيتم التوصيل للموقع الجديد بدون فرق رسوم.',
        nowMs,
      ],
    );
    await this.pushEvents.emit({
      eventType: 'order_location_changed',
      orderId: String(raw.id),
      branchId: String(raw.branch_id),
      customerId: String(raw.customer_id),
      courierId: raw.courier_id ? String(raw.courier_id) : null,
      targetRoles: ['branch_staff', 'owner', 'courier', 'customer'],
      titleAr: `تم تعديل موقع توصيل ${raw.order_number}`,
      bodyAr: 'عدّل العميل موقع التوصيل — راجع العنوان الجديد قبل التحرك',
      soundKey: 'alert_warning',
      nowMs,
    });

    const updated = await this.db.queryFirst<Record<string, unknown>>(
      'SELECT * FROM order_location_changes WHERE id = ?',
      [String(change.id)],
    );
    return mapLocationChange(updated ?? {});
  }

  private async audit(
    raw: Record<string, unknown>,
    actorId: string,
    actorRole: string,
    action: string,
    reason: string,
    change: ChangeRow,
    nowMs: number,
  ): Promise<void> {
    await this.db.execute(
      `INSERT INTO order_audit_logs (
         id, order_id, actor_id, actor_role, action, from_status, to_status,
         from_branch_id, to_branch_id, reason, meta_json, created_at
       ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      [
        `aud_${crypto.randomUUID()}`,
        String(raw.id),
        actorId,
        actorRole,
        action,
        String(raw.status),
        String(raw.status),
        String(raw.branch_id),
        String(raw.branch_id),
        reason,
        JSON.stringify({
          changeId: String(change.id),
          oldLat: change.old_lat === null ? null : Number(change.old_lat),
          oldLng: change.old_lng === null ? null : Number(change.old_lng),
          newLat: Number(change.new_lat),
          newLng: Number(change.new_lng),
          oldDistanceKm: Number(change.old_distance_km),
          newDistanceKm: Number(change.new_distance_km),
          outsideZone: Number(change.outside_zone) === 1,
          extraFeePiasters: Number(change.extra_fee_piasters),
          oldTotalPiasters: Number(change.old_total_piasters),
          newTotalPiasters: Number(change.new_total_piasters),
        }),
        nowMs,
      ],
    );
  }
}
