import type { OrderStatus, UserRole } from './types.ts';

export class OrderTransitionError extends Error {
  readonly statusCode: number;
  constructor(message: string, statusCode: number = 400) {
    super(message);
    this.name = 'OrderTransitionError';
    this.statusCode = statusCode;
  }
}

const ALLOWED_TRANSITIONS: Readonly<Record<OrderStatus, readonly OrderStatus[]>> = {
  pending_acceptance: ['preparing', 'cancelled'],
  preparing: ['ready', 'cancelled'],
  ready: ['out_for_delivery', 'cancelled'],
  out_for_delivery: ['delivered'],
  delivered: [],
  cancelled: [],
};

export class OrderStateMachine {
  assertCanTransition(params: {
    readonly from: OrderStatus;
    readonly to: OrderStatus;
    readonly actorRole: UserRole;
  }): void {
    const nextList = ALLOWED_TRANSITIONS[params.from];
    if (!nextList.includes(params.to)) {
      throw new OrderTransitionError(
        `لا يمكن تحويل حالة الطلب من «${this.statusLabelAr(params.from)}» إلى «${this.statusLabelAr(params.to)}»`,
        409,
      );
    }

    if (params.to === 'preparing' || params.to === 'ready') {
      if (params.actorRole !== 'branch_staff' && params.actorRole !== 'owner') {
        throw new OrderTransitionError('فقط موظف الفرع أو المالك يملك صلاحية تحديث تحضير الطلب', 403);
      }
    }

    if (params.to === 'out_for_delivery' || params.to === 'delivered') {
      if (params.actorRole !== 'courier') {
        throw new OrderTransitionError('فقط مندوب الدليفري يملك صلاحية استلام وتسليم الطلب', 403);
      }
    }
  }

  statusLabelAr(status: OrderStatus): string {
    switch (status) {
      case 'pending_acceptance':
        return 'بانتظار قبول الفرع';
      case 'preparing':
        return 'جارٍ التحضير';
      case 'ready':
        return 'جاهز للاستلام';
      case 'out_for_delivery':
        return 'في الطريق مع الدليفري';
      case 'delivered':
        return 'تم التسليم';
      case 'cancelled':
        return 'ملغي';
    }
  }
}

/**
 * Redacts sensitive order fields based on the viewer's role and current order status:
 * - Courier NEVER sees delivery_pin, and customer_phone vanishes immediately once delivered/cancelled!
 * - Branch staff sees customer contact for dispatch, never needs delivery_pin.
 * - Customer sees their own delivery_pin to hand verbally to the courier at the door.
 */
export function sanitizeOrderForRole<T extends Record<string, unknown>>(
  rawOrder: T,
  viewerRole: UserRole,
  nowMs: number = Date.now(),
): Record<string, unknown> {
  const status = String(rawOrder.status ?? '') as OrderStatus;
  const acceptDeadline = Number(rawOrder.accept_deadline_at ?? rawOrder.acceptDeadlineAt ?? 0);
  const isOverdue = status === 'pending_acceptance' && acceptDeadline > 0 && nowMs > acceptDeadline;

  const out: Record<string, unknown> = {
    ...rawOrder,
    isOverdue,
  };

  if (viewerRole === 'courier') {
    delete out.delivery_pin;
    delete out.deliveryPin;
    if (status === 'delivered' || status === 'cancelled') {
      out.customer_phone = null;
      out.customerPhone = null;
      out.customerPhoneRedacted = true;
    }
  } else if (viewerRole === 'branch_staff') {
    delete out.delivery_pin;
    delete out.deliveryPin;
  }

  return out;
}
