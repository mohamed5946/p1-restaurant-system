import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';

import { NodeSqliteAdapter } from '../src/adapters/node_sqlite_adapter.ts';
import { createApp, type AppConfig } from '../src/app.ts';
import { clearFcmTokenCache, FcmService } from '../src/services/fcm_service.ts';
import {
  isEventVisibleToViewer,
  PushEventService,
  type StoredRealtimeEvent,
} from '../src/services/push_event_service.ts';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const readMigration = (name: string) =>
  fs.readFileSync(path.join(__dirname, '../migrations', name), 'utf8');

const NOW = 1_767_300_000_000;

async function harness(overrides: Partial<AppConfig> = {}) {
  const db = new NodeSqliteAdapter(':memory:');
  await db.execScript(readMigration('0001_init.sql'));
  await db.execScript(readMigration('0002_seed.sql'));
  await db.execScript(readMigration('0003_qadora_production_upgrade.sql'));
  await db.execScript(readMigration('0004_qadora_realtime_security_perf.sql'));
  await db.execScript(readMigration('0005_courier_registration_codes.sql'));
  await db.execScript(readMigration('0006_location_geofence.sql'));
  await db.execScript(readMigration('0007_sla_realtime_events.sql'));

  const app = createApp(db, {
    jwtSecret: `qadora_update_secret_${crypto.randomUUID()}_${crypto.randomUUID()}`,
    slaAcceptSeconds: 600,
    autoTransferSeconds: 300,
    demoOtpHint: false,
    allowDemoSeed: false,
    enforceSensitiveOtp: false,
    ownerBootstrapSecret: 'UpdateBootstrap#2026',
    environment: 'production',
    allowedOrigins: ['https://admin.qadora.example'],
    ...overrides,
  });

  async function request(
    method: string,
    urlPath: string,
    options: {
      token?: string;
      body?: unknown;
      headers?: Record<string, string>;
      nowMs?: number;
    } = {},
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
    const contentType = res.headers.get('Content-Type') ?? '';
    const json =
      res.status !== 204 && res.status !== 304 && contentType.includes('application/json')
        ? ((await res.json()) as Record<string, unknown>)
        : {};
    return { status: res.status, headers: res.headers, json };
  }

  async function bootstrapOwner(phone = '01011223344') {
    const res = await request('POST', '/api/v1/auth/bootstrap-owner', {
      body: {
        name: 'مالك قدورة',
        phone,
        password: 'OwnerPass#2026',
        bootstrapSecret: 'UpdateBootstrap#2026',
      },
    });
    assert.equal(res.status, 201, JSON.stringify(res.json));
    return { token: String(res.json.token), user: res.json.user as Record<string, unknown> };
  }

  return { db, app, request, bootstrapOwner };
}

test('CORS: no wildcard in production, allowlist echo only, native no-Origin unaffected', async () => {
  const { request } = await harness();

  const native = await request('GET', '/api/v1/categories');
  assert.equal(native.status, 200);
  assert.equal(native.headers.get('Access-Control-Allow-Origin'), null);

  const allowed = await request('GET', '/api/v1/categories', {
    headers: { Origin: 'https://admin.qadora.example' },
  });
  assert.equal(allowed.headers.get('Access-Control-Allow-Origin'), 'https://admin.qadora.example');

  const evil = await request('GET', '/api/v1/categories', {
    headers: { Origin: 'https://evil.example' },
  });
  assert.equal(evil.headers.get('Access-Control-Allow-Origin'), null);

  const evilPreflight = await request('OPTIONS', '/api/v1/categories', {
    headers: { Origin: 'https://evil.example' },
  });
  assert.equal(evilPreflight.status, 403);

  const wildcardProd = await harness({ allowedOrigins: ['*'] });
  const res = await wildcardProd.request('GET', '/api/v1/categories', {
    headers: { Origin: 'https://anything.example' },
  });
  assert.equal(res.headers.get('Access-Control-Allow-Origin'), null, "'*' must be ignored in production");
});

