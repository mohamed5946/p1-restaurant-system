import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';

import { NodeSqliteAdapter } from '../src/adapters/node_sqlite_adapter.ts';
import { createApp, type AppConfig } from '../src/app.ts';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const readMigration = (name: string) =>
  fs.readFileSync(path.join(__dirname, '../migrations', name), 'utf8');

const NOW = 1_767_300_000_000;
let phoneSeq = 0;
const nextPhone = () => `011${String(20_000_000 + phoneSeq++ * 149).slice(0, 8)}`;

// Branch A pin; 0.01 degree latitude ≈ 1.11 km.
const BRANCH = { lat: 30.05, lng: 31.33 };
const INSIDE_PIN = { lat: 30.06, lng: 31.33 }; // ~1.11 km, radius 5 km
const INSIDE_PIN_2 = { lat: 30.055, lng: 31.335 };
const OUTSIDE_PIN = { lat: 30.11, lng: 31.33 }; // ~6.67 km, outside 5 km radius

async function harness(overrides: Partial<AppConfig> = {}) {
  const db = new NodeSqliteAdapter(':memory:');
  for (const name of [
    '0001_init.sql',
    '0002_seed.sql',
    '0003_qadora_production_upgrade.sql',
    '0004_qadora_realtime_security_perf.sql',
    '0005_courier_registration_codes.sql',
    '0006_location_geofence.sql',
    '0007_sla_realtime_events.sql',
  ]) {
    await db.execScript(readMigration(name));
  }
  const app = createApp(db, {
    jwtSecret: `location_secret_${crypto.randomUUID()}_${crypto.randomUUID()}`,
    slaAcceptSeconds: 600,
    autoTransferSeconds: 300,
    demoOtpHint: false,
    allowDemoSeed: false,
    enforceSensitiveOtp: false,
    ownerBootstrapSecret: 'LocationBootstrap#2026',
    environment: 'production',
    passwordPbkdf2Iterations: 1000,
    ...overrides,
  });

  async function request(
    method: string,
    urlPath: string,
    options: { token?: string; body?: unknown; nowMs?: number; headers?: Record<string, string> } = {},
  ) {
    const headers: Record<string, string> = { ...(options.headers ?? {}) };
    if (options.token) headers['Authorization'] = `Bearer ${options.token}`;
    if (options.body !== undefined) headers['Content-Type'] = 'application/json';
    const res = await app.handle(
      new Request(`https://p1-restaurant-api.ma4670156.workers.dev${urlPath}`, {
        method,
        headers,
        body: options.body !== undefined ? JSON.stringify(options.body) : undefined,
      }),
      options.nowMs ?? NOW,
    );
    const json = (await res.json().catch(() => ({}))) as Record<string, unknown>;
    return { status: res.status, json };
  }

  const ownerRes = await request('POST', '/api/v1/auth/bootstrap-owner', {
    body: {
      name: 'مالك قدورة',
      phone: '01011223344',
      password: 'OwnerPassword#2026',
      bootstrapSecret: 'LocationBootstrap#2026',
    },
  });
  assert.equal(ownerRes.status, 201, JSON.stringify(ownerRes.json));
  const ownerToken = String(ownerRes.json.token);

  for (const [id, lat] of [['br_a', BRANCH.lat], ['br_b', 30.2]] as const) {
    const res = await request('POST', '/api/v1/branches', {
      token: ownerToken,
      body: {
        id,
        nameAr: `فرع ${id}`,
        addressAr: 'عنوان الفرع التفصيلي',
        lat,
        lng: BRANCH.lng,
        deliveryRadiusKm: 5,
        deliveryFeePiasters: 2000,
        zones: ['المنطقة الأولى'],
      },
    });
    assert.equal(res.status, 201, JSON.stringify(res.json));
  }

  const itemRes = await request('POST', '/api/v1/admin/menu-items', {
    token: ownerToken,
    body: {
      categoryId: 'koshary',
      nameAr: 'كشري قدورة',
      descriptionAr: 'كشري بالصلصة',
      basePricePiasters: 5000,
    },
  });
  assert.equal(itemRes.status, 201, JSON.stringify(itemRes.json));
  const itemId = String(itemRes.json.itemId);

  async function makeStaff(branchId: string) {
    const phone = nextPhone();
    const created = await request('POST', '/api/v1/admin/staff', {
      token: ownerToken,
      body: { name: 'مدير فرع', phone, password: 'StaffPassword#1', role: 'branch_staff', branchId },
    });
    assert.equal(created.status, 201, JSON.stringify(created.json));
    const login = await request('POST', '/api/v1/auth/login', {
      body: { phone, password: 'StaffPassword#1' },
    });
    return String(login.json.token);
  }

  async function makeCustomer() {
    const res = await request('POST', '/api/v1/auth/register', {
      body: { name: 'عميل قدورة', phone: nextPhone(), password: 'Customer#123', role: 'customer' },
    });
    assert.equal(res.status, 201, JSON.stringify(res.json));
    return String(res.json.token);
  }

  async function makeCourier(nowMs = NOW) {
    const codeRes = await request(
      'GET',
      '/api/v1/admin/courier-registration-code?branchId=br_a',
      { token: ownerToken, nowMs },
    );
    assert.equal(codeRes.status, 200, JSON.stringify(codeRes.json));
    const res = await request('POST', '/api/v1/auth/register', {
      nowMs,
      body: {
        name: 'كابتن دليفري',
        phone: nextPhone(),
        password: 'CourierPassword#1',
        role: 'courier',
        branchId: 'br_a',
        courierRegistrationCode: String(codeRes.json.code),
      },
    });
    assert.equal(res.status, 201, JSON.stringify(res.json));
    return String(res.json.token);
  }

  let orderSeq = 0;
  async function createOrder(
    customerToken: string,
    pin: { lat: number; lng: number } | null = INSIDE_PIN,
    options: { nowMs?: number; pinSource?: string; street?: string } = {},
  ) {
    const res = await request('POST', '/api/v1/orders', {
      token: customerToken,
      nowMs: options.nowMs ?? NOW,
      headers: { 'Idempotency-Key': `loc-order-${orderSeq++}-${crypto.randomUUID()}` },
      body: {
        ...(pin ? { lat: pin.lat, lng: pin.lng } : {}),
        pinSource: options.pinSource ?? 'manual',
        label: 'البيت',
        area: 'المنطقة الأولى',
        street: options.street ?? 'شارع 10 عمارة 2',
        landmark: 'أمام المسجد',
        items: [{ itemId, qty: 1, selectedOptions: [] }],
      },
    });
    assert.equal(res.status, 201, JSON.stringify(res.json));
    return res.json.order as Record<string, unknown>;
  }

  async function advanceToOutForDelivery(
    orderId: string,
    staffToken: string,
    courierToken: string,
    nowMs = NOW,
  ) {
    for (const [path, token] of [
      [`/api/v1/orders/${orderId}/accept`, staffToken],
      [`/api/v1/orders/${orderId}/ready`, staffToken],
      [`/api/v1/courier/orders/${orderId}/pickup`, courierToken],
    ] as const) {
      const res = await request('POST', path, { token, nowMs });
      assert.equal(res.status, 200, `${path}: ${JSON.stringify(res.json)}`);
    }
  }

  return {
    db,
    request,
    ownerToken,
    itemId,
    makeStaff,
    makeCustomer,
    makeCourier,
    createOrder,
    advanceToOutForDelivery,
  };
}

