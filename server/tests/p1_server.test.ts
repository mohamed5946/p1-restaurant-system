import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';

import { NodeSqliteAdapter } from '../src/adapters/node_sqlite_adapter.ts';
import { createApp } from '../src/app.ts';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const initSql = fs.readFileSync(path.join(__dirname, '../migrations/0001_init.sql'), 'utf8');
const seedSql = fs.readFileSync(path.join(__dirname, '../migrations/0002_seed.sql'), 'utf8');

async function createTestHarness() {
  const db = new NodeSqliteAdapter(':memory:');
  await db.execScript(initSql);
  await db.execScript(seedSql);

  const randomSecret = `test_secret_${crypto.randomUUID()}_${crypto.randomUUID()}`;
  const app = createApp(db, {
    jwtSecret: randomSecret,
    slaAcceptSeconds: 180,
    autoTransferSeconds: 300,
    demoOtpHint: true,
    allowedOrigin: '*',
    seedPasscodePrefix: 'TestPass',
  });

  async function request(
    method: string,
    urlPath: string,
    options: {
      token?: string;
      body?: unknown;
      headers?: Record<string, string>;
      nowMs?: number;
      rawBytes?: Uint8Array;
    } = {},
  ) {
    const headers: Record<string, string> = {
      ...(options.headers ?? {}),
    };
    if (options.token) {
      headers['Authorization'] = `Bearer ${options.token}`;
    }
    let bodyInit: BodyInit | undefined;
    if (options.rawBytes) {
      bodyInit = options.rawBytes;
    } else if (options.body !== undefined) {
      headers['Content-Type'] = 'application/json';
      bodyInit = JSON.stringify(options.body);
    }

    const req = new Request(`https://p1.example.com${urlPath}`, {
      method,
      headers,
      body: bodyInit,
    });
    const res = await app.handle(req, options.nowMs ?? 1_766_710_000_000);
    const json = (await res.json()) as Record<string, unknown>;
    return { status: res.status, json };
  }

  return { db, request };
}

test('1. Deterministic Branch Routing: GPS proximity, closed/overload/sold-out fallback, manual override & zone fallback', async () => {
  const { request } = await createTestHarness();

  // Login Owner & Nasr Branch Staff
  const ownerLogin = await request('POST', '/api/v1/auth/login', {
    body: { phone: '01000000001', password: 'TestPass@Owner1' },
  });
  assert.equal(ownerLogin.status, 200);
  const ownerToken = String(ownerLogin.json.token);

  // A) Customer GPS in Nasr City (Abbas El Akkad: 30.0630, 31.3360) -> routes to br_nasr
  const r1 = await request('POST', '/api/v1/routing/resolve', {
    body: { lat: 30.063, lng: 31.336 },
  });
  assert.equal(r1.status, 200);
  assert.equal((r1.json.selectedBranch as Record<string, unknown>).id, 'br_nasr');
  assert.equal(r1.json.routedAutomatically, true);

  // B) GPS denied -> Customer types area "الكوربة، مصر الجديدة" -> matches Heliopolis zone!
  const rZone = await request('POST', '/api/v1/routing/resolve', {
    body: { area: 'الكوربة', street: 'شارع بغداد مصر الجديدة' },
  });
  assert.equal(rZone.status, 200);
  assert.equal((rZone.json.selectedBranch as Record<string, unknown>).id, 'br_helio');

  // C) Close Nasr City branch -> Nasr City GPS automatically falls back to Heliopolis with clear reason!
  const closeNasr = await request('PATCH', '/api/v1/branches/br_nasr/status', {
    token: ownerToken,
    body: { isOpen: false },
  });
  assert.equal(closeNasr.status, 200);

  const rFallbackClosed = await request('POST', '/api/v1/routing/resolve', {
    body: { lat: 30.063, lng: 31.336 },
  });
  assert.equal(rFallbackClosed.status, 200);
  assert.equal((rFallbackClosed.json.selectedBranch as Record<string, unknown>).id, 'br_helio');
  assert.match(String(rFallbackClosed.json.routingReasonAr), /التحويل التلقائي/);

  // Reopen Nasr City, mark 'double-classic' SOLD OUT in Nasr City -> order requiring 'double-classic' routes to Heliopolis!
  await request('PATCH', '/api/v1/branches/br_nasr/status', {
    token: ownerToken,
    body: { isOpen: true },
  });
  await request('PATCH', '/api/v1/branches/br_nasr/items/double-classic', {
    token: ownerToken,
    body: { isAvailable: false },
  });

  const rSoldOutFallback = await request('POST', '/api/v1/routing/resolve', {
    body: {
      lat: 30.063,
      lng: 31.336,
      items: [{ itemId: 'double-classic', qty: 1 }],
    },
  });
  assert.equal(rSoldOutFallback.status, 200);
  assert.equal((rSoldOutFallback.json.selectedBranch as Record<string, unknown>).id, 'br_helio');

  // Manual selection of Nasr City while 'double-classic' is sold out must be rejected deterministically
  const rManualInvalid = await request('POST', '/api/v1/routing/resolve', {
    body: {
      lat: 30.063,
      lng: 31.336,
      manualBranchId: 'br_nasr',
      items: [{ itemId: 'double-classic', qty: 1 }],
    },
  });
  assert.equal(rManualInvalid.status, 422);
});

