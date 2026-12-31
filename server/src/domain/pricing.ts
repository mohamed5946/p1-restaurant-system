import type {
  MenuItemView,
  MenuOptionGroup,
  PricedOrderLine,
  PricingBreakdown,
  RequestedOrderItem,
  VoucherView,
} from './types.ts';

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

export function normalizeOptionGroupBounds(group: MenuOptionGroup): {
  readonly minSelect: number;
  readonly maxSelect: number;
} {
  const availableCount = group.choices.filter((c) => c.isAvailable !== false).length;
  const rawMin =
    typeof group.minSelect === 'number' && Number.isFinite(group.minSelect)
      ? Math.max(0, Math.floor(group.minSelect))
      : group.isRequired
        ? 1
        : 0;
  const effectiveMin = group.isRequired ? Math.max(1, rawMin) : rawMin;
  const rawMax =
    typeof group.maxSelect === 'number' && Number.isFinite(group.maxSelect) && group.maxSelect > 0
      ? Math.floor(group.maxSelect)
      : group.isRadio
        ? 1
        : Math.max(1, group.choices.length);
  const effectiveMax = Math.max(effectiveMin, group.isRadio ? 1 : rawMax);
  return {
    minSelect: availableCount === 0 ? 0 : effectiveMin,
    maxSelect: effectiveMax,
  };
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
      if (!item || !item.isActive) {
        throw new PricingValidationError(`الصنف ${req.itemId} غير موجود في منيو الفرع المحدد`);
      }
      if (!item.isAvailable) {
        throw new PricingValidationError(`الصنف «${item.nameAr}» غير متاح حاليًا في هذا الفرع`);
      }

      // Build map of all valid choice IDs across this item's option groups to reject unknown/tampered option IDs
      const knownChoiceIds = new Set<string>();
      for (const grp of item.options) {
        for (const ch of grp.choices) {
          knownChoiceIds.add(ch.id);
        }
      }
      for (const rawChoiceId of req.selectedOptions) {
        if (!knownChoiceIds.has(rawChoiceId)) {
          throw new PricingValidationError(
            `الخيار "${rawChoiceId}" غير صالح للصنف «${item.nameAr}»`,
          );
        }
      }

      const selectedSet = new Set(req.selectedOptions);
      let optionsDeltaPiasters = 0;
      const chosenLabels: string[] = [];
      const chosenSnapshot: Array<{
        groupId: string;
        groupTitleAr: string;
        choiceId: string;
        nameAr: string;
        deltaPiasters: number;
      }> = [];

      const sortedGroups = [...item.options].sort(
        (a, b) => (a.sortOrder ?? 0) - (b.sortOrder ?? 0),
      );

      for (const group of sortedGroups) {
        const sortedChoices = [...group.choices].sort(
          (a, b) => (a.sortOrder ?? 0) - (b.sortOrder ?? 0),
        );
        const matched = sortedChoices.filter((c) => selectedSet.has(c.id));

        for (const choice of matched) {
          if (choice.isAvailable === false) {
            throw new PricingValidationError(
              `الإضافة «${choice.nameAr}» غير متاحة حاليًا في هذا الفرع`,
            );
          }
        }

        const bounds = normalizeOptionGroupBounds(group);

        if (matched.length < bounds.minSelect) {
          throw new PricingValidationError(
            `يجب اختيار ${bounds.minSelect} على الأقل في «${group.titleAr}» للصنف «${item.nameAr}»`,
          );
        }
        if (matched.length > bounds.maxSelect) {
          throw new PricingValidationError(
            `الحد الأقصى للاختيار في «${group.titleAr}» هو ${bounds.maxSelect}`,
          );
        }

        for (const choice of matched) {
          if (!Number.isInteger(choice.deltaPiasters) || choice.deltaPiasters < 0) {
            throw new PricingValidationError('قيمة إضافة غير صالحة');
          }
          optionsDeltaPiasters += choice.deltaPiasters;
          chosenLabels.push(choice.nameAr);
          chosenSnapshot.push({
            groupId: group.id,
            groupTitleAr: group.titleAr,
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
        imageUrlSnapshot: item.imageUrl,
        itemNote: (req.itemNote ?? '').trim().slice(0, 200),
        modsSummaryAr: chosenLabels.length > 0 ? chosenLabels.join(' · ') : 'بدون إضافات',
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
