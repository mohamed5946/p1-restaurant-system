import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';

import { NodeSqliteAdapter } from '../src/adapters/node_sqlite_adapter.ts';
import { createApp } from '../src/app.ts';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const readMigration = (name: string) =>
  fs.readFileSync(path.join(__dirname, '../migrations', name), 'utf8');

const NOW = 1_767_300_000_000;
let phoneSeq = 0;
const nextPhone = () => `012${String(30_000_000 + phoneSeq++ * 167).slice(0, 8)}`;

async function harness() {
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
    jwtSecret: `sla_secret_${crypto.randomUUID()}_${crypto.randomUUID()}`,
    slaAcceptSeconds: 600,
    autoTransferSeconds: 300,
    demoOtpHint: false,
    allowDemoSeed: false,
    enforceSensitiveOtp: false,
    ownerBootstrapSecret: 'SlaBootstrap#2026',
    environment: 'production',
    passwordPbkdf2Iterations: 1000,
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
      bootstrapSecret: 'SlaBootstrap#2026',
    },
  });
  const ownerToken = String(ownerRes.json.token);
  for (const [id, lat] of [['br_a', 30.05], ['br_b', 30.09]] as const) {
    const res = await request('POST', '/api/v1/branches', {
      token: ownerToken,
      body: {
        id,
        nameAr: `فرع ${id}`,
        addressAr: 'عنوان الفرع التفصيلي',
        lat,
        lng: 31.33,
        deliveryRadiusKm: 5,
        deliveryFeePiasters: 2000,
        zones: ['المنطقة الأولى'],
      },
    });
    assert.equal(res.status, 201, JSON.stringify(res.json));
  }
  const itemRes = await request('POST', '/api/v1/admin/menu-items', {
    token: ownerToken,
    body: { categoryId: 'koshary', nameAr: 'كشري', descriptionAr: 'كشري', basePricePiasters: 5000 },
  });
  const itemId = String(itemRes.json.itemId);

  async function makeStaff(branchId: string) {
    const phone = nextPhone();
    await request('POST', '/api/v1/admin/staff', {
      token: ownerToken,
      body: { name: 'مدير فرع', phone, password: 'StaffPassword#1', role: 'branch_staff', branchId },
    });
    const login = await request('POST', '/api/v1/auth/login', {
      body: { phone, password: 'StaffPassword#1' },
    });
    return String(login.json.token);
  }
  async function makeCustomer() {
    const res = await request('POST', '/api/v1/auth/register', {
      body: { name: 'عميل', phone: nextPhone(), password: 'Customer#123', role: 'customer' },
    });
    return String(res.json.token);
  }
  async function makeCourier(nowMs = NOW) {
    const codeRes = await request('GET', '/api/v1/admin/courier-registration-code?branchId=br_a', {
      token: ownerToken,
      nowMs,
    });
    const res = await request('POST', '/api/v1/auth/register', {
      nowMs,
      body: {
        name: 'كابتن',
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
  let seq = 0;
  async function createOrder(customerToken: string, nowMs = NOW) {
    const res = await request('POST', '/api/v1/orders', {
      token: customerToken,
      nowMs,
      headers: { 'Idempotency-Key': `sla-order-${seq++}-${crypto.randomUUID()}` },
      body: {
        lat: 30.055,
        lng: 31.33,
        label: 'البيت',
        area: 'المنطقة الأولى',
        street: 'شارع 10 عمارة 2',
        items: [{ itemId, qty: 1, selectedOptions: [] }],
      },
    });
    assert.equal(res.status, 201, JSON.stringify(res.json));
    return res.json.order as Record<string, unknown>;
  }
  async function feedEvents(token: string, eventType: string) {
    const feed = await request('GET', '/api/v1/events/feed?since=0', { token });
    return (feed.json.events as Array<Record<string, unknown>>).filter(
      (e) => e.eventType === eventType,
    );
  }
  return { db, app, request, ownerToken, makeStaff, makeCustomer, makeCourier, createOrder, feedEvents };
}

test('Approval window is 600s: deadline, no expiry/transfer inside window, expiry event once, transfer after grace', async () => {
  const h = await harness();
  const staffA = await h.makeStaff('br_a');
  const staffB = await h.makeStaff('br_b');
  const customer = await h.makeCustomer();
  const order = await h.createOrder(customer);
  const orderId = String(order.id);
  assert.equal(order.branch_id, 'br_a');
  assert.equal(Number(order.accept_deadline_at), NOW + 600_000);

  // order_created carries the deadline so apps can count down/stop ringing.
  const created = await h.feedEvents(staffA, 'order_created');
  assert.equal(created.length, 1);
  assert.equal((created[0].data as Record<string, unknown>).acceptDeadlineAt, NOW + 600_000);
  assert.equal((created[0].data as Record<string, unknown>).slaAcceptSeconds, 600);

  // Inside the window (599s): sweep emits nothing, no transfer.
  await h.app.sweepOverdueOrders(NOW + 599_000);
  assert.equal((await h.feedEvents(staffA, 'order_acceptance_expired')).length, 0);
  let row = await h.db.queryFirst<{ branch_id: string; status: string }>(
    'SELECT branch_id, status FROM orders WHERE id = ?',
    [orderId],
  );
  assert.equal(row?.branch_id, 'br_a');
  assert.equal(row?.status, 'pending_acceptance');

  // At expiry (601s): exactly one expiry event, still same branch (grace).
  await h.app.sweepOverdueOrders(NOW + 601_000);
  await h.app.sweepOverdueOrders(NOW + 602_000);
  const expired = await h.feedEvents(staffA, 'order_acceptance_expired');
  assert.equal(expired.length, 1);
  assert.equal((expired[0].data as Record<string, unknown>).expired, true);
  assert.equal((await h.feedEvents(customer, 'order_acceptance_expired')).length, 1);
  assert.equal((await h.feedEvents(staffB, 'order_acceptance_expired')).length, 0);
  row = await h.db.queryFirst('SELECT branch_id, status FROM orders WHERE id = ?', [orderId]);
  assert.equal(row?.branch_id, 'br_a');

  // After deadline + 300s grace (901s): auto-transfer to br_b with a fresh
  // 600s window; old branch gets transferred_away, new branch rings.
  await h.app.sweepOverdueOrders(NOW + 901_000);
  row = await h.db.queryFirst(
    'SELECT branch_id, status, accept_deadline_at FROM orders WHERE id = ?',
    [orderId],
  );
  assert.equal(row?.branch_id, 'br_b');
  assert.equal(Number((row as Record<string, unknown>).accept_deadline_at), NOW + 901_000 + 600_000);
  assert.equal((await h.feedEvents(staffA, 'order_transferred_away')).length, 1);
  assert.equal((await h.feedEvents(staffB, 'order_transferred')).length, 1);
  const transferred = await h.feedEvents(staffB, 'order_transferred');
  assert.equal(
    (transferred[0].data as Record<string, unknown>).acceptDeadlineAt,
    NOW + 901_000 + 600_000,
  );

  // New branch can accept inside its window; accepted event stops ringing.
  const accept = await h.request('POST', `/api/v1/orders/${orderId}/accept`, {
    token: staffB,
    nowMs: NOW + 910_000,
  });
  assert.equal(accept.status, 200, JSON.stringify(accept.json));
  const accepted = await h.feedEvents(staffB, 'order_accepted');
  assert.equal(accepted.length, 1);
  assert.equal((accepted[0].data as Record<string, unknown>).orderStatus, 'preparing');
});

test('Reject and cancel emit stop-ringing events with orderStatus data', async () => {
  const h = await harness();
  const staffA = await h.makeStaff('br_a');
  const staffB = await h.makeStaff('br_b');
  const customer = await h.makeCustomer();

  const order = await h.createOrder(customer);
  const noReason = await h.request('POST', `/api/v1/orders/${order.id}/reject`, {
    token: staffA,
    body: {},
  });
  assert.equal(noReason.status, 400);
  assert.equal(
    (await h.request('POST', `/api/v1/orders/${order.id}/reject`, {
      token: staffB,
      body: { reason: 'لا يوجد خامات' },
    })).status,
    403,
  );
  const rejected = await h.request('POST', `/api/v1/orders/${order.id}/reject`, {
    token: staffA,
    body: { reason: 'المطبخ مغلق مؤقتًا' },
  });
  assert.equal(rejected.status, 200, JSON.stringify(rejected.json));
  assert.equal((rejected.json.order as Record<string, unknown>).status, 'cancelled');
  assert.equal(
    (rejected.json.order as Record<string, unknown>).cancelled_by_role,
    'branch_staff',
  );
  for (const token of [staffA, customer, h.ownerToken]) {
    const events = await h.feedEvents(token, 'order_rejected');
    assert.equal(events.length, 1);
    assert.equal((events[0].data as Record<string, unknown>).orderStatus, 'cancelled');
  }
  // Rejecting again / accepting a rejected order fails.
  assert.equal(
    (await h.request('POST', `/api/v1/orders/${order.id}/accept`, { token: staffA })).status,
    409,
  );

  const order2 = await h.createOrder(customer);
  const cancelled = await h.request('POST', `/api/v1/orders/${order2.id}/cancel`, {
    token: customer,
    body: { reason: 'غيرت رأيي' },
  });
  assert.equal(cancelled.status, 200);
  const cancelEvents = await h.feedEvents(staffA, 'order_cancelled');
  assert.equal(cancelEvents.length, 1);
  assert.equal((cancelEvents[0].data as Record<string, unknown>).orderStatus, 'cancelled');
});

test('Ready rings couriers; claimed/pickup stops ringing on other couriers; returned event covers return', async () => {
  const h = await harness();
  const staffA = await h.makeStaff('br_a');
  const customer = await h.makeCustomer();
  const courier1 = await h.makeCourier();
  const courier2 = await h.makeCourier();
  const order = await h.createOrder(customer);
  const orderId = String(order.id);

  await h.request('POST', `/api/v1/orders/${orderId}/accept`, { token: staffA });
  await h.request('POST', `/api/v1/orders/${orderId}/ready`, { token: staffA });
  for (const token of [courier1, courier2]) {
    const ready = await h.feedEvents(token, 'order_ready');
    assert.equal(ready.length, 1);
    assert.equal((ready[0].data as Record<string, unknown>).orderStatus, 'ready');
  }

  const pickup = await h.request('POST', `/api/v1/courier/orders/${orderId}/pickup`, {
    token: courier1,
  });
  assert.equal(pickup.status, 200, JSON.stringify(pickup.json));
  // The other courier receives order_picked_up (claimed) and stops ringing.
  const claimedForOther = await h.feedEvents(courier2, 'order_picked_up');
  assert.equal(claimedForOther.length, 1);
  assert.equal(
    (claimedForOther[0].data as Record<string, unknown>).orderStatus,
    'out_for_delivery',
  );
  assert.ok((claimedForOther[0].data as Record<string, unknown>).claimedByCourierId);
  assert.equal((await h.feedEvents(customer, 'order_picked_up')).length, 1);

  // Failed delivery + branch-confirmed return events.
  await h.request('POST', `/api/v1/courier/orders/${orderId}/fail-delivery`, {
    token: courier1,
    body: { reason: 'العميل غير متاح' },
  });
  assert.equal((await h.feedEvents(staffA, 'delivery_failed')).length, 1);
  await h.request('POST', `/api/v1/orders/${orderId}/confirm-return`, { token: staffA });
  const returned = await h.feedEvents(courier1, 'return_confirmed');
  assert.equal(returned.length, 1);
  assert.equal((returned[0].data as Record<string, unknown>).orderStatus, 'returned_to_branch');
});