test('Branch pin: staff saves own branch name/address/exact pin with audit, isolation + validation, routing uses stored pin', async () => {
  const h = await harness();
  const staffA = await h.makeStaff('br_a');
  const staffB = await h.makeStaff('br_b');
  const customer = await h.makeCustomer();

  const saved = await h.request('PATCH', '/api/v1/branches/br_a/status', {
    token: staffA,
    body: {
      nameAr: 'قدورة — الفرع الرئيسي',
      addressAr: 'شارع الجمهورية بجوار المحطة',
      lat: 30.051234,
      lng: 31.331234,
    },
  });
  assert.equal(saved.status, 200, JSON.stringify(saved.json));
  const branch = saved.json.branch as Record<string, unknown>;
  assert.equal(branch.lat, 30.051234);
  assert.equal(branch.lng, 31.331234);
  assert.equal(branch.nameAr, 'قدورة — الفرع الرئيسي');

  const audit = await h.db.queryFirst<{ meta_json: string }>(
    "SELECT meta_json FROM audit_log WHERE action = 'branch_settings_update' ORDER BY rowid DESC LIMIT 1",
  );
  const meta = JSON.parse(String(audit?.meta_json));
  assert.equal(meta.latBefore, BRANCH.lat);
  assert.equal(meta.latAfter, 30.051234);
  assert.equal(meta.nameArAfter, 'قدورة — الفرع الرئيسي');

  // Isolation: other branch staff and customers cannot move the pin.
  assert.equal(
    (await h.request('PATCH', '/api/v1/branches/br_a/status', {
      token: staffB,
      body: { lat: 30.0, lng: 31.0 },
    })).status,
    403,
  );
  assert.equal(
    (await h.request('PATCH', '/api/v1/branches/br_a/status', {
      token: customer,
      body: { lat: 30.0, lng: 31.0 },
    })).status,
    403,
  );

  // Validation fails closed instead of silently ignoring/clamping.
  for (const body of [
    { lat: 999, lng: 31.33 },
    { lat: 30.05 },
    { lat: 0, lng: 0 },
    { nameAr: 'x' },
    { addressAr: 'ab' },
    { deliveryRadiusKm: -1 },
    { deliveryFeePiasters: -100 },
  ]) {
    const res = await h.request('PATCH', '/api/v1/branches/br_a/status', { token: staffA, body });
    assert.equal(res.status, 400, JSON.stringify(body));
  }
  const unchanged = await h.request('GET', '/api/v1/branches');
  const brA = (unchanged.json.branches as Array<Record<string, unknown>>).find(
    (b) => b.id === 'br_a',
  );
  assert.equal(brA?.lat, 30.051234);

  // Owner may update any branch; routing distance follows the stored pin.
  const moved = await h.request('PATCH', '/api/v1/branches/br_a/status', {
    token: h.ownerToken,
    body: { lat: INSIDE_PIN.lat, lng: INSIDE_PIN.lng },
  });
  assert.equal(moved.status, 200);
  const routing = await h.request('POST', '/api/v1/routing/resolve', {
    body: { lat: INSIDE_PIN.lat, lng: INSIDE_PIN.lng, area: 'المنطقة الأولى', street: 'شارع 10' },
  });
  assert.equal(routing.status, 200, JSON.stringify(routing.json));
  assert.equal((routing.json.selectedBranch as Record<string, unknown>).id, 'br_a');
  assert.equal(routing.json.distanceKm, 0);

  // Creating a branch without an exact pin is rejected (no guessed default).
  const noPin = await h.request('POST', '/api/v1/branches', {
    token: h.ownerToken,
    body: { id: 'br_c', nameAr: 'فرع جديد', addressAr: 'عنوان تفصيلي' },
  });
  assert.equal(noPin.status, 400);
});

