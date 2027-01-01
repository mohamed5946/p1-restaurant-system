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
const nextPhone = () => `010${String(10_000_000 + phoneSeq++ * 137).slice(0, 8)}`;
let ipSeq = 0;
const nextIp = () => `198.51.100.${(ipSeq++ % 250) + 1}`;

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
    jwtSecret: `courier_code_secret_${crypto.randomUUID()}_${crypto.randomUUID()}`,
    slaAcceptSeconds: 600,
    autoTransferSeconds: 300,
    demoOtpHint: false,
    allowDemoSeed: false,
    enforceSensitiveOtp: false,
    ownerBootstrapSecret: 'CourierCodeBootstrap#2026',
    environment: 'production',
    passwordPbkdf2Iterations: 1000,
    ...overrides,
  });

  async function request(
    method: string,
    urlPath: string,
    options: {
      token?: string;
      body?: unknown;
      ip?: string;
      nowMs?: number;
    } = {},
  ) {
    const headers: Record<string, string> = {};
    if (options.token) headers['Authorization'] = `Bearer ${options.token}`;
    if (options.body !== undefined) headers['Content-Type'] = 'application/json';
    if (options.ip) headers['CF-Connecting-IP'] = options.ip;
    const res = await app.handle(
      new Request(`https://p1-restaurant-api.ma4670156.workers.dev${urlPath}`, {
        method,
        headers,
        body: options.body !== undefined ? JSON.stringify(options.body) : undefined,
      }),
      options.nowMs ?? NOW,
    );
    const json = (await res.json().catch(() => ({}))) as Record<string, unknown>;
    return { status: res.status, headers: res.headers, json };
  }

  const ownerRes = await request('POST', '/api/v1/auth/bootstrap-owner', {
    body: {
      name: 'مالك قدورة',
      phone: '01011223344',
      password: 'OwnerPassword#2026',
      bootstrapSecret: 'CourierCodeBootstrap#2026',
    },
  });
  assert.equal(ownerRes.status, 201, JSON.stringify(ownerRes.json));
  const ownerToken = String(ownerRes.json.token);

  for (const id of ['br_a', 'br_b']) {
    const res = await request('POST', '/api/v1/branches', {
      token: ownerToken,
      body: { id, nameAr: `فرع ${id}`, addressAr: 'العنوان', lat: 30.05, lng: 31.33 },
    });
    assert.equal(res.status, 201, JSON.stringify(res.json));
  }

  async function makeStaff(branchId: string) {
    const phone = nextPhone();
    const created = await request('POST', '/api/v1/admin/staff', {
      token: ownerToken,
      body: { name: 'موظف فرع', phone, password: 'StaffPassword#1', role: 'branch_staff', branchId },
    });
    assert.equal(created.status, 201, JSON.stringify(created.json));
    const login = await request('POST', '/api/v1/auth/login', {
      body: { phone, password: 'StaffPassword#1' },
    });
    assert.equal(login.status, 200, JSON.stringify(login.json));
    return { token: String(login.json.token), user: login.json.user as Record<string, unknown> };
  }

  async function viewCode(token: string, branchId: string, nowMs = NOW) {
    return request('GET', `/api/v1/admin/courier-registration-code?branchId=${branchId}`, {
      token,
      nowMs,
    });
  }

  async function registerCourier(options: {
    code?: string;
    branchId?: string;
    phone?: string;
    ip?: string;
    nowMs?: number;
    password?: string;
    name?: string;
  }) {
    return request('POST', '/api/v1/auth/register', {
      ip: options.ip ?? nextIp(),
      nowMs: options.nowMs ?? NOW,
      body: {
        name: options.name ?? 'كابتن دليفري',
        phone: options.phone ?? nextPhone(),
        password: options.password ?? 'CourierPassword#1',
        role: 'courier',
        ...(options.branchId !== undefined ? { branchId: options.branchId } : {}),
        ...(options.code !== undefined ? { courierRegistrationCode: options.code } : {}),
      },
    });
  }

  const wrongCodeFor = (code: string) => (code === '0000' ? '0001' : '0000');

  return { db, app, request, ownerToken, makeStaff, viewCode, registerCourier, wrongCodeFor };
}

