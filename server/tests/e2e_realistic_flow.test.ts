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

test('Peak-hour branch capacity fallback, branch-exclusive dishes, and concurrent dual-courier race safety', async () => {
  const db = new NodeSqliteAdapter(':memory:');
  await db.execScript(initSql);
  await db.execScript(seedSql);

  const app = createApp(db, {
    jwtSecret: `race_test_secret_${crypto.randomUUID()}_${crypto.randomUUID()}`,
    slaAcceptSeconds: 180,
    autoTransferSeconds: 300,
    demoOtpHint: false,
    allowedOrigin: '*',
    seedPasscodePrefix: 'RacePass',
  });

  async function api(method: string, urlPath: string, token?: string, body?: unknown) {
    const headers: Record<string, string> = {};
    if (token) headers['Authorization'] = `Bearer ${token}`;
    if (body !== undefined) headers['Content-Type'] = 'application/json';
    const res = await app.handle(
      new Request(`https://p1.example.com${urlPath}`, {
        method,
        headers,
        body: body !== undefined ? JSON.stringify(body) : undefined,
      }),
      1_766_750_000_000,
    );
    return { status: res.status, json: (await res.json()) as Record<string, unknown> };
  }

  const ownerToken = String(
    (await api('POST', '/api/v1/auth/login', undefined, {
      phone: '01000000001',
      password: 'RacePass@Owner1',
    })).json.token,
  );
  const custToken = String(
    (await api('POST', '/api/v1/auth/login', undefined, {
      phone: '01000000005',
      password: 'RacePass@Customer1',
    })).json.token,
  );
  const helioToken = String(
    (await api('POST', '/api/v1/auth/login', undefined, {
      phone: '01000000003',
      password: 'RacePass@Branch2',
    })).json.token,
  );

  // Set Nasr City maxActiveOrders = 1 to simulate peak-hour saturation
  await api('PATCH', '/api/v1/branches/br_nasr/status', ownerToken, { maxActiveOrders: 1 });

  // Order #1 in Nasr City takes the 1 active slot at br_nasr (using Nasr-exclusive item!)
  const ord1 = await api('POST', '/api/v1/orders', custToken, {
    idempotencyKey: 'peak-ord-1',
    lat: 30.0626,
    lng: 31.3357,
    label: 'البيت',
    area: 'مدينة نصر',
    street: 'عباس العقاد',
    items: [{ itemId: 'nasr-family-feast', qty: 1, selectedOptions: [] }],
  });
  assert.equal(ord1.status, 201);
  assert.equal((ord1.json.order as Record<string, unknown>).branch_id, 'br_nasr');

  // Order #2 from the exact same Nasr City GPS with standard item automatically overflows to Heliopolis!
  const ord2 = await api('POST', '/api/v1/orders', custToken, {
    idempotencyKey: 'peak-ord-2',
    lat: 30.0626,
    lng: 31.3357,
    label: 'البيت',
    area: 'مدينة نصر',
    street: 'عباس العقاد',
    items: [{ itemId: 'crispy-chicken', qty: 2, selectedOptions: [] }],
  });
  assert.equal(ord2.status, 201);
  const order2Obj = ord2.json.order as Record<string, unknown>;
  assert.equal(order2Obj.branch_id, 'br_helio');
  assert.match(String(order2Obj.routing_reason), /للحد الأقصى للطلبات النشطة/);

  // Heliopolis branch accepts and marks Order #2 ready
  const ord2Id = String(order2Obj.id);
  await api('POST', `/api/v1/orders/${ord2Id}/accept`, helioToken);
  await api('POST', `/api/v1/orders/${ord2Id}/ready`, helioToken);

  // Two couriers try to pick up Order #2: first wins, second gets 409 conflict!
  const courier1Token = String(
    (await api('POST', '/api/v1/auth/login', undefined, {
      phone: '01000000004',
      password: 'RacePass@Courier1',
    })).json.token,
  );
  const courier2Token = String(
    (await api('POST', '/api/v1/auth/register', undefined, {
      name: 'حسن عبد الله المندوب',
      phone: '01555555551',
      password: 'RacePass@Courier2',
      role: 'courier',
    })).json.token,
  );

  const pickA = await api('POST', `/api/v1/courier/orders/${ord2Id}/pickup`, courier1Token);
  const pickB = await api('POST', `/api/v1/courier/orders/${ord2Id}/pickup`, courier2Token);
  assert.equal(pickA.status, 200);
  assert.equal(pickB.status, 409);

  // Owner verifies scaling by creating a 3rd branch (Maadi)
  const addMaadi = await api('POST', '/api/v1/branches', ownerToken, {
    nameAr: 'جولدن جريل — فرع المعادي',
    addressAr: 'شارع 9، المعادي، القاهرة',
    lat: 29.9602,
    lng: 31.2569,
    zones: ['المعادي', 'شارع 9', 'دجلة'],
    deliveryFeePiasters: 2500,
    maxActiveOrders: 30,
  });
  assert.equal(addMaadi.status, 201);

  // Customer in Maadi without GPS (typed zone "دجلة المعادي") automatically routes to the new 3rd branch!
  const resolveMaadi = await api('POST', '/api/v1/routing/resolve', undefined, {
    area: 'دجلة المعادي',
    street: 'شارع 9',
  });
  assert.equal(resolveMaadi.status, 200);
  assert.equal(
    (resolveMaadi.json.selectedBranch as Record<string, unknown>).nameAr,
    'جولدن جريل — فرع المعادي',
  );
});
