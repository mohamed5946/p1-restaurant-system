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
const upgradeSql = fs.readFileSync(
  path.join(__dirname, '../migrations/0003_qadora_production_upgrade.sql'),
  'utf8',
);
const realtimeSql = fs.readFileSync(
  path.join(__dirname, '../migrations/0004_qadora_realtime_security_perf.sql'),
  'utf8',
);
const courierCodeSql = fs.readFileSync(
  path.join(__dirname, '../migrations/0005_courier_registration_codes.sql'),
  'utf8',
);
const locationSql = fs.readFileSync(
  path.join(__dirname, '../migrations/0006_location_geofence.sql'),
  'utf8',
);
const slaSql = fs.readFileSync(
  path.join(__dirname, '../migrations/0007_sla_realtime_events.sql'),
  'utf8',
);

test('Qadora Multi-Branch Peak Capacity Overflow, Branch-Exclusive Dishes, and Dual-Courier Pickup Race Safety', async () => {
  const db = new NodeSqliteAdapter(':memory:');
  await db.execScript(initSql);
  await db.execScript(seedSql);
  await db.execScript(upgradeSql);
  await db.execScript(realtimeSql);
  await db.execScript(courierCodeSql);
  await db.execScript(locationSql);
  await db.execScript(slaSql);

  const app = createApp(db, {
    jwtSecret: `qadora_race_secret_${crypto.randomUUID()}_${crypto.randomUUID()}`,
    slaAcceptSeconds: 600,
    autoTransferSeconds: 300,
    demoOtpHint: false,
    allowDemoSeed: false,
    enforceSensitiveOtp: true,
    ownerBootstrapSecret: 'QadoraRace#Secret2026',
    allowedOrigin: '*',
  });

  const now0 = 1_767_220_000_000;

  async function api(method: string, urlPath: string, token?: string, body?: unknown) {
    const headers: Record<string, string> = {};
    if (token) headers['Authorization'] = `Bearer ${token}`;
    if (body !== undefined) headers['Content-Type'] = 'application/json';
    const res = await app.handle(
      new Request(`https://p1-restaurant-api.ma4670156.workers.dev${urlPath}`, {
        method,
        headers,
        body: body !== undefined ? JSON.stringify(body) : undefined,
      }),
      now0,
    );
    return { status: res.status, json: (await res.json()) as Record<string, unknown> };
  }

  const ownerToken = String(
    (
      await api('POST', '/api/v1/auth/bootstrap-owner', undefined, {
        name: 'إدارة قدورة',
        phone: '01011110000',
        password: 'QadoraOwnerPassword1',
        bootstrapSecret: 'QadoraRace#Secret2026',
      })
    ).json.token,
  );

  // Owner adds 2 real branches + staff + 2 Qadora dishes (1 shared crepe, 1 branch-exclusive pizza)
  await api('POST', '/api/v1/branches', ownerToken, {
    id: 'br_a',
    nameAr: 'قدورة — فرع أ',
    addressAr: 'المنطقة الأولى',
    lat: 30.0626,
    lng: 31.3357,
    zones: ['المنطقة الأولى'],
    deliveryFeePiasters: 2000,
    maxActiveOrders: 1,
  });
  await api('POST', '/api/v1/branches', ownerToken, {
    id: 'br_b',
    nameAr: 'قدورة — فرع ب',
    addressAr: 'المنطقة الثانية',
    lat: 30.0911,
    lng: 31.3282,
    zones: ['المنطقة الثانية'],
    deliveryFeePiasters: 2000,
    maxActiveOrders: 25,
  });

  await api('POST', '/api/v1/admin/staff', ownerToken, {
    name: 'موظف فرع ب',
    phone: '01022220000',
    password: 'BranchBPassword1',
    role: 'branch_staff',
    branchId: 'br_b',
  });
  const branchBToken = String(
    (
      await api('POST', '/api/v1/auth/login', undefined, {
        phone: '01022220000',
        password: 'BranchBPassword1',
      })
    ).json.token,
  );

  const exclusiveItem = String(
    (
      await api('POST', '/api/v1/admin/menu-items', ownerToken, {
        categoryId: 'pizza',
        nameAr: 'بيتزا قدورة الخاصة',
        descriptionAr: 'بيتزا مخبوزة طازجة',
        basePricePiasters: 14500,
        branchOnlyId: 'br_a',
      })
    ).json.itemId,
  );

  const sharedItem = String(
    (
      await api('POST', '/api/v1/admin/menu-items', ownerToken, {
        categoryId: 'crepe',
        nameAr: 'كريب قدورة',
        descriptionAr: 'كريب مقرمش ساخن',
        basePricePiasters: 9500,
      })
    ).json.itemId,
  );

  const custToken = String(
    (
      await api('POST', '/api/v1/auth/register', undefined, {
        name: 'عميل التجربة',
        phone: '01133334444',
        password: 'CustPassword1',
        role: 'customer',
      })
    ).json.token,
  );

  // Order #1 fills Branch A's maxActiveOrders (1/1)
  const ord1 = await api('POST', '/api/v1/orders', custToken, {
    idempotencyKey: 'qadora-peak-1',
    lat: 30.0626,
    lng: 31.3357,
    label: 'البيت',
    area: 'المنطقة الأولى',
    street: 'شارع 10 عمارة 2',
    items: [{ itemId: exclusiveItem, qty: 1, selectedOptions: [] }],
  });
  assert.equal(ord1.status, 201);
  assert.equal((ord1.json.order as Record<string, unknown>).branch_id, 'br_a');

  // Order #2 from same GPS automatically overflows to Branch B because Branch A is at max capacity (1/1)
  const ord2 = await api('POST', '/api/v1/orders', custToken, {
    idempotencyKey: 'qadora-peak-2',
    lat: 30.0626,
    lng: 31.3357,
    label: 'البيت',
    area: 'المنطقة الأولى',
    street: 'شارع 10 عمارة 2',
    items: [{ itemId: sharedItem, qty: 2, selectedOptions: [] }],
  });
  assert.equal(ord2.status, 201);
  const ord2Obj = ord2.json.order as Record<string, unknown>;
  assert.equal(ord2Obj.branch_id, 'br_b');
  assert.match(String(ord2Obj.routing_reason), /للحد الأقصى للطلبات النشطة/);

  // Branch B accepts and marks Order #2 ready
  const ord2Id = String(ord2Obj.id);
  await api('POST', `/api/v1/orders/${ord2Id}/accept`, branchBToken);
  await api('POST', `/api/v1/orders/${ord2Id}/ready`, branchBToken);

  // Two online couriers race to pick up Order #2 -> first succeeds (200), second fails cleanly (409)!
  // Courier accounts now require the branch registration code (rotates
  // after each use, so it is refetched before the second registration).
  const code1 = String(
    (await api('GET', '/api/v1/admin/courier-registration-code?branchId=br_b', ownerToken)).json
      .code,
  );
  const c1Token = String(
    (
      await api('POST', '/api/v1/auth/register', undefined, {
        name: 'كابتن أول',
        phone: '01211112222',
        branchId: 'br_b',
        courierRegistrationCode: code1,
        password: 'CourierPassword1',
        role: 'courier',
      })
    ).json.token,
  );
  const code2 = String(
    (await api('GET', '/api/v1/admin/courier-registration-code?branchId=br_b', ownerToken)).json
      .code,
  );
  assert.notEqual(code2, code1, 'code must rotate immediately after use');
  const c2Token = String(
    (
      await api('POST', '/api/v1/auth/register', undefined, {
        name: 'كابتن ثانٍ',
        phone: '01511112222',
        branchId: 'br_b',
        courierRegistrationCode: code2,
        password: 'CourierPassword2',
        role: 'courier',
      })
    ).json.token,
  );

  const pickA = await api('POST', `/api/v1/courier/orders/${ord2Id}/pickup`, c1Token);
  const pickB = await api('POST', `/api/v1/courier/orders/${ord2Id}/pickup`, c2Token);
  assert.equal(pickA.status, 200);
  assert.equal(pickB.status, 409);
});