test('OTP demo hint guard: production never leaks without explicit trial flag; demo seed blocked', async () => {
  const prod = await harness({ demoOtpHint: true, trialMode: false, allowDemoSeed: true });
  const otp = await prod.request('POST', '/api/v1/auth/otp/request', {
    body: { phone: '01099887766', purpose: 'identity_verify' },
  });
  assert.equal(otp.status, 200);
  assert.equal(otp.json.demoCode, undefined);
  assert.equal(otp.json.channel, 'none');
  assert.equal(otp.json.deliveryStatus, 'not_configured');
  assert.equal(otp.json.sent, false);

  const demoLogin = await prod.request('POST', '/api/v1/auth/login', {
    body: { phone: '01000000001', password: 'whatever123' },
  });
  assert.equal(demoLogin.status, 401, 'demo seed must not run in production');

  const trial = await harness({ demoOtpHint: true, trialMode: true });
  const trialOtp = await trial.request('POST', '/api/v1/auth/otp/request', {
    body: { phone: '01099887766', purpose: 'identity_verify' },
  });
  assert.equal(trialOtp.json.channel, 'demo');
  assert.equal(trialOtp.json.deliveryStatus, 'demo_hint');
  assert.match(String(trialOtp.json.demoCode), /^\d{6}$/);
});

test('Realtime WS endpoint: auth, query-token rejection, upgrade + hub forwarding', async () => {
  const forwarded: Request[] = [];
  const { request, bootstrapOwner } = await harness({
    realtimeHubStub: {
      fetch: async (req: Request) => {
        forwarded.push(req);
        // Node's Response cannot represent 101; the real hub returns it in Workers.
        return new Response(null, { status: 200, headers: { 'x-mock-upgrade': 'websocket' } });
      },
    },
  });
  const owner = await bootstrapOwner();

  const noAuth = await request('GET', '/api/v1/realtime/ws?since=0', {
    headers: { Upgrade: 'websocket' },
  });
  assert.equal(noAuth.status, 401);

  const queryToken = await request('GET', `/api/v1/realtime/ws?since=0&token=${owner.token}`, {
    headers: { Upgrade: 'websocket' },
  });
  assert.equal(queryToken.status, 400);
  assert.equal(queryToken.json.code, 'TOKEN_IN_QUERY_REJECTED');

  const noUpgrade = await request('GET', '/api/v1/realtime/ws?since=0', { token: owner.token });
  assert.equal(noUpgrade.status, 426);
  assert.equal(noUpgrade.json.fallback, '/api/v1/events/feed');

  const ok = await request('GET', '/api/v1/realtime/ws?since=42', {
    token: owner.token,
    headers: { Upgrade: 'websocket', 'x-qadora-user-role': 'customer' },
  });
  assert.equal(ok.headers.get('x-mock-upgrade'), 'websocket');
  assert.equal(forwarded.length, 1);
  assert.equal(forwarded[0].headers.get('x-qadora-user-id'), String(owner.user.id));
  assert.equal(forwarded[0].headers.get('x-qadora-user-role'), 'owner', 'client identity headers overwritten');
  assert.ok(forwarded[0].url.includes('since=42'));

  const noHub = await harness();
  const owner2 = await noHub.bootstrapOwner('01022334455');
  const unavailable = await noHub.request('GET', '/api/v1/realtime/ws?since=0', {
    token: owner2.token,
    headers: { Upgrade: 'websocket' },
  });
  assert.equal(unavailable.status, 501);
  assert.equal(unavailable.json.code, 'REALTIME_WS_UNAVAILABLE');
});

test('Event visibility: owner/customer/branch/courier rules fail closed', () => {
  const base: StoredRealtimeEvent = {
    seq: 1,
    eventType: 'order_ready',
    orderId: 'ord_1',
    branchId: 'br_a',
    customerId: 'usr_cust',
    courierId: null,
    targetRoles: ['courier', 'customer', 'branch_staff', 'owner'],
    titleAr: 'جاهز',
    bodyAr: 'جاهز',
    soundKey: 'ready_pickup',
    data: { orderStatus: 'ready' },
    createdAt: NOW,
  };
  assert.equal(isEventVisibleToViewer(base, { id: 'o', role: 'owner', branchId: null, isOnline: true }), true);
  assert.equal(isEventVisibleToViewer(base, { id: 'usr_cust', role: 'customer', branchId: null, isOnline: true }), true);
  assert.equal(isEventVisibleToViewer(base, { id: 'other', role: 'customer', branchId: null, isOnline: true }), false);
  assert.equal(isEventVisibleToViewer(base, { id: 's', role: 'branch_staff', branchId: 'br_a', isOnline: true }), true);
  assert.equal(isEventVisibleToViewer(base, { id: 's', role: 'branch_staff', branchId: 'br_b', isOnline: true }), false);
  assert.equal(isEventVisibleToViewer(base, { id: 's', role: 'branch_staff', branchId: null, isOnline: true }), false);
  assert.equal(isEventVisibleToViewer(base, { id: 'k', role: 'courier', branchId: null, isOnline: true }), true);
  assert.equal(isEventVisibleToViewer(base, { id: 'k', role: 'courier', branchId: null, isOnline: false }), false);
  const assigned = { ...base, courierId: 'k1' };
  assert.equal(isEventVisibleToViewer(assigned, { id: 'k2', role: 'courier', branchId: null, isOnline: true }), false);
  assert.equal(isEventVisibleToViewer(assigned, { id: 'k1', role: 'courier', branchId: null, isOnline: false }), true);
});

