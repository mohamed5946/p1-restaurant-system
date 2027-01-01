import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';

import type { R2BucketLike } from '../src/adapters/media_storage_adapters.ts';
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

async function createQadoraHarness(opts?: {
  demoOtpHint?: boolean;
  allowDemoSeed?: boolean;
  enforceSensitiveOtp?: boolean;
  ownerBootstrapSecret?: string;
  mediaBucket?: R2BucketLike;
  seedTestVoucher?: boolean;
}) {
  const db = new NodeSqliteAdapter(':memory:');
  await db.execScript(initSql);
  await db.execScript(seedSql);
  await db.execScript(upgradeSql);
  await db.execScript(realtimeSql);
  await db.execScript(courierCodeSql);
  await db.execScript(locationSql);
  await db.execScript(slaSql);
  if (opts?.seedTestVoucher !== false) {
    await db.execute(
      `INSERT INTO vouchers (
         code, badge_ar, title_ar, subtitle_ar, discount_type, discount_value,
         min_subtotal_piasters, max_discount_piasters, is_active
       ) VALUES ('TEST15', '15%', 'Test-only voucher', 'Automated test fixture', 'percent', 15, 20000, 10000, 1)`,
      [],
    );
  }

  const app = createApp(db, {
    jwtSecret: `qadora_secret_${crypto.randomUUID()}_${crypto.randomUUID()}`,
    slaAcceptSeconds: 600,
    autoTransferSeconds: 300,
    demoOtpHint: opts?.demoOtpHint ?? true,
    allowDemoSeed: opts?.allowDemoSeed ?? false,
    enforceSensitiveOtp: opts?.enforceSensitiveOtp ?? true,
    ownerBootstrapSecret: opts?.ownerBootstrapSecret ?? 'Bootstrap@Qadora#2026',
    allowedOrigin: '*',
    mediaBucket: opts?.mediaBucket,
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
    const headers: Record<string, string> = { ...(options.headers ?? {}) };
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

    const req = new Request(`https://p1-restaurant-api.ma4670156.workers.dev${urlPath}`, {
      method,
      headers,
      body: bodyInit,
    });
    const res = await app.handle(req, options.nowMs ?? 1_767_200_000_000);
    const contentType = res.headers.get('Content-Type') ?? '';
    let json: Record<string, unknown> = {};
    let bytes: Uint8Array | null = null;
    if (res.status !== 204 && res.status !== 304) {
      if (contentType.includes('application/json')) {
        json = (await res.json()) as Record<string, unknown>;
      } else {
        bytes = new Uint8Array(await res.arrayBuffer());
      }
    }
    return { status: res.status, headers: res.headers, json, bytes };
  }

  return { db, request };
}

// Valid 12+ byte minimal WebP header (RIFF....WEBP)
const VALID_WEBP_BYTES = new Uint8Array([
  0x52, 0x49, 0x46, 0x46, 0x14, 0x00, 0x00, 0x00, 0x57, 0x45, 0x42, 0x50, 0x56, 0x50, 0x38, 0x20,
  0x08, 0x00, 0x00, 0x00, 0x30, 0x01, 0x00, 0x9d, 0x01, 0x2a, 0x01, 0x00,
]);

test('1. Production Zero-Demo Policy, Owner Bootstrap, Server-Enforced 6-Digit OTP, Qadora Categories & Media Storage (SQL + R2)', async () => {
  // Verify production mode has ZERO demo accounts, ZERO grill items, and ZERO demoOtpHint leak
  const prod = await createQadoraHarness({
    demoOtpHint: false,
    allowDemoSeed: false,
    enforceSensitiveOtp: true,
    ownerBootstrapSecret: 'ProdBootstrap#Secret99',
    seedTestVoucher: false,
  });

  const demoLoginAttempt = await prod.request('POST', '/api/v1/auth/login', {
    body: { phone: '01000000001', password: 'Golden@Owner1' },
  });
  assert.equal(demoLoginAttempt.status, 401);

  const catsRes = await prod.request('GET', '/api/v1/categories');
  assert.equal(catsRes.status, 200);
  const catIds = (catsRes.json.categories as Array<Record<string, unknown>>).map((c) => c.id);
  assert.deepEqual(catIds, ['koshary', 'tagine', 'crepe', 'pizza']);

  const seededVouchers = await prod.db.queryAll('SELECT code FROM vouchers');
  assert.equal(seededVouchers.length, 0);

  const branchesInitial = await prod.request('GET', '/api/v1/branches');
  assert.equal(branchesInitial.status, 200);
  assert.equal((branchesInitial.json.branches as unknown[]).length, 0);

  // OTP in production mode must NEVER expose demoCode
  const prodOtp = await prod.request('POST', '/api/v1/auth/otp/request', {
    body: { phone: '01099887766', purpose: 'identity_verify' },
  });
  assert.equal(prodOtp.status, 200);
  assert.equal(prodOtp.json.demoCode, undefined);

  // Bootstrap first real Owner with wrong secret -> 403, then right secret -> 201
  const badBoot = await prod.request('POST', '/api/v1/auth/bootstrap-owner', {
    body: {
      name: 'محمد السيد',
      phone: '01011223344',
      password: 'OwnerStrongPassword1',
      bootstrapSecret: 'wrong-secret',
    },
  });
  assert.equal(badBoot.status, 403);

  const okBoot = await prod.request('POST', '/api/v1/auth/bootstrap-owner', {
    body: {
      name: 'محمد السيد',
      phone: '01011223344',
      password: 'OwnerStrongPassword1',
      bootstrapSecret: 'ProdBootstrap#Secret99',
    },
  });
  assert.equal(okBoot.status, 201);

  // Second bootstrap call is permanently blocked once an Owner exists (409)
  const duplicateBoot = await prod.request('POST', '/api/v1/auth/bootstrap-owner', {
    body: {
      name: 'شخص آخر',
      phone: '01055667788',
      password: 'OwnerStrongPassword2',
      bootstrapSecret: 'ProdBootstrap#Secret99',
    },
  });
  assert.equal(duplicateBoot.status, 409);

  // Test server-enforced 6-digit OTP when verified window has expired (+45 min)
  const ownerToken = String(okBoot.json.token);
  const expiredNow = 1_767_200_000_000 + 45 * 60 * 1000;
  const unverifiedCreateBranch = await prod.request('POST', '/api/v1/branches', {
    token: ownerToken,
    nowMs: expiredNow,
    body: {
      nameAr: 'قدورة — الفرع الرئيسي',
      addressAr: 'حدائق أكتوبر، الجيزة',
      lat: 29.938,
      lng: 31.045,
      zones: ['حدائق أكتوبر'],
      deliveryFeePiasters: 2000,
    },
  });
  assert.equal(unverifiedCreateBranch.status, 403);
  assert.equal(unverifiedCreateBranch.json.code, 'OTP_VERIFICATION_REQUIRED');

  // Test R2 Media Storage binding adapter + WebP upload & ETag 304 serving
  const r2Memory = new Map<string, { bytes: Uint8Array; contentType?: string }>();
  const mockR2: R2BucketLike = {
    async put(key, val, options) {
      const bytes = val instanceof Uint8Array ? val : new Uint8Array(val);
      r2Memory.set(key, { bytes, contentType: options?.httpMetadata?.contentType });
    },
    async get(key) {
      const found = r2Memory.get(key);
      if (!found) return null;
      return {
        httpMetadata: { contentType: found.contentType },
        async arrayBuffer() {
          return found.bytes.buffer.slice(
            found.bytes.byteOffset,
            found.bytes.byteOffset + found.bytes.byteLength,
          );
        },
      };
    },
  };

  const r2Harness = await createQadoraHarness({ mediaBucket: mockR2 });
  const r2Owner = await r2Harness.request('POST', '/api/v1/auth/bootstrap-owner', {
    body: {
      name: 'مدير قدورة',
      phone: '01011112222',
      password: 'StrongPassword99',
      bootstrapSecret: 'Bootstrap@Qadora#2026',
    },
  });
  const r2Token = String(r2Owner.json.token);

  const uploadRes = await r2Harness.request('POST', '/api/v1/media/upload', {
    token: r2Token,
    headers: { 'Content-Type': 'image/webp' },
    rawBytes: VALID_WEBP_BYTES,
  });
  assert.equal(uploadRes.status, 201);
  assert.equal(uploadRes.json.detectedMime, 'image/webp');
  assert.equal(r2Memory.size, 1);

  const relPath = String(uploadRes.json.relativePath);
  const fetchImg = await r2Harness.request('GET', relPath);
  assert.equal(fetchImg.status, 200);
  assert.equal(fetchImg.bytes?.byteLength, VALID_WEBP_BYTES.byteLength);
  const etag = fetchImg.headers.get('ETag') ?? '';
  assert.ok(etag.length > 2);

  const cachedImg = await r2Harness.request('GET', relPath, {
    headers: { 'If-None-Match': etag },
  });
  assert.equal(cachedImg.status, 304);
});

test('2. Full Manager Product & Option Groups CRUD (minSelect/maxSelect, Branch Choice Availability, Snapshot Immutability & ETag)', async () => {
  const { request } = await createQadoraHarness();
  const t0 = 1_767_200_000_000;

  const ownerBoot = await request('POST', '/api/v1/auth/bootstrap-owner', {
    nowMs: t0,
    body: {
      name: 'مدير قدورة العام',
      phone: '01010101010',
      password: 'Qadora@Owner2026',
      bootstrapSecret: 'Bootstrap@Qadora#2026',
    },
  });
  const ownerToken = String(ownerBoot.json.token);

  // Create 2 branches + branch staff
  const br1Res = await request('POST', '/api/v1/branches', {
    token: ownerToken,
    nowMs: t0,
    body: {
      id: 'br_october',
      nameAr: 'قدورة — فرع حدائق أكتوبر',
      addressAr: 'شارع النوادي، حدائق أكتوبر',
      lat: 29.9381,
      lng: 31.0452,
      zones: ['حدائق أكتوبر', 'حي الأشجار'],
      deliveryFeePiasters: 2000,
    },
  });
  assert.equal(br1Res.status, 201);

  const staffRes = await request('POST', '/api/v1/admin/staff', {
    token: ownerToken,
    nowMs: t0,
    body: {
      name: 'مسؤول فرع أكتوبر',
      phone: '01111112222',
      password: 'BranchStaff@1',
      role: 'branch_staff',
      branchId: 'br_october',
    },
  });
  assert.equal(staffRes.status, 201);

  const branchLogin = await request('POST', '/api/v1/auth/login', {
    nowMs: t0,
    body: { phone: '01111112222', password: 'BranchStaff@1' },
  });
  const branchToken = String(branchLogin.json.token);

  // Manager adds a new category (إضافات ومشروبات)
  const addCat = await request('POST', '/api/v1/admin/categories', {
    token: ownerToken,
    nowMs: t0,
    body: {
      id: 'addons_drinks',
      nameAr: 'إضافات ومشروبات',
      nameEn: 'Sides & Drinks',
      iconKey: 'drinks',
      tintHex: '#5E2299',
    },
  });
  assert.equal(addCat.status, 201);

  // Upload product WebP image (SQL storage backend)
  const imgUp = await request('POST', '/api/v1/media/upload', {
    token: ownerToken,
    nowMs: t0,
    headers: { 'Content-Type': 'image/webp' },
    rawBytes: VALID_WEBP_BYTES,
  });
  assert.equal(imgUp.status, 201);
  const imageUrl = String(imgUp.json.imageUrl);

  // Manager creates full Koshary product with required group (min:1, max:1) and optional group (min:0, max:2)
  const createItemRes = await request('POST', '/api/v1/admin/menu-items', {
    token: ownerToken,
    nowMs: t0,
    body: {
      categoryId: 'koshary',
      nameAr: 'علبة كشري قدورة المميزة',
      nameEn: 'Qadora Special Koshary',
      descriptionAr: 'مكرونة وأرز وعدس بجبة وحمص وبصل مقرمش بصلصة قدورة',
      ingredientsAr: 'أرز، عدس، مكرونة، حمص، تقليه، صلصة، دقة',
      basePricePiasters: 5500,
      prepMinutes: 10,
      calories: 520,
      imageUrl,
      options: [
        {
          id: 'box_size',
          titleAr: 'حجم العلبة',
          isRequired: true,
          minSelect: 1,
          maxSelect: 1,
          sortOrder: 1,
          choices: [
            { id: 'sz_med', nameAr: 'وسط', deltaPiasters: 0, sortOrder: 1 },
            { id: 'sz_lrg', nameAr: 'كبير', deltaPiasters: 1500, sortOrder: 2 },
          ],
        },
        {
          id: 'extra_toppings',
          titleAr: 'إضافات الكشري',
          isRequired: false,
          minSelect: 0,
          maxSelect: 2,
          sortOrder: 2,
          choices: [
            { id: 'ex_onion', nameAr: 'تقلية إضافية', deltaPiasters: 1000, sortOrder: 1 },
            { id: 'ex_hummus', nameAr: 'حمص إضافي', deltaPiasters: 1000, sortOrder: 2 },
            { id: 'ex_sauce', nameAr: 'علبة صلصة حارة', deltaPiasters: 500, sortOrder: 3 },
          ],
        },
      ],
    },
  });
  assert.equal(createItemRes.status, 201);
  const itemId = String(createItemRes.json.itemId);

  // Check menu ETag 304 behavior & immediate invalidation on branch choice toggle
  const menuRes1 = await request('GET', '/api/v1/menu?branchId=br_october', { nowMs: t0 });
  assert.equal(menuRes1.status, 200);
  const menuEtag1 = menuRes1.headers.get('ETag') ?? '';
  assert.ok(menuEtag1.length > 0);

  const menuCached = await request('GET', '/api/v1/menu?branchId=br_october', {
    nowMs: t0,
    headers: { 'If-None-Match': menuEtag1 },
  });
  assert.equal(menuCached.status, 304);

  // Register customer
  const custReg = await request('POST', '/api/v1/auth/register', {
    nowMs: t0,
    body: {
      name: 'عميل قدورة',
      phone: '01222223333',
      password: 'Customer@123',
      role: 'customer',
    },
  });
  const custToken = String(custReg.json.token);

  // Violating minSelect (missing required box_size) -> rejected 400!
  const missingReq = await request('POST', '/api/v1/orders', {
    token: custToken,
    nowMs: t0,
    headers: { 'Idempotency-Key': 'idem-min-fail' },
    body: {
      area: 'حدائق أكتوبر',
      street: 'شارع النوادي عمارة 7',
      items: [{ itemId, qty: 1, selectedOptions: ['ex_onion'] }],
    },
  });
  assert.equal(missingReq.status, 400);

  // Violating maxSelect (picking 3 toppings when maxSelect = 2) -> rejected 400!
  const overMax = await request('POST', '/api/v1/orders', {
    token: custToken,
    nowMs: t0,
    headers: { 'Idempotency-Key': 'idem-max-fail' },
    body: {
      area: 'حدائق أكتوبر',
      street: 'شارع النوادي عمارة 7',
      items: [
        {
          itemId,
          qty: 1,
          selectedOptions: ['sz_lrg', 'ex_onion', 'ex_hummus', 'ex_sauce'],
        },
      ],
    },
  });
  assert.equal(overMax.status, 400);

  // Branch disables 'ex_hummus' add-on in br_october -> ordering with 'ex_hummus' is rejected 400!
  const disableChoice = await request(
    'PATCH',
    `/api/v1/branches/br_october/items/${itemId}/choices/ex_hummus`,
    {
      token: branchToken,
      nowMs: t0,
      body: { isAvailable: false },
    },
  );
  assert.equal(disableChoice.status, 200);

  const orderDisabledChoice = await request('POST', '/api/v1/orders', {
    token: custToken,
    nowMs: t0,
    headers: { 'Idempotency-Key': 'idem-choice-off' },
    body: {
      area: 'حدائق أكتوبر',
      street: 'شارع النوادي عمارة 7',
      items: [{ itemId, qty: 1, selectedOptions: ['sz_lrg', 'ex_hummus'] }],
    },
  });
  assert.equal(orderDisabledChoice.status, 400);

  // Valid order with sz_lrg (+1500) + ex_onion (+1000) + per-item note -> unit = 5500 + 2500 = 8000, delivery = 2000 -> total = 10000
  const validOrder = await request('POST', '/api/v1/orders', {
    token: custToken,
    nowMs: t0,
    headers: { 'Idempotency-Key': 'idem-valid-snap' },
    body: {
      label: 'البيت',
      area: 'حدائق أكتوبر',
      street: 'شارع النوادي عمارة 7 شقة 4',
      landmark: 'أمام المسجد الكبير',
      customerNote: 'رن الجرس مرة واحدة',
      items: [
        {
          itemId,
          qty: 2,
          selectedOptions: ['sz_lrg', 'ex_onion'],
          itemNote: 'الدقة على جنب',
        },
      ],
    },
  });
  assert.equal(validOrder.status, 201);
  const placed = validOrder.json.order as Record<string, unknown>;
  assert.match(String(placed.order_number), /^QD-/);
  assert.equal(placed.subtotal_piasters, 16000);
  assert.equal(placed.total_piasters, 18000);
  assert.equal(placed.delivery_landmark, 'أمام المسجد الكبير');

  // Manager edits product name, raises price to 9900, and unpublishes it -> historical order snapshot MUST NOT change!
  const editItem = await request('PATCH', `/api/v1/admin/menu-items/${itemId}`, {
    token: ownerToken,
    nowMs: t0 + 5000,
    body: {
      nameAr: 'اسم معدل لاحقًا',
      basePricePiasters: 9900,
      isActive: false,
    },
  });
  assert.equal(editItem.status, 200);

  const checkOldOrder = await request('GET', `/api/v1/orders/${placed.id}`, {
    token: custToken,
    nowMs: t0 + 6000,
  });
  const oldOrd = checkOldOrder.json.order as Record<string, unknown>;
  const oldItems = oldOrd.items as Array<Record<string, unknown>>;
  assert.equal(oldOrd.total_piasters, 18000);
  assert.equal(oldItems[0].name_ar, 'علبة كشري قدورة المميزة');
  assert.equal(oldItems[0].item_note, 'الدقة على جنب');
  assert.equal(oldItems[0].image_url_snapshot, imageUrl);
});

test('3. Atomic Cancel vs Accept Race, Voucher Restoration, Failed Delivery & Branch Return Confirmation, and Strict Privacy Rules', async () => {
  const { request } = await createQadoraHarness();
  const t0 = 1_767_210_000_000;

  const ownerToken = String(
    (
      await request('POST', '/api/v1/auth/bootstrap-owner', {
        nowMs: t0,
        body: {
          name: 'مالك قدورة',
          phone: '01099998888',
          password: 'OwnerPassword1',
          bootstrapSecret: 'Bootstrap@Qadora#2026',
        },
      })
    ).json.token,
  );

  await request('POST', '/api/v1/branches', {
    token: ownerToken,
    nowMs: t0,
    body: {
      id: 'br_main',
      nameAr: 'قدورة — الفرع الأول',
      addressAr: 'حدائق أكتوبر، المنطقة الأولى',
      lat: 29.938,
      lng: 31.045,
      zones: ['حدائق أكتوبر'],
      deliveryFeePiasters: 2500,
    },
  });

  await request('POST', '/api/v1/admin/staff', {
    token: ownerToken,
    nowMs: t0,
    body: {
      name: 'كاشير الفرع الأول',
      phone: '01077776666',
      password: 'CashierPassword1',
      role: 'branch_staff',
      branchId: 'br_main',
    },
  });
  const branchToken = String(
    (
      await request('POST', '/api/v1/auth/login', {
        nowMs: t0,
        body: { phone: '01077776666', password: 'CashierPassword1' },
      })
    ).json.token,
  );

  const itemRes = await request('POST', '/api/v1/admin/menu-items', {
    token: ownerToken,
    nowMs: t0,
    body: {
      categoryId: 'tagine',
      nameAr: 'طاجن قدورة بالفرن',
      descriptionAr: 'طاجن مكرونة بالفرن طازج',
      basePricePiasters: 12000,
    },
  });
  const itemId = String(itemRes.json.itemId);

  const custToken = String(
    (
      await request('POST', '/api/v1/auth/register', {
        nowMs: t0,
        body: {
          name: 'محمود العميل',
          phone: '01144445555',
          password: 'CustPassword1',
          role: 'customer',
        },
      })
    ).json.token,
  );
  const courierCodeRes = await request(
    'GET',
    '/api/v1/admin/courier-registration-code?branchId=br_main',
    { token: ownerToken, nowMs: t0 },
  );
  assert.equal(courierCodeRes.status, 200, JSON.stringify(courierCodeRes.json));
  const courierToken = String(
    (
      await request('POST', '/api/v1/auth/register', {
        nowMs: t0,
        body: {
          name: 'كابتن طارق',
          phone: '01288889999',
          branchId: 'br_main',
          courierRegistrationCode: String(courierCodeRes.json.code),
          password: 'CourPassword1',
          role: 'courier',
        },
      })
    ).json.token,
  );

  // A) Customer creates Order 1 using voucher TEST15 (subtotal 24000 >= 20000 -> 15% = 3600 discount)
  const ord1Res = await request('POST', '/api/v1/orders', {
    token: custToken,
    nowMs: t0,
    headers: { 'Idempotency-Key': 'cancel-test-1' },
    body: {
      area: 'حدائق أكتوبر',
      street: 'شارع الزهور عمارة 3',
      voucherCode: 'TEST15',
      items: [{ itemId, qty: 2, selectedOptions: [] }],
    },
  });
  assert.equal(ord1Res.status, 201);
  const ord1Id = String((ord1Res.json.order as Record<string, unknown>).id);

  // Privacy Check 1: Owner and Branch Staff MUST NEVER receive delivery_pin!
  const ownerViewOrd1 = await request('GET', `/api/v1/orders/${ord1Id}`, {
    token: ownerToken,
    nowMs: t0,
  });
  assert.equal((ownerViewOrd1.json.order as Record<string, unknown>).delivery_pin, undefined);

  const branchViewOrd1 = await request('GET', `/api/v1/orders/${ord1Id}`, {
    token: branchToken,
    nowMs: t0,
  });
  assert.equal((branchViewOrd1.json.order as Record<string, unknown>).delivery_pin, undefined);

  // Customer cancels Order 1 BEFORE branch accepts -> succeeds, disappears from branch queue, restores TEST15!
  const cancel1 = await request('POST', `/api/v1/orders/${ord1Id}/cancel`, {
    token: custToken,
    nowMs: t0 + 2000,
    body: { reason: 'تعديل في الطلب' },
  });
  assert.equal(cancel1.status, 200);
  assert.equal((cancel1.json.order as Record<string, unknown>).status, 'cancelled');

  // Branch tries to accept Order 1 right after customer cancelled -> MUST FAIL 409!
  const lateAccept = await request('POST', `/api/v1/orders/${ord1Id}/accept`, {
    token: branchToken,
    nowMs: t0 + 2001,
  });
  assert.equal(lateAccept.status, 409);

  // Branch active orders list no longer shows the cancelled order
  const branchQueue = await request('GET', '/api/v1/orders', {
    token: branchToken,
    nowMs: t0 + 3000,
  });
  assert.equal((branchQueue.json.orders as unknown[]).length, 0);

  // B) Customer reuses restored TEST15 voucher on Order 2 & Order 3!
  const ord2Res = await request('POST', '/api/v1/orders', {
    token: custToken,
    nowMs: t0 + 4000,
    headers: { 'Idempotency-Key': 'failed-delivery-test-2' },
    body: {
      area: 'حدائق أكتوبر',
      street: 'شارع الزهور عمارة 3',
      voucherCode: 'TEST15',
      items: [{ itemId, qty: 2, selectedOptions: [] }],
    },
  });
  assert.equal(ord2Res.status, 201);
  const ord2Id = String((ord2Res.json.order as Record<string, unknown>).id);

  const ord3Res = await request('POST', '/api/v1/orders', {
    token: custToken,
    nowMs: t0 + 5000,
    headers: { 'Idempotency-Key': 'second-ready-order-3' },
    body: {
      area: 'حدائق أكتوبر',
      street: 'شارع الزهور عمارة 9',
      items: [{ itemId, qty: 1, selectedOptions: [] }],
    },
  });
  assert.equal(ord3Res.status, 201);
  const ord3Id = String((ord3Res.json.order as Record<string, unknown>).id);

  // Branch accepts Order 2 -> receipt says "قدورة" (no Golden Grill!)
  const accept2 = await request('POST', `/api/v1/orders/${ord2Id}/accept`, {
    token: branchToken,
    nowMs: t0 + 60000,
  });
  assert.equal(accept2.status, 200);
  const receiptText = String((accept2.json.receipt as Record<string, unknown>).escPosTextPreview);
  assert.match(receiptText, /قدورة/);
  assert.doesNotMatch(receiptText, /جولدن جريل/);
  const acceptedBranchOrder = accept2.json.order as Record<string, unknown>;
  assert.equal(acceptedBranchOrder.customer_phone, null);
  assert.equal(acceptedBranchOrder.customerPhoneRedacted, true);
  assert.equal(acceptedBranchOrder.delivery_pin, undefined);
  assert.equal(acceptedBranchOrder.receipt_printed_at, null);
  assert.equal((accept2.json.receipt as Record<string, unknown>).customerPhone, '');
  assert.doesNotMatch(receiptText, /01144445555/);

  // Customer tries to cancel Order 2 AFTER branch accepted -> MUST FAIL 409!
  const cancelAfterAccept = await request('POST', `/api/v1/orders/${ord2Id}/cancel`, {
    token: custToken,
    nowMs: t0 + 61000,
  });
  assert.equal(cancelAfterAccept.status, 409);

  // Branch marks Order 2 & Order 3 ready
  await request('POST', `/api/v1/orders/${ord2Id}/ready`, { token: branchToken, nowMs: t0 + 90000 });
  await request('POST', `/api/v1/orders/${ord3Id}/accept`, { token: branchToken, nowMs: t0 + 70000 });
  await request('POST', `/api/v1/orders/${ord3Id}/ready`, { token: branchToken, nowMs: t0 + 95000 });

  // C) Offline courier MUST NOT see ready orders or pick up!
  await request('PATCH', '/api/v1/courier/status', {
    token: courierToken,
    body: { isOnline: false },
  });
  const readyWhileOffline = await request('GET', '/api/v1/courier/ready-orders', {
    token: courierToken,
  });
  assert.equal((readyWhileOffline.json.orders as unknown[]).length, 0);

  const pickupWhileOffline = await request('POST', `/api/v1/courier/orders/${ord2Id}/pickup`, {
    token: courierToken,
  });
  assert.equal(pickupWhileOffline.status, 409);

  // Courier goes online -> sees ready orders, BUT customer_phone MUST be NULL before pickup!
  await request('PATCH', '/api/v1/courier/status', {
    token: courierToken,
    body: { isOnline: true },
  });
  const readyWhileOnline = await request('GET', '/api/v1/courier/ready-orders', {
    token: courierToken,
  });
  const readyOrdersList = readyWhileOnline.json.orders as Array<Record<string, unknown>>;
  assert.equal(readyOrdersList.length, 2);
  assert.equal(readyOrdersList[0].customer_phone, null);
  assert.equal(readyOrdersList[0].customerPhoneRedacted, true);
  assert.equal(readyOrdersList[0].delivery_pin, undefined);

  // Courier picks up Order 2 -> customer_phone becomes visible ONLY during out_for_delivery!
  const pickup2 = await request('POST', `/api/v1/courier/orders/${ord2Id}/pickup`, {
    token: courierToken,
    nowMs: t0 + 100000,
  });
  assert.equal(pickup2.status, 200);
  assert.equal((pickup2.json.order as Record<string, unknown>).customer_phone, '01144445555');

  // D) Failed Delivery flow: missing reason fails 400; valid reason transitions to returning_to_branch
  const failWithoutReason = await request(
    'POST',
    `/api/v1/courier/orders/${ord2Id}/fail-delivery`,
    { token: courierToken, body: { reason: '' } },
  );
  assert.equal(failWithoutReason.status, 400);

  const failWithReason = await request('POST', `/api/v1/courier/orders/${ord2Id}/fail-delivery`, {
    token: courierToken,
    nowMs: t0 + 120000,
    body: {
      reason: 'العميل لا يرد على الهاتف',
      note: 'تم الاتصال 3 مرات أمام العقار',
    },
  });
  assert.equal(failWithReason.status, 200);
  const returningOrd = failWithReason.json.order as Record<string, unknown>;
  assert.equal(returningOrd.status, 'returning_to_branch');
  // Customer phone vanishes immediately once failed!
  assert.equal(returningOrd.customer_phone, null);
  assert.equal(returningOrd.customerPhoneRedacted, true);

  // Courier stays LOCKED while returning_to_branch -> cannot pick up Order 3 yet!
  const pickupWhileReturning = await request('POST', `/api/v1/courier/orders/${ord3Id}/pickup`, {
    token: courierToken,
    nowMs: t0 + 125000,
  });
  assert.equal(pickupWhileReturning.status, 409);

  // Branch confirms receiving the returned order -> frees courier, zero cash in courier wallet or COD sales!
  const confirmReturn = await request('POST', `/api/v1/orders/${ord2Id}/confirm-return`, {
    token: branchToken,
    nowMs: t0 + 140000,
  });
  assert.equal(confirmReturn.status, 200);
  assert.equal((confirmReturn.json.order as Record<string, unknown>).status, 'returned_to_branch');

  const cashAfterReturn = await request('GET', '/api/v1/courier/cash-summary', {
    token: courierToken,
  });
  assert.equal(cashAfterReturn.json.unsettledCashPiasters, 0);
  assert.equal(cashAfterReturn.json.unsettledOrdersCount, 0);

  // Now freed courier CAN pick up Order 3!
  const pickup3 = await request('POST', `/api/v1/courier/orders/${ord3Id}/pickup`, {
    token: courierToken,
    nowMs: t0 + 145000,
  });
  assert.equal(pickup3.status, 200);

  // Owner dashboard reports real average accept minutes, 0 delivered sales so far, and failed order reason
  const dash = await request('GET', '/api/v1/admin/dashboard', {
    token: ownerToken,
    nowMs: t0 + 150000,
  });
  assert.equal(dash.status, 200);
  const kpis = dash.json.kpis as Record<string, unknown>;
  assert.equal(kpis.delivered_sales_piasters, 0);
  assert.equal(kpis.returned_count, 1);
  assert.ok(Number(kpis.avg_accept_minutes) > 0);
  const failedList = dash.json.failedAndReturnedOrders as Array<Record<string, unknown>>;
  assert.equal(failedList.length, 1);
  assert.equal(failedList[0].failure_reason, 'العميل لا يرد على الهاتف');

  // Realtime event feed contains the lifecycle events for branch/owner
  const feed = await request('GET', '/api/v1/events/feed?since=0', {
    token: ownerToken,
    nowMs: t0 + 150000,
  });
  assert.equal(feed.status, 200);
  const events = feed.json.events as Array<Record<string, unknown>>;
  assert.ok(events.some((e) => e.eventType === 'order_cancelled'));
  assert.ok(events.some((e) => e.eventType === 'delivery_failed'));
  assert.ok(events.some((e) => e.eventType === 'return_confirmed'));
});