test('Courier code view: contract shape, owner any branch, staff own only, customer/courier forbidden', async () => {
  const h = await harness();
  const staffA = await h.makeStaff('br_a');
  const staffB = await h.makeStaff('br_b');

  const ownerView = await h.viewCode(h.ownerToken, 'br_a');
  assert.equal(ownerView.status, 200, JSON.stringify(ownerView.json));
  assert.equal(ownerView.json.ok, true);
  assert.equal(ownerView.json.branchId, 'br_a');
  assert.match(String(ownerView.json.code), /^\d{4}$/);
  assert.equal(ownerView.json.expiresAt, NOW + 120_000);
  assert.equal(ownerView.json.serverTimeMs, NOW);
  assert.equal(ownerView.json.ttlSeconds, 120);
  assert.equal(ownerView.headers.get('Cache-Control'), 'no-store');

  // Stable within its TTL: repeated views return the same code/expiry.
  const again = await h.viewCode(h.ownerToken, 'br_a', NOW + 60_000);
  assert.equal(again.json.code, ownerView.json.code);
  assert.equal(again.json.expiresAt, NOW + 120_000);

  // Owner may select the other branch; each branch has its own code row.
  const ownerViewB = await h.viewCode(h.ownerToken, 'br_b');
  assert.equal(ownerViewB.status, 200);
  assert.equal(ownerViewB.json.branchId, 'br_b');

  // Owner without branchId and unknown branch fail closed.
  const noBranch = await h.request('GET', '/api/v1/admin/courier-registration-code', {
    token: h.ownerToken,
  });
  assert.equal(noBranch.status, 400);
  assert.equal(noBranch.json.code, 'COURIER_BRANCH_REQUIRED');
  const unknown = await h.viewCode(h.ownerToken, 'br_missing');
  assert.equal(unknown.status, 404);
  assert.equal(unknown.json.code, 'BRANCH_NOT_FOUND');

  // Staff: own branch with or without explicit branchId; other branch 403.
  const staffOwn = await h.viewCode(staffA.token, 'br_a');
  assert.equal(staffOwn.status, 200);
  assert.equal(staffOwn.json.code, ownerView.json.code);
  const staffImplicit = await h.request('GET', '/api/v1/admin/courier-registration-code', {
    token: staffA.token,
  });
  assert.equal(staffImplicit.status, 200);
  assert.equal(staffImplicit.json.branchId, 'br_a');
  const staffOther = await h.viewCode(staffA.token, 'br_b');
  assert.equal(staffOther.status, 403);
  assert.notEqual(staffOther.json.code, ownerViewB.json.code);
  assert.equal((await h.viewCode(staffB.token, 'br_a')).status, 403);

  // Staff account with no branch fails closed.
  await h.db.execute('UPDATE users SET branch_id = NULL WHERE id = ?', [String(staffB.user.id)]);
  const staffNoBranch = await h.request('GET', '/api/v1/admin/courier-registration-code', {
    token: staffB.token,
  });
  assert.equal(staffNoBranch.status, 403);

  // Unauthenticated, customer and courier are forbidden.
  assert.equal((await h.viewCode('', 'br_a')).status, 401);
  const customer = await h.request('POST', '/api/v1/auth/register', {
    ip: nextIp(),
    body: { name: 'عميل قدورة', phone: nextPhone(), password: 'Customer#123', role: 'customer' },
  });
  assert.equal(customer.status, 201, JSON.stringify(customer.json));
  assert.equal((customer.json.user as Record<string, unknown>).branchId, null);
  assert.equal((await h.viewCode(String(customer.json.token), 'br_a')).status, 403);

  const courier = await h.registerCourier({ branchId: 'br_a', code: String(ownerView.json.code) });
  assert.equal(courier.status, 201, JSON.stringify(courier.json));
  assert.equal((await h.viewCode(String(courier.json.token), 'br_a')).status, 403);
});