test('2. Full End-to-End Lifecycle: Customer -> Branch Accept & Receipt -> Ready -> Courier Single-Order & 4-Digit PIN -> Phone Redaction & Cash Settlement', async () => {
  const { request } = await createTestHarness();

  // Register a fresh customer & fresh courier
  const custReg = await request('POST', '/api/v1/auth/register', {
    body: {
      name: 'ياسين طارق عبد العزيز',
      phone: '01123456789',
      password: 'CustPass123',
      role: 'customer',
    },
  });
  assert.equal(custReg.status, 201);
  const custToken = String(custReg.json.token);

  const courierReg = await request('POST', '/api/v1/auth/register', {
    body: {
      name: 'إبراهيم فتحي الدسوقي',
      phone: '01234567890',
      password: 'CourPass123',
      role: 'courier',
    },
  });
  assert.equal(courierReg.status, 201);
  const courierToken = String(courierReg.json.token);

  const nasrLogin = await request('POST', '/api/v1/auth/login', {
    body: { phone: '01000000002', password: 'TestPass@Branch1' },
  });
  assert.equal(nasrLogin.status, 200);
  const nasrToken = String(nasrLogin.json.token);

  // Customer places order with tampered fake price fields -> server ignores fake prices and computes exact piasters!
  // 2x double-classic (base 16500) + combo (+7500) + extra-cheddar (+2500) = 26500 * 2 = 53000 piasters
  // SAVE15 voucher (15% off >= 30000) => floor(53000 * 15 / 100) = 7950 discount
  // Delivery fee = 2500 piasters -> Total = 53000 - 7950 + 2500 = 47550 piasters!
  const orderPayload = {
    lat: 30.0628,
    lng: 31.3359,
    label: 'البيت',
    area: 'مدينة نصر',
    street: 'شارع عباس العقاد عمارة 14',
    voucherCode: 'SAVE15',
    customerNote: 'بدون مخلل لو سمحت',
    unitPricePiasters: 1, // malicious client attempt
    totalPiasters: 1, // malicious client attempt
    items: [
      {
        itemId: 'double-classic',
        qty: 2,
        selectedOptions: ['combo', 'extra-cheddar'],
      },
    ],
  };

  const createdRes = await request('POST', '/api/v1/orders', {
    token: custToken,
    headers: { 'Idempotency-Key': 'idem-order-001' },
    body: orderPayload,
  });
  assert.equal(createdRes.status, 201);
  assert.equal(createdRes.json.deduplicated, false);

  const order1 = createdRes.json.order as Record<string, unknown>;
  const order1Id = String(order1.id);
  const deliveryPin = String(order1.delivery_pin);
  assert.match(deliveryPin, /^\d{4}$/);
  assert.equal(order1.branch_id, 'br_nasr');
  assert.equal(order1.subtotal_piasters, 53000);
  assert.equal(order1.discount_piasters, 7950);
  assert.equal(order1.delivery_fee_piasters, 2500);
  assert.equal(order1.total_piasters, 47550);

  // Retry identical Idempotency-Key -> deduplicated = true, same order ID, no double charge!
  const retryRes = await request('POST', '/api/v1/orders', {
    token: custToken,
    headers: { 'Idempotency-Key': 'idem-order-001' },
    body: orderPayload,
  });
  assert.equal(retryRes.status, 200);
  assert.equal(retryRes.json.deduplicated, true);
  assert.equal((retryRes.json.order as Record<string, unknown>).id, order1Id);

  // Spent voucher SAVE15 cannot be reused on a second order
  const reuseVoucherRes = await request('POST', '/api/v1/orders', {
    token: custToken,
    headers: { 'Idempotency-Key': 'idem-order-002' },
    body: orderPayload,
  });
  assert.equal(reuseVoucherRes.status, 400);

  // Place a 2nd valid order (without voucher) to test courier single-order constraint later
  const order2Res = await request('POST', '/api/v1/orders', {
    token: custToken,
    headers: { 'Idempotency-Key': 'idem-order-003' },
    body: { ...orderPayload, voucherCode: null },
  });
  assert.equal(order2Res.status, 201);
  const order2Id = String((order2Res.json.order as Record<string, unknown>).id);

  // Branch accepts both orders -> status becomes 'preparing' & thermal receipt is returned
  const accept1 = await request('POST', `/api/v1/orders/${order1Id}/accept`, {
    token: nasrToken,
  });
  assert.equal(accept1.status, 200);
  assert.equal((accept1.json.order as Record<string, unknown>).status, 'preparing');
  const receipt = accept1.json.receipt as Record<string, unknown>;
  assert.match(String(receipt.escPosTextPreview), /جولدن جريل/);

  await request('POST', `/api/v1/orders/${order2Id}/accept`, { token: nasrToken });

  // Branch marks both orders 'ready'
  const ready1 = await request('POST', `/api/v1/orders/${order1Id}/ready`, { token: nasrToken });
  assert.equal(ready1.status, 200);
  assert.equal((ready1.json.order as Record<string, unknown>).status, 'ready');
  await request('POST', `/api/v1/orders/${order2Id}/ready`, { token: nasrToken });

  // Courier checks nearby ready orders -> sees 2 orders, WITHOUT delivery_pin
  const readyList = await request('GET', '/api/v1/courier/ready-orders?lat=30.063&lng=31.336', {
    token: courierToken,
  });
  assert.equal(readyList.status, 200);
  const courierOrders = readyList.json.orders as Array<Record<string, unknown>>;
  assert.equal(courierOrders.length, 2);
  assert.equal(courierOrders[0].delivery_pin, undefined);

  // Courier picks up order 1 -> status = out_for_delivery, customer phone IS visible during delivery
  const pickup1 = await request('POST', `/api/v1/courier/orders/${order1Id}/pickup`, {
    token: courierToken,
  });
  assert.equal(pickup1.status, 200);
  assert.equal((pickup1.json.order as Record<string, unknown>).status, 'out_for_delivery');
  assert.equal((pickup1.json.order as Record<string, unknown>).customer_phone, '01123456789');

  // Courier tries to pick up order 2 while order 1 is active -> MUST FAIL 409!
  const pickup2Blocked = await request('POST', `/api/v1/courier/orders/${order2Id}/pickup`, {
    token: courierToken,
  });
  assert.equal(pickup2Blocked.status, 409);

  // Customer sees courier name & phone on order 1
  const custViewOut = await request('GET', `/api/v1/orders/${order1Id}`, { token: custToken });
  assert.equal((custViewOut.json.order as Record<string, unknown>).courier_name, 'إبراهيم فتحي الدسوقي');
  assert.equal((custViewOut.json.order as Record<string, unknown>).courier_phone, '01234567890');

  // Courier enters WRONG 4-digit PIN -> fails 400
  const wrongPin = deliveryPin === '0000' ? '9999' : '0000';
  const badDeliver = await request('POST', `/api/v1/courier/orders/${order1Id}/deliver`, {
    token: courierToken,
    body: { pin: wrongPin },
  });
  assert.equal(badDeliver.status, 400);

  // Courier enters RIGHT 4-digit PIN -> status = delivered AND customer_phone immediately disappears!
  const okDeliver = await request('POST', `/api/v1/courier/orders/${order1Id}/deliver`, {
    token: courierToken,
    body: { pin: deliveryPin },
  });
  assert.equal(okDeliver.status, 200);
  const deliveredOrder = okDeliver.json.order as Record<string, unknown>;
  assert.equal(deliveredOrder.status, 'delivered');
  assert.equal(deliveredOrder.customer_phone, null);
  assert.equal(deliveredOrder.customerPhoneRedacted, true);

  // Courier cash summary shows 47550 piasters unsettled, with customer_phone redacted, then settles end-of-day!
  const cashBefore = await request('GET', '/api/v1/courier/cash-summary', { token: courierToken });
  assert.equal(cashBefore.status, 200);
  assert.equal(cashBefore.json.unsettledCashPiasters, 47550);

  const settleRes = await request('POST', '/api/v1/courier/settlements', {
    token: courierToken,
    body: { notes: 'تسوية وردية المساء' },
  });
  assert.equal(settleRes.status, 201);
  assert.equal(settleRes.json.unsettledCashPiasters, 0);
  assert.equal((settleRes.json.settlements as unknown[]).length, 1);
});