test('Customer pin snapshot: manual pin accepted exactly, invalid/half pins rejected, address-only still works', async () => {
  const h = await harness();
  const customer = await h.makeCustomer();

  const order = await h.createOrder(customer, INSIDE_PIN, { pinSource: 'manual' });
  assert.equal(order.delivery_lat, INSIDE_PIN.lat);
  assert.equal(order.delivery_lng, INSIDE_PIN.lng);
  assert.equal(order.delivery_pin_source, 'manual');
  assert.equal(order.delivery_street, 'شارع 10 عمارة 2');
  assert.equal(order.delivery_landmark, 'أمام المسجد');

  for (const pinBody of [{ lat: 999, lng: 31.33 }, { lat: 30.06 }, { lat: 0, lng: 0 }]) {
    const res = await h.request('POST', '/api/v1/orders', {
      token: customer,
      headers: { 'Idempotency-Key': `bad-pin-${crypto.randomUUID()}` },
      body: {
        ...pinBody,
        label: 'البيت',
        area: 'المنطقة الأولى',
        street: 'شارع 10 عمارة 2',
        items: [{ itemId: h.itemId, qty: 1, selectedOptions: [] }],
      },
    });
    assert.equal(res.status, 400, JSON.stringify(pinBody));
    assert.equal(res.json.code, 'LOCATION_INVALID');
  }

  const addressOnly = await h.createOrder(customer, null);
  assert.equal(addressOnly.delivery_lat, null);
  assert.equal(addressOnly.branch_id, 'br_a');
});