test('Courier register: required/invalid codes rejected, customer unaffected, success binds branch and rotates immediately', async () => {
  const h = await harness();

  const noCode = await h.registerCourier({ branchId: 'br_a' });
  assert.equal(noCode.status, 400);
  assert.equal(noCode.json.code, 'COURIER_CODE_REQUIRED');

  const noBranch = await h.registerCourier({ code: '1234' });
  assert.equal(noBranch.status, 400);
  assert.equal(noBranch.json.code, 'COURIER_CODE_REQUIRED');

  const malformed = await h.registerCourier({ branchId: 'br_a', code: '12' });
  assert.equal(malformed.status, 400);
  assert.equal(malformed.json.code, 'COURIER_CODE_INVALID');

  // No code ever displayed for br_b yet: nothing valid to submit.
  const neverDisplayed = await h.registerCourier({ branchId: 'br_b', code: '1234' });
  assert.equal(neverDisplayed.status, 410);
  assert.equal(neverDisplayed.json.code, 'COURIER_CODE_EXPIRED');

  const view = await h.viewCode(h.ownerToken, 'br_a');
  const code1 = String(view.json.code);

  const wrong = await h.registerCourier({ branchId: 'br_a', code: h.wrongCodeFor(code1) });
  assert.equal(wrong.status, 400);
  assert.equal(wrong.json.code, 'COURIER_CODE_INVALID');
  assert.match(String(wrong.json.error), /غير صحيح/);

  // Bad account input must not burn the valid code.
  const badPassword = await h.registerCourier({ branchId: 'br_a', code: code1, password: '123' });
  assert.equal(badPassword.status, 400);
  const stillSame = await h.viewCode(h.ownerToken, 'br_a');
  assert.equal(stillSame.json.code, code1);

  const phone = nextPhone();
  const created = await h.registerCourier({ branchId: 'br_a', code: code1, phone });
  assert.equal(created.status, 201, JSON.stringify(created.json));
  const user = created.json.user as Record<string, unknown>;
  assert.equal(user.role, 'courier');
  assert.equal(user.branchId, 'br_a');
  assert.ok(created.json.token);

  // Immediate rotation after successful use.
  const after = await h.viewCode(h.ownerToken, 'br_a');
  const code2 = String(after.json.code);
  assert.notEqual(code2, code1);
  assert.equal(after.json.expiresAt, NOW + 120_000);

  // Reuse of the consumed code is rejected and creates no account.
  const reusePhone = nextPhone();
  const reuse = await h.registerCourier({ branchId: 'br_a', code: code1, phone: reusePhone });
  assert.equal(reuse.status, 410);
  assert.equal(reuse.json.code, 'COURIER_CODE_EXPIRED');
  const reuseRow = await h.db.queryFirst('SELECT id FROM users WHERE phone = ?', [reusePhone]);
  assert.equal(reuseRow, null);

  // Duplicate phone with the fresh code: 409 and the code is NOT burned.
  const duplicate = await h.registerCourier({ branchId: 'br_a', code: code2, phone });
  assert.equal(duplicate.status, 409);
  const second = await h.registerCourier({ branchId: 'br_a', code: code2 });
  assert.equal(second.status, 201, JSON.stringify(second.json));

  // Customer registration needs no code and stays unbound.
  const customer = await h.request('POST', '/api/v1/auth/register', {
    ip: nextIp(),
    body: { name: 'عميل بدون كود', phone: nextPhone(), password: 'Customer#123', role: 'customer' },
  });
  assert.equal(customer.status, 201);
  assert.equal((customer.json.user as Record<string, unknown>).branchId, null);
});

test('Courier code expiry: lazy rotation on view at 120s, expired submission rejected', async () => {
  const h = await harness();
  const first = await h.viewCode(h.ownerToken, 'br_a', NOW);
  const code1 = String(first.json.code);

  const justBefore = await h.viewCode(h.ownerToken, 'br_a', NOW + 119_999);
  assert.equal(justBefore.json.code, code1);

  const atExpiry = await h.viewCode(h.ownerToken, 'br_a', NOW + 120_000);
  assert.notEqual(String(atExpiry.json.code), code1);
  assert.equal(atExpiry.json.expiresAt, NOW + 240_000);

  // The expired code now reports EXPIRED, not INVALID.
  const stale = await h.registerCourier({
    branchId: 'br_a',
    code: code1,
    nowMs: NOW + 120_000,
  });
  assert.equal(stale.status, 410);
  assert.equal(stale.json.code, 'COURIER_CODE_EXPIRED');

  // Correct code submitted after expiry without anyone viewing/rotating.
  const viewB = await h.viewCode(h.ownerToken, 'br_b', NOW);
  const expiredSubmit = await h.registerCourier({
    branchId: 'br_b',
    code: String(viewB.json.code),
    nowMs: NOW + 121_000,
  });
  assert.equal(expiredSubmit.status, 410);
  assert.equal(expiredSubmit.json.code, 'COURIER_CODE_EXPIRED');

  // Viewing after that rotates and the fresh code works.
  const freshB = await h.viewCode(h.ownerToken, 'br_b', NOW + 121_000);
  assert.notEqual(String(freshB.json.code), String(viewB.json.code));
  const ok = await h.registerCourier({
    branchId: 'br_b',
    code: String(freshB.json.code),
    nowMs: NOW + 121_000,
  });
  assert.equal(ok.status, 201, JSON.stringify(ok.json));
  assert.equal((ok.json.user as Record<string, unknown>).branchId, 'br_b');
});