test('Feed catch-up respects cursor and recipient filtering', async () => {
  const { db, request, bootstrapOwner } = await harness();
  const owner = await bootstrapOwner();
  const svc = new PushEventService(db);
  await svc.emit({
    eventType: 'order_created', orderId: 'ord_1', branchId: 'br_a', customerId: 'usr_x',
    targetRoles: ['branch_staff', 'owner'], titleAr: 'طلب جديد', bodyAr: 'x', nowMs: NOW,
  });
  const second = await svc.emit({
    eventType: 'order_ready', orderId: 'ord_1', branchId: 'br_a', customerId: 'usr_x',
    targetRoles: ['courier', 'owner'], titleAr: 'جاهز', bodyAr: 'x', nowMs: NOW,
  });

  const all = await request('GET', '/api/v1/events/feed?since=0', { token: owner.token });
  assert.equal((all.json.events as unknown[]).length, 2);
  assert.equal(all.json.latestSeq, second.seq);

  const caughtUp = await request('GET', `/api/v1/events/feed?since=${second.seq}`, {
    token: owner.token,
  });
  assert.equal((caughtUp.json.events as unknown[]).length, 0);
  assert.equal(caughtUp.json.latestSeq, second.seq);
});

async function makeServiceAccountJson(): Promise<string> {
  const pair = (await crypto.subtle.generateKey(
    { name: 'RSASSA-PKCS1-v1_5', modulusLength: 2048, publicExponent: new Uint8Array([1, 0, 1]), hash: 'SHA-256' },
    true,
    ['sign', 'verify'],
  )) as CryptoKeyPair;
  const pkcs8 = new Uint8Array(await crypto.subtle.exportKey('pkcs8', pair.privateKey));
  let binary = '';
  for (const b of pkcs8) binary += String.fromCharCode(b);
  const pem = `-----BEGIN PRIVATE KEY-----\n${btoa(binary).replace(/(.{64})/g, '$1\n')}\n-----END PRIVATE KEY-----\n`;
  return JSON.stringify({
    client_email: 'fcm@qadora-test.iam.gserviceaccount.com',
    private_key: pem,
    project_id: 'qadora-test',
  });
}

test('FCM service-account OAuth: JWT exchange, token cache, payload shape, UNREGISTERED pruning', async () => {
  clearFcmTokenCache();
  const serviceAccountJson = await makeServiceAccountJson();
  const calls: Array<{ url: string; body: string }> = [];
  let sendCount = 0;
  const fetchFn = async (url: string, init?: RequestInit) => {
    calls.push({ url, body: String(init?.body ?? '') });
    if (url.includes('oauth2.googleapis.com')) {
      return Response.json({ access_token: 'test-access-token', expires_in: 3600 });
    }
    sendCount++;
    if (sendCount === 2) {
      return Response.json(
        { error: { status: 'NOT_FOUND', details: [{ errorCode: 'UNREGISTERED' }] } },
        { status: 404 },
      );
    }
    return Response.json({ name: 'projects/qadora-test/messages/1' });
  };

  const fcm = new FcmService({ serviceAccountJson }, fetchFn);
  assert.equal(fcm.authMode, 'service_account');
  const payload = fcm.buildMessage({
    token: 'tok', titleAr: 'طلب جديد', bodyAr: 'x', eventType: 'order_created',
    orderId: 'ord_1', branchId: 'br_a', soundKey: 'urgent_order', seq: 7,
  }) as { message: Record<string, any> };
  assert.equal(payload.message.android.priority, 'high');
  assert.equal(payload.message.android.notification.channel_id, 'qadora_urgent_orders');
  assert.equal(payload.message.android.collapse_key, 'order_ord_1');
  assert.ok(!JSON.stringify(payload).toLowerCase().includes('pin'));

  const { db, bootstrapOwner } = await harness();
  const owner = await bootstrapOwner();
  const svc = new PushEventService(db, { fcm: { serviceAccountJson }, fetchFn });
  await svc.registerDeviceToken({
    user: { id: String(owner.user.id), role: 'owner', branchId: null } as never,
    token: 'device-token-123456',
    nowMs: NOW,
  });

  await svc.emit({
    eventType: 'order_created', orderId: 'ord_1', branchId: 'br_a', customerId: 'usr_x',
    targetRoles: ['owner'], titleAr: 'طلب جديد', bodyAr: 'x', soundKey: 'urgent_order', nowMs: NOW,
  });
  await svc.emit({
    eventType: 'order_ready', orderId: 'ord_1', branchId: 'br_a', customerId: 'usr_x',
    targetRoles: ['owner'], titleAr: 'جاهز', bodyAr: 'x', nowMs: NOW,
  });

  const tokenExchanges = calls.filter((c) => c.url.includes('oauth2.googleapis.com'));
  assert.equal(tokenExchanges.length, 1, 'OAuth token cached across sends');
  assert.ok(tokenExchanges[0].body.includes('assertion='));
  const remaining = await db.queryAll('SELECT token FROM push_device_tokens');
  assert.equal(remaining.length, 0, 'UNREGISTERED token pruned');
});