test('Location edit inside zone: quote/confirm applies, history preserves original, cooldown + max edits', async () => {
  const h = await harness();
  const staffA = await h.makeStaff('br_a');
  const customer = await h.makeCustomer();
  const courier = await h.makeCourier();
  const order = await h.createOrder(customer, INSIDE_PIN);
  const orderId = String(order.id);
  await h.advanceToOutForDelivery(orderId, staffA, courier);

  const quoteRes = await h.request('POST', `/api/v1/orders/${orderId}/location/quote`, {
    token: customer,
    body: { ...INSIDE_PIN_2, street: 'شارع 12 عمارة 5', pinSource: 'manual' },
  });
  assert.equal(quoteRes.status, 200, JSON.stringify(quoteRes.json));
  const quote = quoteRes.json.quote as Record<string, unknown>;
  assert.equal(quote.status, 'quoted');
  assert.equal(quote.outsideZone, false);
  assert.equal(quote.requiresBranchApproval, false);
  assert.equal(quote.extraFeePiasters, 0);
  assert.equal(quote.newTotalPiasters, quote.oldTotalPiasters);
  assert.equal((quote.oldLocation as Record<string, unknown>).lat, INSIDE_PIN.lat);
  assert.equal((quote.newLocation as Record<string, unknown>).lat, INSIDE_PIN_2.lat);
  assert.equal(quote.editsRemaining, 3);

  const confirm = await h.request('POST', `/api/v1/orders/${orderId}/location/confirm`, {
    token: customer,
    body: { quoteId: quote.quoteId, acceptExtraFee: false },
  });
  assert.equal(confirm.status, 200, JSON.stringify(confirm.json));
  assert.equal((confirm.json.locationChange as Record<string, unknown>).status, 'applied');
  const updatedOrder = confirm.json.order as Record<string, unknown>;
  assert.equal(updatedOrder.delivery_lat, INSIDE_PIN_2.lat);
  assert.equal(updatedOrder.delivery_street, 'شارع 12 عمارة 5');
  assert.equal(updatedOrder.total_piasters, order.total_piasters);
  assert.equal(updatedOrder.location_edit_count, 1);

  // Realtime: branch + assigned courier notified, payload has no coordinates.
  for (const token of [staffA, courier]) {
    const feed = await h.request('GET', '/api/v1/events/feed?since=0', { token });
    const events = (feed.json.events as Array<Record<string, unknown>>).filter(
      (e) => e.eventType === 'order_location_changed',
    );
    assert.equal(events.length, 1);
    assert.ok(!JSON.stringify(events[0]).includes(String(INSIDE_PIN_2.lat)));
  }

  // History preserves the original pin.
  const history = await h.request('GET', `/api/v1/orders/${orderId}/location-changes`, {
    token: customer,
  });
  const changes = history.json.locationChanges as Array<Record<string, unknown>>;
  assert.equal(changes.length, 1);
  assert.equal((changes[0].oldLocation as Record<string, unknown>).street, 'شارع 10 عمارة 2');
  assert.equal((changes[0].newLocation as Record<string, unknown>).street, 'شارع 12 عمارة 5');

  // Cooldown: immediate second edit is refused with retry hint.
  const cooldown = await h.request('POST', `/api/v1/orders/${orderId}/location/quote`, {
    token: customer,
    nowMs: NOW + 10_000,
    body: { ...INSIDE_PIN, street: 'شارع 10 عمارة 2' },
  });
  assert.equal(cooldown.status, 429);
  assert.equal(cooldown.json.code, 'LOCATION_EDIT_COOLDOWN');

  // Edits 2 and 3 succeed after cooldown; the 4th hits the limit.
  let t = NOW + 61_000;
  for (const pin of [INSIDE_PIN, INSIDE_PIN_2]) {
    const q = await h.request('POST', `/api/v1/orders/${orderId}/location/quote`, {
      token: customer,
      nowMs: t,
      body: { ...pin, street: `شارع ${t}` },
    });
    assert.equal(q.status, 200, JSON.stringify(q.json));
    const c = await h.request('POST', `/api/v1/orders/${orderId}/location/confirm`, {
      token: customer,
      nowMs: t,
      body: { quoteId: (q.json.quote as Record<string, unknown>).quoteId, acceptExtraFee: true },
    });
    assert.equal(c.status, 200, JSON.stringify(c.json));
    t += 61_000;
  }
  const fourth = await h.request('POST', `/api/v1/orders/${orderId}/location/quote`, {
    token: customer,
    nowMs: t,
    body: { ...INSIDE_PIN, street: 'شارع آخر' },
  });
  assert.equal(fourth.status, 409);
  assert.equal(fourth.json.code, 'LOCATION_EDIT_LIMIT_REACHED');

  // Another customer cannot edit or read history.
  const stranger = await h.makeCustomer();
  assert.equal(
    (await h.request('POST', `/api/v1/orders/${orderId}/location/quote`, {
      token: stranger,
      nowMs: t,
      body: { ...INSIDE_PIN },
    })).status,
    403,
  );
  assert.equal(
    (await h.request('GET', `/api/v1/orders/${orderId}/location-changes`, { token: stranger }))
      .status,
    403,
  );
});