test('Courier code guessing: 5 failures lock that identity 10 minutes, branch stays usable', async () => {
  const h = await harness();
  const view = await h.viewCode(h.ownerToken, 'br_a');
  const code = String(view.json.code);
  const wrong = h.wrongCodeFor(code);
  const phone = nextPhone();
  const ip = nextIp();

  for (let i = 0; i < 4; i++) {
    const res = await h.registerCourier({ branchId: 'br_a', code: wrong, phone, ip });
    assert.equal(res.status, 400, `attempt ${i + 1}`);
    assert.equal(res.json.code, 'COURIER_CODE_INVALID');
  }
  const fifth = await h.registerCourier({ branchId: 'br_a', code: wrong, phone, ip });
  assert.equal(fifth.status, 423);
  assert.equal(fifth.json.code, 'COURIER_CODE_LOCKED');

  // Even the correct code is refused for the locked identity.
  const lockedCorrect = await h.registerCourier({ branchId: 'br_a', code, phone, ip });
  assert.equal(lockedCorrect.status, 423);
  assert.equal(lockedCorrect.json.code, 'COURIER_CODE_LOCKED');

  // A different courier (phone + IP) can still use the same branch code:
  // the branch itself is never locked for everyone.
  const other = await h.registerCourier({ branchId: 'br_a', code });
  assert.equal(other.status, 201, JSON.stringify(other.json));

  // After the 10-minute lock the identity gets a fresh chance.
  const afterLockMs = NOW + 10 * 60 * 1000 + 1000;
  const fresh = await h.viewCode(h.ownerToken, 'br_a', afterLockMs);
  const retry = await h.registerCourier({
    branchId: 'br_a',
    code: String(fresh.json.code),
    phone,
    ip,
    nowMs: afterLockMs,
  });
  assert.equal(retry.status, 201, JSON.stringify(retry.json));

  const audit = await h.db.queryAll<{ action: string }>(
    "SELECT action FROM audit_log WHERE action LIKE 'courier_registration_code%'",
  );
  const actions = audit.map((r) => r.action);
  assert.ok(actions.includes('courier_registration_code_failed'));
  assert.ok(actions.includes('courier_registration_code_locked'));
  assert.ok(actions.includes('courier_registration_code_used'));
  assert.ok(actions.includes('courier_registration_code_viewed'));
  assert.ok(actions.includes('courier_registration_code_rotated'));
});

test('Courier code race: concurrent reuse creates exactly one account; concurrent expiry views converge', async () => {
  const h = await harness();
  const view = await h.viewCode(h.ownerToken, 'br_a');
  const code = String(view.json.code);
  const phone1 = nextPhone();
  const phone2 = nextPhone();

  const [r1, r2] = await Promise.all([
    h.registerCourier({ branchId: 'br_a', code, phone: phone1 }),
    h.registerCourier({ branchId: 'br_a', code, phone: phone2 }),
  ]);
  const statuses = [r1.status, r2.status].sort();
  assert.deepEqual(statuses, [201, 409], JSON.stringify([r1.json, r2.json]));
  const loser = r1.status === 409 ? r1 : r2;
  assert.equal(loser.json.code, 'COURIER_CODE_INVALID');
  const couriers = await h.db.queryAll(
    "SELECT id FROM users WHERE role = 'courier' AND phone IN (?, ?)",
    [phone1, phone2],
  );
  assert.equal(couriers.length, 1);

  // Two simultaneous views of an expired code return the same new code.
  const viewB = await h.viewCode(h.ownerToken, 'br_b', NOW);
  const [v1, v2] = await Promise.all([
    h.viewCode(h.ownerToken, 'br_b', NOW + 130_000),
    h.viewCode(h.ownerToken, 'br_b', NOW + 130_000),
  ]);
  assert.equal(v1.status, 200);
  assert.equal(v2.status, 200);
  assert.equal(v1.json.code, v2.json.code);
  assert.notEqual(String(v1.json.code), String(viewB.json.code));
});