test('Push token register / refresh / unregister endpoints', async () => {
  const { db, request, bootstrapOwner } = await harness();
  const owner = await bootstrapOwner();

  let res = await request('POST', '/api/v1/push/register-token', {
    token: owner.token,
    body: { token: 'token-aaaaaaaaaaaa', platform: 'android' },
  });
  assert.equal(res.status, 200);

  res = await request('POST', '/api/v1/push/refresh-token', {
    token: owner.token,
    body: { oldToken: 'token-aaaaaaaaaaaa', newToken: 'token-bbbbbbbbbbbb', platform: 'android' },
  });
  assert.equal(res.status, 200);
  let rows = await db.queryAll<{ token: string }>('SELECT token FROM push_device_tokens');
  assert.deepEqual(rows.map((r) => r.token), ['token-bbbbbbbbbbbb']);

  res = await request('DELETE', '/api/v1/push/register-token', {
    token: owner.token,
    body: { token: 'token-bbbbbbbbbbbb' },
  });
  assert.equal(res.status, 200);
  assert.equal(res.json.removed, true);
  rows = await db.queryAll('SELECT token FROM push_device_tokens');
  assert.equal(rows.length, 0);
});

test('OTP WhatsApp adapter + reverse-WhatsApp challenge end to end', async () => {
  const sent: Array<{ url: string; body: string }> = [];
  const fetchFn = async (url: string, init?: RequestInit) => {
    sent.push({ url, body: String(init?.body ?? '') });
    return Response.json({ messages: [{ id: 'wamid.1' }] });
  };
  const { request, bootstrapOwner } = await harness({
    fetchFn,
    otpConfig: {
      channel: 'whatsapp',
      whatsappAccessToken: 'wa-test-token',
      whatsappPhoneNumberId: '123456',
      reverseWhatsappNumber: '+201000000000',
      reverseWebhookSecret: 'reverse-webhook-secret-123',
    },
  });
  const owner = await bootstrapOwner('01033445566');

  const otp = await request('POST', '/api/v1/auth/otp/request', {
    body: { phone: '01033445566', purpose: 'identity_verify' },
  });
  assert.equal(otp.json.channel, 'whatsapp');
  assert.equal(otp.json.deliveryStatus, 'sent');
  assert.equal(otp.json.demoCode, undefined);
  assert.equal(sent.length, 1);
  assert.ok(sent[0].url.includes('graph.facebook.com'));
  assert.ok(sent[0].body.includes('201033445566'));

  const start = await request('POST', '/api/v1/auth/otp/reverse/start', {
    body: { phone: '01033445566', purpose: 'identity_verify' },
  });
  assert.equal(start.status, 200, JSON.stringify(start.json));
  assert.match(String(start.json.code), /^QD-\d{6}$/);
  assert.ok(String(start.json.whatsappUrl).startsWith('https://wa.me/201000000000'));

  const denied = await request('POST', '/api/v1/auth/otp/reverse/confirm', {
    headers: { 'X-Webhook-Secret': 'wrong' },
    body: { fromPhone: '201033445566', messageText: String(start.json.code) },
  });
  assert.equal(denied.status, 401);

  const confirmed = await request('POST', '/api/v1/auth/otp/reverse/confirm', {
    headers: { 'X-Webhook-Secret': 'reverse-webhook-secret-123' },
    body: { fromPhone: '201033445566', messageText: `الكود ${start.json.code}` },
  });
  assert.equal(confirmed.status, 200, JSON.stringify(confirmed.json));
  assert.equal(confirmed.json.verified, true);

  const status = await request(
    'GET',
    `/api/v1/auth/otp/reverse/status?challengeId=${start.json.challengeId}&phone=01033445566`,
  );
  assert.equal(status.json.status, 'confirmed');
  assert.ok(Number(status.json.verifiedUntil) > NOW);
  assert.ok(owner.token.length > 0);
});

