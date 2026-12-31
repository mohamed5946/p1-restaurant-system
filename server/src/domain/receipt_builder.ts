export interface ThermalReceiptPayload {
  readonly orderNumber: string;
  readonly branchNameAr: string;
  readonly branchAddressAr: string;
  readonly customerName: string;
  readonly customerPhone: string;
  readonly deliveryAddressAr: string;
  readonly customerNote: string;
  readonly paymentMethodLabelAr: string;
  readonly createdAtIso: string;
  readonly printerIp: string;
  readonly printerPort: number;
  readonly lines: ReadonlyArray<{
    readonly nameAr: string;
    readonly modsAr: string;
    readonly itemNote: string;
    readonly qty: number;
    readonly unitEgpText: string;
    readonly lineEgpText: string;
  }>;
  readonly subtotalEgpText: string;
  readonly discountEgpText: string;
  readonly deliveryFeeEgpText: string;
  readonly totalEgpText: string;
  readonly escPosTextPreview: string;
}

function formatPiastersExact(piasters: number): string {
  const whole = Math.floor(piasters / 100);
  const rem = Math.abs(piasters % 100);
  return rem === 0 ? `${whole} جنيه` : `${whole}.${String(rem).padStart(2, '0')} جنيه`;
}

export function buildThermalReceipt(input: {
  readonly order: Record<string, unknown>;
  readonly items: ReadonlyArray<Record<string, unknown>>;
  readonly branch: {
    readonly nameAr: string;
    readonly addressAr: string;
    readonly printerIp: string;
    readonly printerPort: number;
  };
}): ThermalReceiptPayload {
  const orderNumber = String(input.order.order_number);
  const customerName = String(input.order.customer_name);
  // Privacy rule: branch receipts never carry the customer phone.
  const customerPhone = '';
  const landmark = String(input.order.delivery_landmark ?? '').trim();
  const baseAddr = `${input.order.delivery_label} — ${input.order.delivery_area}، ${input.order.delivery_street}`;
  const deliveryAddressAr = landmark.length > 0 ? `${baseAddr} (${landmark})` : baseAddr;
  const customerNote = String(input.order.customer_note ?? '');
  const subtotal = Number(input.order.subtotal_piasters);
  const discount = Number(input.order.discount_piasters);
  const deliveryFee = Number(input.order.delivery_fee_piasters);
  const total = Number(input.order.total_piasters);

  const lines = input.items.map((i) => ({
    nameAr: String(i.name_ar),
    modsAr: String(i.mods_summary_ar ?? ''),
    itemNote: String(i.item_note ?? ''),
    qty: Number(i.qty),
    unitEgpText: formatPiastersExact(Number(i.unit_price_piasters)),
    lineEgpText: formatPiastersExact(Number(i.line_total_piasters)),
  }));

  const divider = '----------------------------------------';
  const textLines: string[] = [
    '              مطاعم قدورة - QADORA',
    `  ${input.branch.nameAr}`,
    `  ${input.branch.addressAr}`,
    divider,
    `طلب رقم: ${orderNumber}`,
    `العميل: ${customerName}`,
    `العنوان: ${deliveryAddressAr}`,
    divider,
  ];

  for (const l of lines) {
    textLines.push(`${l.qty}x ${l.nameAr}  [${l.lineEgpText}]`);
    if (l.modsAr && l.modsAr !== 'عادي' && l.modsAr !== 'بدون إضافات') {
      textLines.push(`   + ${l.modsAr}`);
    }
    if (l.itemNote.trim().length > 0) {
      textLines.push(`   * ملاحظة الصنف: ${l.itemNote.trim()}`);
    }
  }

  if (customerNote.trim().length > 0) {
    textLines.push(divider);
    textLines.push(`ملاحظة الطلب: ${customerNote}`);
  }

  textLines.push(divider);
  textLines.push(`المجموع الفرعي: ${formatPiastersExact(subtotal)}`);
  if (discount > 0) {
    textLines.push(`الخصم: -${formatPiastersExact(discount)}`);
  }
  textLines.push(`التوصيل: ${deliveryFee === 0 ? 'مجاني' : formatPiastersExact(deliveryFee)}`);
  textLines.push(`الإجمالي المطلوب نقدًا (COD): ${formatPiastersExact(total)}`);
  textLines.push(divider);
  textLines.push('    شكرًا لطلبكم من قدورة - بالهنا والشفا');

  return {
    orderNumber,
    branchNameAr: input.branch.nameAr,
    branchAddressAr: input.branch.addressAr,
    customerName,
    customerPhone,
    deliveryAddressAr,
    customerNote,
    paymentMethodLabelAr: 'الدفع نقدًا عند الاستلام (COD)',
    createdAtIso: new Date(Number(input.order.created_at)).toISOString(),
    printerIp: input.branch.printerIp,
    printerPort: input.branch.printerPort,
    lines,
    subtotalEgpText: formatPiastersExact(subtotal),
    discountEgpText: formatPiastersExact(discount),
    deliveryFeeEgpText: deliveryFee === 0 ? 'مجاني' : formatPiastersExact(deliveryFee),
    totalEgpText: formatPiastersExact(total),
    escPosTextPreview: textLines.join('\n'),
  };
}