test('Courier code secrecy: not in audit meta, realtime payload or stored plaintext; event visibility is branch-scoped', async () => {
  const h = await harness();
  const staffA = await h.makeStaff('br_a');
  const staffB = await h.makeStaff('br_b');

  const view = await h.viewCode(staffA.token, 'br_a');
  const code1 = String(view.json.code);
  await h.registerCourier({ branchId: 'br_a', code: h.wrongCodeFor(code1) });
  const created = await h.registerCourier({ branchId: 'br_a', code: code1 });
  assert.equal(created.status, 201);
  const after = await h.viewCode(h.ownerToken, 'br_a');
  const code2 = String(after.json.code);

  // Stored row: hash + ciphertext only, never the plaintext.
  const row = await h.db.queryFirst<{ code_hash: string; code_ciphertext: string }>(
    'SELECT code_hash, code_ciphertext FROM courier_registration_codes WHERE branch_id = ?',
    ['br_a'],
  );
  assert.ok(row);
  assert.match(String(row.code_hash), /^[0-9a-f]{64}$/);
  assert.ok(String(row.code_ciphertext).startsWith('v1.'));
  assert.notEqual(String(row.code_ciphertext), code2);

  // Audit meta never carries either code value.
  const audit = await h.db.queryAll<{ action: string; meta_json: string }>(
    'SELECT action, meta_json FROM audit_log',
  );
  assert.ok(audit.length > 0);
  for (const entry of audit) {
    const meta = JSON.parse(entry.meta_json) as Record<string, unknown>;
    for (const value of Object.values(meta)) {
      assert.notEqual(String(value), code1);
      assert.notEqual(String(value), code2);
    }
  }

  // Realtime rotation events: right type/branch/roles, no code anywhere.
  const events = await h.db.queryAll<Record<string, unknown>>(
    "SELECT * FROM realtime_events WHERE event_type = 'courier_registration_code_rotated'",
  );
  assert.ok(events.length >= 1);
  for (const event of events) {
    assert.equal(event.branch_id, 'br_a');
    assert.deepEqual(JSON.parse(String(event.target_roles_json)), ['owner', 'branch_staff']);
    assert.ok(!String(event.title_ar).includes(code1) && !String(event.title_ar).includes(code2));
    assert.ok(!String(event.body_ar).includes(code1) && !String(event.body_ar).includes(code2));
  }

  // Feed visibility: owner + br_a staff see it; br_b staff, customer and
  // the new courier do not.
  const feedFor = async (token: string) =>
    h.request('GET', '/api/v1/events/feed?since=0', { token });
  const rotatedIn = (feed: { json: Record<string, unknown> }) =>
    (feed.json.events as Array<Record<string, unknown>>).filter(
      (e) => e.eventType === 'courier_registration_code_rotated',
    );
  assert.ok(rotatedIn(await feedFor(h.ownerToken)).length >= 1);
  assert.ok(rotatedIn(await feedFor(staffA.token)).length >= 1);
  assert.equal(rotatedIn(await feedFor(staffB.token)).length, 0);
  assert.equal(rotatedIn(await feedFor(String(created.json.token))).length, 0);
  for (const event of rotatedIn(await feedFor(h.ownerToken))) {
    assert.equal(event.code, undefined);
    assert.ok(!JSON.stringify(event).includes(`"${code1}"`));
    assert.ok(!JSON.stringify(event).includes(`"${code2}"`));
  }
});

test('Courier code branch guard: 20 wrong guesses rotate the code early instead of locking the branch', async () => {
  const h = await harness();
  const view = await h.viewCode(h.ownerToken, 'br_a');
  const code1 = String(view.json.code);
  const wrong = h.wrongCodeFor(code1);

  for (let i = 0; i < 20; i++) {
    const res = await h.registerCourier({ branchId: 'br_a', code: wrong });
    assert.equal(res.status, 400, `guess ${i + 1}: ${JSON.stringify(res.json)}`);
  }

  const after = await h.viewCode(h.ownerToken, 'br_a');
  assert.notEqual(String(after.json.code), code1);

  const rotated = await h.db.queryFirst<{ meta_json: string }>(
    `SELECT meta_json FROM audit_log
     WHERE action = 'courier_registration_code_rotated' ORDER BY rowid DESC LIMIT 1`,
  );
  assert.equal(JSON.parse(String(rotated?.meta_json)).reason, 'failed_attempts');

  // Legitimate registration with the fresh code still works immediately.
  const ok = await h.registerCourier({ branchId: 'br_a', code: String(after.json.code) });
  assert.equal(ok.status, 201, JSON.stringify(ok.json));
});