test('Legacy password hash verifies and rehashes to 210k on login; audit log written', async () => {
  const { db, request, bootstrapOwner } = await harness();
  const owner = await bootstrapOwner();

  // Insert a legacy-format user (bare hex, 60k iterations).
  const salt = 'legacy-salt-123';
  const key = await crypto.subtle.importKey(
    'raw', new TextEncoder().encode('LegacyPass#1'), { name: 'PBKDF2' }, false, ['deriveBits'],
  );
  const bits = await crypto.subtle.deriveBits(
    { name: 'PBKDF2', salt: new TextEncoder().encode(`p1::${salt}`), iterations: 60000, hash: 'SHA-256' },
    key, 256,
  );
  const legacyHex = [...new Uint8Array(bits)].map((b) => b.toString(16).padStart(2, '0')).join('');
  await db.execute(
    `INSERT INTO users (id, name, phone, role, branch_id, password_salt, password_hash,
       is_online, verified_identity, verified_until, created_at)
     VALUES ('usr_legacy', 'عميل قديم', '01055667788', 'customer', NULL, ?, ?, 1, 0, 0, ?)`,
    [salt, legacyHex, NOW],
  );

  const login = await request('POST', '/api/v1/auth/login', {
    body: { phone: '01055667788', password: 'LegacyPass#1' },
  });
  assert.equal(login.status, 200, JSON.stringify(login.json));
  const row = await db.queryFirst<{ password_hash: string }>(
    'SELECT password_hash FROM users WHERE id = ?', ['usr_legacy'],
  );
  assert.ok(String(row?.password_hash).startsWith('pbkdf2-sha256$210000$'), String(row?.password_hash));

  const loginAgain = await request('POST', '/api/v1/auth/login', {
    body: { phone: '01055667788', password: 'LegacyPass#1' },
  });
  assert.equal(loginAgain.status, 200);

  const audits = await db.queryAll<{ action: string; meta_json: string }>(
    'SELECT action, meta_json FROM audit_log ORDER BY created_at ASC',
  );
  const actions = audits.map((a) => a.action);
  assert.ok(actions.includes('owner_bootstrap'));
  assert.ok(actions.includes('auth_login'));
  assert.ok(!JSON.stringify(audits).includes('LegacyPass'));
  assert.ok(owner.token.length > 0);
});