test('Location edit outside zone: fee quote + customer confirmation + branch approve/reject, then failed-delivery return', async () => {
  const h = await harness();
  const staffA = await h.makeStaff('br_a');
  const staffB = await h.makeStaff('br_b');
  const customer = await h.makeCustomer();
  const courier = await h.makeCourier();
  const order = await h.createOrder(customer, INSIDE_PIN);
  const orderId = String(order.id);
  await h.advanceToOutForDelivery(orderId, staffA, courier);

  const quoteRes = await h.request('POST', `/api/v1/orders/${orderId}/location/quote`, {
    token: customer,
    body: { ...OUTSIDE_PIN, street: 'طريق بعيد عمارة 1' },
  });
  const quote = quoteRes.json.quote as Record<string, unknown>;
  assert.equal(quote.outsideZone, true);
  assert.equal(quote.requiresBranchApproval, true);
  assert.ok(Number(quote.extraFeePiasters) > 0);
  assert.equal(
    Number(quote.newTotalPiasters) - Number(quote.oldTotalPiasters),
    Number(quote.extraFeePiasters),
  );
  assert.equal(
    Number(quote.newDeliveryFeePiasters) - Number(quote.oldDeliveryFeePiasters),
    Number(quote.extraFeePiasters),
  );

  // Customer must explicitly accept the extra COD difference.
  const noAccept = await h.request('POST', `/api/v1/orders/${orderId}/location/confirm`, {
    token: customer,
    body: { quoteId: quote.quoteId, acceptExtraFee: false },
  });
  assert.equal(noAccept.status, 409);
  assert.equal(noAccept.json.code, 'LOCATION_FEE_CONFIRMATION_REQUIRED');
  assert.equal(noAccept.json.extraFeePiasters, quote.extraFeePiasters);

  const pending = await h.request('POST', `/api/v1/orders/${orderId}/location/confirm`, {
    token: customer,
    body: { quoteId: quote.quoteId, acceptExtraFee: true },
  });
  assert.equal(pending.status, 200, JSON.stringify(pending.json));
  assert.equal(
    (pending.json.locationChange as Record<string, unknown>).status,
    'pending_branch_approval',
  );
  // Order snapshot unchanged until the branch decides.
  assert.equal((pending.json.order as Record<string, unknown>).delivery_lat, INSIDE_PIN.lat);
  assert.equal(
    ((pending.json.order as Record<string, unknown>).pendingLocationChange as Record<string, unknown>)
      .status,
    'pending_branch_approval',
  );

  // One pending at a time; other-branch staff cannot decide.
  assert.equal(
    (await h.request('POST', `/api/v1/orders/${orderId}/location/quote`, {
      token: customer,
      body: { ...INSIDE_PIN_2 },
    })).status,
    409,
  );
  assert.equal(
    (await h.request('POST', `/api/v1/admin/orders/${orderId}/location-change/approve`, {
      token: staffB,
      body: {},
    })).status,
    403,
  );
  // Reject needs a reason.
  assert.equal(
    (await h.request('POST', `/api/v1/admin/orders/${orderId}/location-change/reject`, {
      token: staffA,
      body: {},
    })).status,
    400,
  );
  const rejected = await h.request(
    'POST',
    `/api/v1/admin/orders/${orderId}/location-change/reject`,
    { token: staffA, body: { reason: 'الموقع الجديد خارج نطاق تغطية الفرع الليلة' } },
  );
  assert.equal(rejected.status, 200, JSON.stringify(rejected.json));
  assert.equal((rejected.json.locationChange as Record<string, unknown>).status, 'rejected');
  assert.equal((rejected.json.order as Record<string, unknown>).delivery_lat, INSIDE_PIN.lat);
  assert.equal((rejected.json.order as Record<string, unknown>).total_piasters, order.total_piasters);

  // Customer retries; branch approves; fee/total increase by the quoted extra.
  const quote2 = await h.request('POST', `/api/v1/orders/${orderId}/location/quote`, {
    token: customer,
    body: { ...OUTSIDE_PIN, street: 'طريق بعيد عمارة 1' },
  });
  const q2 = quote2.json.quote as Record<string, unknown>;
  await h.request('POST', `/api/v1/orders/${orderId}/location/confirm`, {
    token: customer,
    body: { quoteId: q2.quoteId, acceptExtraFee: true },
  });
  const approved = await h.request(
    'POST',
    `/api/v1/admin/orders/${orderId}/location-change/approve`,
    { token: staffA, body: { reason: 'المندوب قريب من الموقع الجديد' } },
  );
  assert.equal(approved.status, 200, JSON.stringify(approved.json));
  assert.equal((approved.json.locationChange as Record<string, unknown>).status, 'applied');
  const approvedOrder = approved.json.order as Record<string, unknown>;
  assert.equal(approvedOrder.delivery_lat, OUTSIDE_PIN.lat);
  assert.equal(
    Number(approvedOrder.total_piasters),
    Number(order.total_piasters) + Number(q2.extraFeePiasters),
  );

  // If the customer then becomes unreachable, existing fail/return flow works.
  const failed = await h.request('POST', `/api/v1/courier/orders/${orderId}/fail-delivery`, {
    token: courier,
    body: { reason: 'العميل غير متاح في الموقع الجديد', note: 'اتصلت 3 مرات' },
  });
  assert.equal(failed.status, 200, JSON.stringify(failed.json));
  assert.equal((failed.json.order as Record<string, unknown>).status, 'returning_to_branch');
  const returned = await h.request('POST', `/api/v1/orders/${orderId}/confirm-return`, {
    token: staffA,
  });
  assert.equal(returned.status, 200);
  assert.equal((returned.json.order as Record<string, unknown>).status, 'returned_to_branch');

  // Returned order location can no longer be edited.
  const tooLate = await h.request('POST', `/api/v1/orders/${orderId}/location/quote`, {
    token: customer,
    body: { ...INSIDE_PIN },
  });
  assert.equal(tooLate.status, 409);
  assert.equal(tooLate.json.code, 'LOCATION_EDIT_NOT_ALLOWED');
});

