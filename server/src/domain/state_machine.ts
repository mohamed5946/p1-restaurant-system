import type { OrderStatus, UserRole } from './types.ts';

export class OrderTransitionError extends Error {
  readonly statusCode: number;
  readonly errorCode: string;
  readonly details?: Record<string, unknown>;
  constructor(
    message: string,
    statusCode: number = 400,
    errorCode: string = 'ORDER_STATE_ERROR',
    details?: Record<string, unknown>,
  ) {
    super(message);
    this.name = 'OrderTransitionError';
    this.statusCode = statusCode;
    this.errorCode = errorCode;
    this.details = details;
  }
}

const ALLOWED_TRANSITIONS: Readonly<Record<OrderStatus, readonly OrderStatus[]>> = {
  pending_acceptance: ['preparing', 'cancelled'],
  preparing: ['ready'],
  ready: ['out_for_delivery'],
  out_for_delivery: ['delivered', 'returning_to_branch'],
  returning_to_branch: ['returned_to_branch'],
  delivered: [],
  cancelled: [],
  returned_to_branch: [],
};

export class OrderStateMachine {
  assertCanTransition(params: {
    readonly from: OrderStatus;
    readonly to: OrderStatus;
    readonly actorRole: UserRole;
  }): void {
    const nextList = ALLOWED_TRANSITIONS[params.from] ?? [];
    if (!nextList.includes(params.to)) {
      throw new OrderTransitionError(
        `لا يمكن تحويل حالة الطلب من «${this.statusLabelAr(params.from)}» إلى «${this.statusLabelAr(params.to)}»`,
        409,
      );
    }

    if (params.to === 'cancelled') {
      if (params.actorRole !== 'customer') {
        throw new OrderTransitionError('إلغاء الطلب قبل القبول مخصص للعميل صاحب الطلب فقط', 403);
      }
      if (params.from !== 'pending_acceptance') {
        throw new OrderTransitionError('لا يمكن إلغاء الطلب بعد قبول الفرع له وبدء التحضير', 409);
      }
    }

    if (
      params.to === 'preparing' ||
      params.to === 'ready' ||
      params.to === 'returned_to_branch'
    ) {
      if (params.actorRole !== 'branch_staff' && params.actorRole !== 'owner') {
        throw new OrderTransitionError('فقط موظف الفرع أو المالك يملك صلاحية تنفيذ هذا الإجراء', 403);
      }
    }

    if (
      params.to === 'out_for_delivery' ||
      params.to === 'delivered' ||
      params.to === 'returning_to_branch'
    ) {
      if (params.actorRole !== 'courier') {
        throw new OrderTransitionError('فقط مندوب الدليفري يملك صلاحية تحديث حالة التوصيل', 403);
      }
    }
  }

  statusLabelAr(status: OrderStatus): string {
    switch (status) {
      case 'pending_acceptance':
        return 'في انتظار قبول الفرع';
      case 'preparing':
        return 'جارٍ التحضير';
      case 'ready':
        return 'جاهز لاستلام الدليفري';
      case 'out_for_delivery':
        return 'خرج للتوصيل';
      case 'delivered':
        return 'تم التسليم';
      case 'cancelled':
        return 'ملغي';
      case 'returning_to_branch':
        return 'فشل التوصيل — راجع للفرع';
      case 'returned_to_branch':
        return 'مرتجع تم استلامه بالفرع';
    }
  }
}

/**
 * Strict server-side field redaction based on viewer role, identity, and order status:
 * 1. `delivery_pin` is ONLY ever visible to the owning `customer`.
 *    It is NEVER sent to `courier`, `branch_staff`, OR `owner`!
 * 2. `customer_phone` is visible only to the owning customer, or to the assigned
 *    `courier` while `status === 'out_for_delivery'`. Branch staff and owner do not
 *    receive it in order payloads or receipts; every other case is wiped to `null`
 *    with `customerPhoneRedacted = true`.
 */
export function sanitizeOrderForRole<T extends Record<string, unknown>>(
  rawOrder: T,
  viewerRole: UserRole,
  nowMs: number = Date.now(),
  viewerId?: string,
): Record<string, unknown> {
  const status = String(rawOrder.status ?? '') as OrderStatus;
  const acceptDeadline = Number(rawOrder.accept_deadline_at ?? rawOrder.acceptDeadlineAt ?? 0);
  const isOverdue = status === 'pending_acceptance' && acceptDeadline > 0 && nowMs > acceptDeadline;

  const out: Record<string, unknown> = {
    ...rawOrder,
    isOverdue,
  };

  const orderCustomerId = String(rawOrder.customer_id ?? rawOrder.customerId ?? '');
  const isOwningCustomer =
    viewerRole === 'customer' && Boolean(viewerId) && orderCustomerId === viewerId;

  if (!isOwningCustomer) {
    delete out.delivery_pin;
    delete out.deliveryPin;
  }

  const assignedCourierId = String(rawOrder.courier_id ?? rawOrder.courierId ?? '');
  const isAssignedCourierOutForDelivery =
    viewerRole === 'courier' &&
    status === 'out_for_delivery' &&
    assignedCourierId.length > 0 &&
    Boolean(viewerId) &&
    assignedCourierId === viewerId;
  if (!isOwningCustomer && !isAssignedCourierOutForDelivery) {
    out.customer_phone = null;
    out.customerPhone = null;
    out.customerPhoneRedacted = true;
  } else {
    out.customerPhoneRedacted = false;
  }

  return out;
}