test('ETag/cache headers on categories + menu; benchmark dashboard/menu/staff/orders', async () => {
  const { request, bootstrapOwner } = await harness();
  const owner = await bootstrapOwner();

  const cats = await request('GET', '/api/v1/categories');
  assert.ok(cats.headers.get('ETag'));
  assert.ok((cats.headers.get('Cache-Control') ?? '').includes('max-age=30'));
  const cats304 = await request('GET', '/api/v1/categories', {
    headers: { 'If-None-Match': String(cats.headers.get('ETag')) },
  });
  assert.equal(cats304.status, 304);

  const branch = await request('POST', '/api/v1/branches', {
    token: owner.token,
    body: {
      id: 'br_bench', nameAr: 'فرع قياس', addressAr: 'عنوان قياس', lat: 30.05, lng: 31.33,
      zones: ['قياس'], deliveryFeePiasters: 1000,
    },
  });
  assert.equal(branch.status, 201, JSON.stringify(branch.json));
  for (let i = 0; i < 12; i++) {
    const item = await request('POST', '/api/v1/admin/menu-items', {
      token: owner.token,
      body: {
        categoryId: 'koshary', nameAr: `صنف قياس ${i}`, basePricePiasters: 5000,
        options: [{ titleAr: 'إضافة', choices: [{ nameAr: 'جبنة', deltaPiasters: 500 }] }],
      },
    });
    assert.equal(item.status, 201, JSON.stringify(item.json));
  }

  async function bench(label: string, fn: () => Promise<{ status: number }>) {
    const runs: number[] = [];
    for (let i = 0; i < 5; i++) {
      const t0 = performance.now();
      const res = await fn();
      runs.push(performance.now() - t0);
      assert.equal(res.status, 200, label);
    }
    runs.sort((a, b) => a - b);
    const median = runs[Math.floor(runs.length / 2)];
    console.log(`BENCH ${label}: median ${median.toFixed(1)}ms runs=[${runs.map((r) => r.toFixed(1)).join(', ')}]`);
    return median;
  }

  const menuMs = await bench('menu', () => request('GET', '/api/v1/menu?branchId=br_bench'));
  const dashMs = await bench('dashboard', () =>
    request('GET', '/api/v1/admin/dashboard', { token: owner.token }));
  const staffMs = await bench('staff', () =>
    request('GET', '/api/v1/admin/staff', { token: owner.token }));
  const ordersMs = await bench('orders', () =>
    request('GET', '/api/v1/orders', { token: owner.token }));
  const adminMenuMs = await bench('admin-menu-items', () =>
    request('GET', '/api/v1/admin/menu-items?branchId=br_bench', { token: owner.token }));
  // Local in-memory SQLite: these should be far under the 500ms field target.
  for (const ms of [menuMs, dashMs, staffMs, ordersMs, adminMenuMs]) assert.ok(ms < 500);
});

test('Hub fan-out delivers only to authorized sockets; emit fan-out is waitUntil-deferred', async () => {
  const { RealtimeHub } = await import('../src/services/realtime_hub.ts');
  const sentFrames: string[] = [];
  const fakeSocket = (attachment: Record<string, unknown>) => ({
    deserializeAttachment: () => attachment,
    serializeAttachment: () => {},
    send: (frame: string) => sentFrames.push(frame),
    close: () => {},
  });
  const sockets = [
    fakeSocket({ id: 'owner1', role: 'owner', branchId: null, isOnline: true, connectedAt: NOW }),
    fakeSocket({ id: 'cust_other', role: 'customer', branchId: null, isOnline: true, connectedAt: NOW }),
    fakeSocket({ id: 'staff_b', role: 'branch_staff', branchId: 'br_b', isOnline: true, connectedAt: NOW }),
  ];
  const hub = new RealtimeHub(
    {
      acceptWebSocket: () => {},
      getWebSockets: () => sockets as never,
      setWebSocketAutoResponse: () => {},
    },
    { DB: { prepare: () => { throw new Error('DB must not be queried for owner-only event'); }, batch: async () => [], exec: async () => ({}) } as never },
  );
  const res = await hub.fetch(
    new Request('https://realtime-hub.internal/publish', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        seq: 9, eventType: 'order_created', orderId: 'ord_9', branchId: 'br_a',
        customerId: 'cust_1', courierId: null, targetRoles: ['branch_staff', 'owner'],
        titleAr: 'طلب جديد', bodyAr: 'x', soundKey: 'urgent_order', createdAt: NOW,
      }),
    }),
  );
  assert.equal(res.status, 200);
  assert.equal(sentFrames.length, 1, 'only the owner socket is authorized here');
  assert.ok(sentFrames[0].includes('"seq":9'));
  assert.ok(!sentFrames[0].includes('cust_1'), 'client frame carries no customer id/phone/PIN');

  // waitUntil: emit resolves after the D1 insert without waiting for fan-out.
  const { db } = await harness();
  let releaseFanOut: () => void = () => {};
  const deferred: Array<Promise<unknown>> = [];
  const svc = new PushEventService(db, {
    realtimePublisher: {
      publish: () => new Promise<void>((resolve) => { releaseFanOut = resolve; }),
    },
    waitUntil: (p) => deferred.push(p),
  });
  const stored = await svc.emit({
    eventType: 'order_created', orderId: 'ord_2', branchId: 'br_a', customerId: 'usr_x',
    targetRoles: ['owner'], titleAr: 'طلب', bodyAr: 'x', nowMs: NOW,
  });
  assert.ok(stored.seq > 0);
  assert.equal(deferred.length, 1);
  releaseFanOut();
  await deferred[0];
});