test('Geofenced completion: inside passes, outside rejected with distance, accuracy credited with cap, PIN checked first', async () => {
  const h = await harness();
  const staffA = await h.makeStaff('br_a');
  const customer = await h.makeCustomer();

  async function outOrder() {
    const courier = await h.makeCourier();
    const order = await h.createOrder(customer, INSIDE_PIN);
    await h.advanceToOutForDelivery(String(order.id), staffA, courier);
    return { courier, order };
  }
  const deliver = (courier: string, orderId: string, body: Record<string, unknown>) =>
    h.request('POST', `/api/v1/courier/orders/${orderId}/deliver`, { token: courier, body });

  // Inside the 200m radius: completes, distance audited/stored.
  {
    const { courier, order } = await outOrder();
    const res = await deliver(courier, String(order.id), {
      pin: order.delivery_pin,
      lat: INSIDE_PIN.lat,
      lng: INSIDE_PIN.lng,
      accuracyMeters: 12,
    });
    assert.equal(res.status, 200, JSON.stringify(res.json));
    const delivered = res.json.order as Record<string, unknown>;
    assert.equal(delivered.status, 'delivered');
    assert.equal(delivered.delivered_distance_meters, 0);
    assert.equal(delivered.delivered_accuracy_meters, 12);
    // Delivered order location is frozen.
    const quote = await h.request('POST', `/api/v1/orders/${order.id}/location/quote`, {
      token: customer,
      body: { ...INSIDE_PIN_2 },
    });
    assert.equal(quote.status, 409);
  }

  // ~334m away: rejected with clear Arabic + distances; order stays active.
  {
    const { courier, order } = await outOrder();
    const far = { lat: INSIDE_PIN.lat + 0.003, lng: INSIDE_PIN.lng };
    const wrongPin = await deliver(courier, String(order.id), {
      pin: order.delivery_pin === '0000' ? '0001' : '0000',
      ...far,
      accuracyMeters: 5,
    });
    assert.equal(wrongPin.status, 400);
    assert.equal(wrongPin.json.code, 'DELIVERY_PIN_INVALID');

    const noGps = await deliver(courier, String(order.id), { pin: order.delivery_pin });
    assert.equal(noGps.status, 400);
    assert.equal(noGps.json.code, 'GEOFENCE_LOCATION_REQUIRED');

    const outside = await deliver(courier, String(order.id), {
      pin: order.delivery_pin,
      ...far,
      accuracyMeters: 5,
    });
    assert.equal(outside.status, 422, JSON.stringify(outside.json));
    assert.equal(outside.json.code, 'GEOFENCE_OUTSIDE_RADIUS');
    assert.ok(Number(outside.json.distanceMeters) > 300);
    assert.equal(outside.json.radiusMeters, 200);
    assert.match(String(outside.json.error), /بعيد عن نقطة تسليم العميل/);

    const audit = await h.db.queryFirst<{ action: string }>(
      "SELECT action FROM order_audit_logs WHERE order_id = ? AND action = 'delivery_geofence_rejected'",
      [String(order.id)],
    );
    assert.ok(audit);

    // Poor accuracy is credited but capped at 100m: 334 - 100 = 234 > 200.
    const poorAccuracy = await deliver(courier, String(order.id), {
      pin: order.delivery_pin,
      ...far,
      accuracyMeters: 900,
    });
    assert.equal(poorAccuracy.status, 422);
    assert.ok(Number(poorAccuracy.json.effectiveDistanceMeters) > 200);

    // Courier cannot self-override.
    const selfOverride = await deliver(courier, String(order.id), {
      pin: order.delivery_pin,
      ...far,
      geofenceOverride: true,
      overrideReason: 'أنا عند العميل',
    });
    assert.equal(selfOverride.status, 403);
    assert.equal(selfOverride.json.code, 'GEOFENCE_OVERRIDE_FORBIDDEN');

    // Moving inside the radius then completes normally.
    const ok = await deliver(courier, String(order.id), {
      pin: order.delivery_pin,
      lat: INSIDE_PIN.lat + 0.001,
      lng: INSIDE_PIN.lng,
      accuracyMeters: 20,
    });
    assert.equal(ok.status, 200, JSON.stringify(ok.json));
  }

  // Accuracy credit can bring a borderline fix inside: ~278m - 100m <= 200m.
  {
    const { courier, order } = await outOrder();
    const res = await deliver(courier, String(order.id), {
      pin: order.delivery_pin,
      lat: INSIDE_PIN.lat + 0.0025,
      lng: INSIDE_PIN.lng,
      accuracyMeters: 100,
    });
    assert.equal(res.status, 200, JSON.stringify(res.json));
  }

  // Address-only order (no customer pin): completes, geofence skipped+audited.
  {
    const courier = await h.makeCourier();
    const order = await h.createOrder(customer, null);
    await h.advanceToOutForDelivery(String(order.id), staffA, courier);
    const res = await deliver(courier, String(order.id), { pin: order.delivery_pin });
    assert.equal(res.status, 200, JSON.stringify(res.json));
    const audit = await h.db.queryFirst<{ meta_json: string }>(
      "SELECT meta_json FROM order_audit_logs WHERE order_id = ? AND action = 'order_delivered_pin_verified'",
      [String(order.id)],
    );
    assert.equal(JSON.parse(String(audit?.meta_json)).geofence, 'skipped_no_customer_pin');
  }
});