test('3. Menu Price Override Approval Workflow, Historical Snapshot Integrity, Overdue Auto-Transfer & Security Guards', async () => {
  const { request } = await createTestHarness();

  const ownerToken = String(
    (
      await request('POST', '/api/v1/auth/login', {
        body: { phone: '01000000001', password: 'TestPass@Owner1' },
      })
    ).json.token,
  );
  const nasrToken = String(
    (
      await request('POST', '/api/v1/auth/login', {
        body: { phone: '01000000002', password: 'TestPass@Branch1' },
      })
    ).json.token,
  );
  const custToken = String(
    (
      await request('POST', '/api/v1/auth/login', {
        body: { phone: '01000000005', password: 'TestPass@Customer1' },
      })
    ).json.token,
  );

  const t0 = 1_766_720_000_000;

  // Customer places order at base price (fries-box = 5500 piasters)
  const ordRes = await request('POST', '/api/v1/orders', {
    token: custToken,
    headers: { 'Idempotency-Key': 'snap-test-1' },
    nowMs: t0,
    body: {
      lat: 30.0627,
      lng: 31.3358,
      label: 'المكتب',
      area: 'مدينة نصر',
      street: 'شارع مكرم عبيد',
      items: [{ itemId: 'fries-box', qty: 1, selectedOptions: [] }],
    },
  });
  assert.equal(ordRes.status, 201);
  const orderId = String((ordRes.json.order as Record<string, unknown>).id);
  assert.equal((ordRes.json.order as Record<string, unknown>).subtotal_piasters, 5500);

  // Branch staff requests price override to 6500 -> stays pending (effectivePrice still 5500 until Owner approves!)
  const reqOverride = await request('PATCH', '/api/v1/branches/br_nasr/items/fries-box', {
    token: nasrToken,
    body: { requestOverridePricePiasters: 6500 },
  });
  assert.equal(reqOverride.status, 200);
  const pendingItem = reqOverride.json.item as Record<string, unknown>;
  assert.equal(pendingItem.priceStatus, 'pending');
  assert.equal(pendingItem.effectivePricePiasters, 5500);

  // Customer tries to approve price override -> 403 Forbidden (RBAC!)
  const forbiddenApprove = await request(
    'POST',
    '/api/v1/admin/price-overrides/br_nasr/fries-box/decision',
    { token: custToken, body: { approve: true } },
  );
  assert.equal(forbiddenApprove.status, 403);

  // Owner approves -> effectivePrice becomes 6500 for new orders, BUT existing order snapshot stays 5500!
  const ownerApprove = await request(
    'POST',
    '/api/v1/admin/price-overrides/br_nasr/fries-box/decision',
    { token: ownerToken, body: { approve: true } },
  );
  assert.equal(ownerApprove.status, 200);
  assert.equal((ownerApprove.json.item as Record<string, unknown>).effectivePricePiasters, 6500);

  const oldOrderCheck = await request('GET', `/api/v1/orders/${orderId}`, {
    token: custToken,
    nowMs: t0 + 10_000,
  });
  assert.equal((oldOrderCheck.json.order as Record<string, unknown>).subtotal_piasters, 5500);

  // Simulate Nasr City not accepting order past SLA (180s) + autoTransfer (300s) -> t0 + 600_000ms
  const dashAfterOverdue = await request('GET', '/api/v1/admin/dashboard', {
    token: ownerToken,
    nowMs: t0 + 600_000,
  });
  assert.equal(dashAfterOverdue.status, 200);

  const transferredOrder = await request('GET', `/api/v1/orders/${orderId}`, {
    token: custToken,
    nowMs: t0 + 600_000,
  });
  assert.equal((transferredOrder.json.order as Record<string, unknown>).branch_id, 'br_helio');

  const notifs = await request('GET', '/api/v1/notifications', {
    token: custToken,
    nowMs: t0 + 600_000,
  });
  const notifList = notifs.json.notifications as Array<Record<string, unknown>>;
  assert.ok(notifList.some((n) => String(n.title_ar).includes('تحويل')));

  // Security: Disguised executable uploaded as image/png rejected with 415
  const fakeExe = new Uint8Array([0x4d, 0x5a, 0x90, 0x00, 0x03]);
  const badUpload = await request('POST', '/api/v1/media/validate-upload', {
    token: ownerToken,
    headers: { 'Content-Type': 'image/png' },
    rawBytes: fakeExe,
  });
  assert.equal(badUpload.status, 415);

  // Valid PNG header accepted with 200
  const validPng = new Uint8Array([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x00]);
  const goodUpload = await request('POST', '/api/v1/media/validate-upload', {
    token: ownerToken,
    headers: { 'Content-Type': 'image/png' },
    rawBytes: validPng,
  });
  assert.equal(goodUpload.status, 200);

  // 6-digit OTP challenge: 4 wrong attempts lock out (423), fresh challenge verifies with "Identity verified"
  const otpReq = await request('POST', '/api/v1/auth/otp/request', {
    body: { phone: '01000000005', purpose: 'identity_verify' },
    nowMs: t0,
  });
  assert.equal(otpReq.status, 200);
  const realOtp = String(otpReq.json.demoCode);
  assert.match(realOtp, /^\d{6}$/);

  const badOtp = realOtp === '111111' ? '222222' : '111111';
  for (let i = 0; i < 3; i++) {
    const r = await request('POST', '/api/v1/auth/otp/verify', {
      body: { phone: '01000000005', purpose: 'identity_verify', code: badOtp },
      nowMs: t0 + 1000,
    });
    assert.equal(r.status, 400);
  }
  const fourthBad = await request('POST', '/api/v1/auth/otp/verify', {
    body: { phone: '01000000005', purpose: 'identity_verify', code: badOtp },
    nowMs: t0 + 2000,
  });
  assert.equal(fourthBad.status, 423);

  // After lock expires (+70s), request new OTP and verify -> "Identity verified"
  const otpReq2 = await request('POST', '/api/v1/auth/otp/request', {
    body: { phone: '01000000005', purpose: 'identity_verify' },
    nowMs: t0 + 70_000,
  });
  const okOtp = await request('POST', '/api/v1/auth/otp/verify', {
    body: {
      phone: '01000000005',
      purpose: 'identity_verify',
      code: String(otpReq2.json.demoCode),
    },
    nowMs: t0 + 71_000,
  });
  assert.equal(okOtp.status, 200);
  assert.equal(okOtp.json.message, 'Identity verified');
});
