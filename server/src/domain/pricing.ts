import type {
  MenuItemView,
  PricedOrderLine,
  PricingBreakdown,
  RequestedOrderItem,
  VoucherView,
} from './types.ts';

/**
 * SOLID Open/Closed Principle (OCP):
 * Each promo discount type implements PromoRule cleanly without sprawling switch blocks.
 * All money math is strictly integer piasters (1 EGP = 100 piasters).
 */
export interface PromoRule {
  apply(input: {
    readonly subtotalPiasters: number;
    readonly deliveryFeePiasters: number;
    readonly voucher: VoucherView;
  }): { readonly discountPiasters: number; readonly finalDeliveryFeePiasters: number };
}

class PercentPromoRule implements PromoRule {
  apply(input: {
    readonly subtotalPiasters: number;
    readonly deliveryFeePiasters: number;
    readonly voucher: VoucherView;
  }) {
    if (input.subtotalPiasters < input.voucher.minSubtotalPiasters) {
      throw new PricingValidationError(
        `الحد الأدنى لتطبيق الكود ${input.voucher.code} هو ${Math.floor(input.voucher.minSubtotalPiasters / 100)} جنيه`,
      );
    }
    const rawDiscount = Math.floor((input.subtotalPiasters * input.voucher.discountValue) / 100);
    const capped = Math.min(rawDiscount, input.voucher.maxDiscountPiasters, input.subtotalPiasters);
    return {
      discountPiasters: capped,
      finalDeliveryFeePiasters: input.deliveryFeePiasters,
    };
  }
}

class FreeDeliveryPromoRule implements PromoRule {
  apply(input: {
    readonly subtotalPiasters: number;
    readonly deliveryFeePiasters: number;
    readonly voucher: VoucherView;
  }) {
    if (input.subtotalPiasters < input.voucher.minSubtotalPiasters) {
      throw new PricingValidationError(
        `الحد الأدنى للتوصيل المجاني بالكود ${input.voucher.code} هو ${Math.floor(input.voucher.minSubtotalPiasters / 100)} جنيه`,
      );
    }
    return {
      discountPiasters: 0,
      finalDeliveryFeePiasters: 0,
    };
  }
}

class FixedPiastersPromoRule implements PromoRule {
  apply(input: {
    readonly subtotalPiasters: number;
    readonly deliveryFeePiasters: number;
    readonly voucher: VoucherView;
  }) {
    if (input.subtotalPiasters < input.voucher.minSubtotalPiasters) {
      throw new PricingValidationError(
        `الحد الأدنى لتطبيق الكود ${input.voucher.code} هو ${Math.floor(input.voucher.minSubtotalPiasters / 100)} جنيه`,
      );
    }
    const capped = Math.min(
      input.voucher.discountValue,
      input.voucher.maxDiscountPiasters,
      input.subtotalPiasters,
    );
    return {
      discountPiasters: capped,
      finalDeliveryFeePiasters: input.deliveryFeePiasters,
    };
  }
}

export class PricingValidationError extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'PricingValidationError';
  }
}

export class OrderPricingCalculator {
  private readonly rules: Readonly<Record<VoucherView['discountType'], PromoRule>> = {
    percent: new PercentPromoRule(),
    free_delivery: new FreeDeliveryPromoRule(),
    fixed_piasters: new FixedPiastersPromoRule(),
  };

  calculate(params: {
    readonly requestedItems: readonly RequestedOrderItem[];
    readonly branchMenuById: ReadonlyMap<string, MenuItemView>;
    readonly branchDeliveryFeePiasters: number;
    readonly voucher: VoucherView | null;
    readonly voucherAlreadyUsed: boolean;
  }): PricingBreakdown {
    if (params.requestedItems.length === 0) {
      throw new PricingValidationError('لا يمكن إنشاء طلب بسلة فارغة');
    }

    const lines: PricedOrderLine[] = [];
    let subtotalPiasters = 0;

    for (const req of params.requestedItems) {
      if (!Number.isInteger(req.qty) || req.qty <= 0 || req.qty > 50) {
        throw new PricingValidationError(`كمية غير صالحة للصنف ${req.itemId}`);
      }
      const item = params.branchMenuById.get(req.itemId);
      if (!item) {
        throw new PricingValidationError(`الصنف ${req.itemId} غير موجود في منيو الفرع المحدد`);
      }
      if (!item.isAvailable) {
        throw new PricingValidationError(`الصنف «${item.nameAr}» نفد حاليًا في هذا الفرع`);
      }

      const selectedSet = new Set(req.selectedOptions);
      let optionsDeltaPiasters = 0;
      const chosenLabels: string[] = [];
      const chosenSnapshot: Array<{ groupId: string; choiceId: string; nameAr: string; deltaPiasters: number }> = [];

      for (const group of item.options) {
        const matched = group.choices.filter((c) => selectedSet.has(c.id));
        if (group.isRadio && matched.length > 1) {
          throw new PricingValidationError(`لا يمكن اختيار أكثر من خيار واحد في «${group.titleAr}»`);
        }
        if (group.isRequired && matched.length === 0 && group.choices.length > 0) {
          // Deterministic default to first choice (e.g. regular size with 0 delta) when quick-adding
          const fallback = group.choices[0];
          optionsDeltaPiasters += fallback.deltaPiasters;
          chosenLabels.push(fallback.nameAr);
          chosenSnapshot.push({
            groupId: group.id,
            choiceId: fallback.id,
            nameAr: fallback.nameAr,
            deltaPiasters: fallback.deltaPiasters,
          });
          continue;
        }
        for (const choice of matched) {
          if (!Number.isInteger(choice.deltaPiasters) || choice.deltaPiasters < 0) {
            throw new PricingValidationError('قيمة إضافة غير صالحة');
          }
          optionsDeltaPiasters += choice.deltaPiasters;
          chosenLabels.push(choice.nameAr);
          chosenSnapshot.push({
            groupId: group.id,
            choiceId: choice.id,
            nameAr: choice.nameAr,
            deltaPiasters: choice.deltaPiasters,
          });
        }
      }

      const unitPricePiasters = item.effectivePricePiasters + optionsDeltaPiasters;
      const lineTotalPiasters = unitPricePiasters * req.qty;
      subtotalPiasters += lineTotalPiasters;

      lines.push({
        itemId: item.id,
        nameAr: item.nameAr,
        modsSummaryAr: chosenLabels.length > 0 ? chosenLabels.join(' · ') : 'عادي',
        optionsSnapshotJson: JSON.stringify(chosenSnapshot),
        unitPricePiasters,
        qty: req.qty,
        lineTotalPiasters,
      });
    }

    let discountPiasters = 0;
    let deliveryFeePiasters = params.branchDeliveryFeePiasters;
    let appliedVoucherCode: string | null = null;

    if (params.voucher) {
      if (params.voucherAlreadyUsed) {
        throw new PricingValidationError(`الكوبون ${params.voucher.code} تم استخدامه من قبل لهذا الحساب`);
      }
      const rule = this.rules[params.voucher.discountType];
      const promoResult = rule.apply({
        subtotalPiasters,
        deliveryFeePiasters,
        voucher: params.voucher,
      });
      discountPiasters = promoResult.discountPiasters;
      deliveryFeePiasters = promoResult.finalDeliveryFeePiasters;
      appliedVoucherCode = params.voucher.code;
    }

    const totalPiasters = Math.max(0, subtotalPiasters - discountPiasters + deliveryFeePiasters);

    return {
      lines,
      subtotalPiasters,
      discountPiasters,
      deliveryFeePiasters,
      totalPiasters,
      appliedVoucherCode,
    };
  }
}