test('Geofence override: manager/owner only, mandatory reason, PIN still required, audited', async () => {
  const h = await harness();
  const staffA = await h.makeStaff('br_a');
  const staffB = await h.makeStaff('br_b');
  const customer = await h.makeCustomer();
  const courier = await h.makeCourier();
  const order = await h.createOrder(customer, INSIDE_PIN);
  const orderId = String(order.id);
  await h.advanceToOutForDelivery(orderId, staffA, courier);
  const far = { lat: INSIDE_PIN.lat + 0.01, lng: INSIDE_PIN.lng };

  const override = (token: string, body: Record<string, unknown>) =>
    h.request('POST', `/api/v1/admin/orders/${orderId}/deliver-override`, { token, body });

  assert.equal((await override(courier, { pin: order.delivery_pin, reason: 'عند العميل' })).status, 403);
  assert.equal((await override(customer, { pin: order.delivery_pin, reason: 'عند العميل' })).status, 403);
  assert.equal((await override(staffB, { pin: order.delivery_pin, reason: 'عند العميل' })).status, 403);
  const noReason = await override(staffA, { pin: order.delivery_pin, reason: '' });
  assert.equal(noReason.status, 400);
  assert.equal(noReason.json.code, 'GEOFENCE_OVERRIDE_REASON_REQUIRED');
  const wrongPin = await override(staffA, {
    pin: order.delivery_pin === '0000' ? '0001' : '0000',
    reason: 'العميل أكد الاستلام تليفونيًا',
  });
  assert.equal(wrongPin.status, 400);
  assert.equal(wrongPin.json.code, 'DELIVERY_PIN_INVALID');

  const ok = await override(staffA, {
    pin: order.delivery_pin,
    reason: 'GPS المندوب غير دقيق والعميل أكد الاستلام تليفونيًا',
    ...far,
    accuracyMeters: 80,
  });
  assert.equal(ok.status, 200, JSON.stringify(ok.json));
  const delivered = ok.json.order as Record<string, unknown>;
  assert.equal(delivered.status, 'delivered');
  assert.ok(delivered.geofence_override_by);
  assert.match(String(delivered.geofence_override_reason), /GPS/);
  assert.ok(Number(delivered.delivered_distance_meters) > 1000);

  const audit = await h.db.queryFirst<{ meta_json: string; reason: string }>(
    "SELECT meta_json, reason FROM order_audit_logs WHERE order_id = ? AND action = 'order_delivered_geofence_override'",
    [orderId],
  );
  assert.ok(audit);
  assert.equal(JSON.parse(String(audit.meta_json)).geofence, 'override');

  // Owner can override too (second order).
  const courier2 = await h.makeCourier();
  const order2 = await h.createOrder(customer, INSIDE_PIN);
  await h.advanceToOutForDelivery(String(order2.id), staffA, courier2);
  const ownerOk = await h.request(
    'POST',
    `/api/v1/admin/orders/${order2.id}/deliver-override`,
    { token: h.ownerToken, body: { pin: order2.delivery_pin, reason: 'تأكيد هاتفي من العميل' } },
  );
  assert.equal(ownerOk.status, 200, JSON.stringify(ownerOk.json));
});
