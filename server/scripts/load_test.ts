/**
 * Isolated local load/stress test — Mohamed's exact ramp plan.
 *
 * SAFETY: in-memory SQLite DB + in-process app.handle() only. Synthetic
 * branches/products/customers/couriers. No production URL/DB, no real
 * customers, no push/SMS/printer/payment (FCM unconfigured; realtime
 * publisher is a counting fake with simulated subscribers).
 * NEVER point this at a live server; live gets small smoke checks only.
 *
 * Stages (stop before the next stage if a stage errors):
 *   1) 100 orders in 10s
 *   2) 500 orders in 60s
 *   3) 1,000 orders in 60s
 *   4) 2,000 orders over 5 minutes sustained, with concurrent status
 *      transitions (accept/ready/pickup/deliver), realtime subscribers,
 *      dashboard + menu + branches reads and events-feed pollers.
 * Each order runs the full lifecycle: create -> accept -> ready ->
 * courier pickup (claimed) -> geofenced deliver with PIN.
 *
 * Usage:
 *   node scripts/load_test.ts                 # all stages (stage 4 = 5 min)
 *   LOAD_STAGES=1,2 node scripts/load_test.ts # subset
 *   LOAD_SUSTAINED_SECONDS=60 LOAD_STAGES=4 node scripts/load_test.ts
 *   LOAD_CONCURRENCY=25 (max concurrent order lifecycles)
 *   LOAD_REPORT_PATH=scripts/load-results.json (also write JSON report)
 */
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

import { NodeSqliteAdapter } from '../src/adapters/node_sqlite_adapter.ts';
import { createApp } from '../src/app.ts';
import { signAuthToken } from '../src/security/crypto.ts';
import type { StoredRealtimeEvent } from '../src/services/push_event_service.ts';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const readMigration = (name: string) =>
  fs.readFileSync(path.join(__dirname, '../migrations', name), 'utf8');

export interface LoadStage {
  readonly name: string;
  readonly orders: number;
  readonly durationSec: number;
  readonly backgroundReads: boolean;
}

export const LOAD_STAGES: readonly LoadStage[] = [
  { name: 'stage1-100-in-10s', orders: 100, durationSec: 10, backgroundReads: false },
  { name: 'stage2-500-in-60s', orders: 500, durationSec: 60, backgroundReads: false },
  { name: 'stage3-1000-in-60s', orders: 1000, durationSec: 60, backgroundReads: false },
  { name: 'stage4-2000-in-300s-sustained', orders: 2000, durationSec: 300, backgroundReads: true },
];

interface OpMetrics {
  count: number;
  errors: number;
  latenciesMs: number[];
}

function percentile(sorted: number[], p: number): number {
  if (sorted.length === 0) return 0;
  const idx = Math.min(sorted.length - 1, Math.ceil((p / 100) * sorted.length) - 1);
  return Math.round(sorted[Math.max(0, idx)] * 10) / 10;
}

function summarize(metrics: Map<string, OpMetrics>): Record<string, unknown> {
  const out: Record<string, unknown> = {};
  for (const [op, m] of metrics) {
    const sorted = [...m.latenciesMs].sort((a, b) => a - b);
    out[op] = {
      requests: m.count,
      errors: m.errors,
      p50Ms: percentile(sorted, 50),
      p95Ms: percentile(sorted, 95),
      p99Ms: percentile(sorted, 99),
      maxMs: sorted.length ? Math.round(sorted[sorted.length - 1]) : 0,
    };
  }
  return out;
}

const sleep = (ms: number) => new Promise((resolve) => setTimeout(resolve, ms));

export async function runLoadTest(options: {
  readonly stages?: readonly LoadStage[];
  readonly concurrency?: number;
  readonly realtimeSubscribers?: number;
  readonly log?: (line: string) => void;
} = {}): Promise<Record<string, unknown>> {
  const log = options.log ?? ((line: string) => console.log(line));
  const concurrency = options.concurrency ?? 25;
  const subscriberCount = options.realtimeSubscribers ?? 50;
  const stages = options.stages ?? LOAD_STAGES;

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

  // --- Synthetic seed (direct DB inserts; no real accounts) ---
  const jwtSecret = `load_test_secret_${crypto.randomUUID()}_${crypto.randomUUID()}`;
  const now = Date.now();
  const branches = [
    { id: 'br_load_a', lat: 30.05, lng: 31.33 },
    { id: 'br_load_b', lat: 30.09, lng: 31.33 },
    { id: 'br_load_c', lat: 30.05, lng: 31.38 },
  ];
  for (const b of branches) {
    await db.execute(
      `INSERT INTO branches (id, name_ar, name_en, address_ar, lat, lng, delivery_radius_km,
         zones_json, is_open, max_active_orders, prep_base_minutes, delivery_fee_piasters,
         printer_ip, printer_port, created_at)
       VALUES (?, ?, ?, 'عنوان تحميل تجريبي', ?, ?, 8, '["منطقة التحميل"]', 1, 100000, 15, 2000, '', 9100, ?)`,
      [b.id, `فرع تحميل ${b.id}`, b.id, b.lat, b.lng, now],
    );
  }
  const itemIds: string[] = [];
  for (let i = 0; i < 20; i++) {
    const id = `load_item_${i}`;
    itemIds.push(id);
    await db.execute(
      `INSERT INTO menu_items (id, category_id, name_ar, name_en, description_ar, description_en,
         base_price_piasters, calories, prep_minutes, rating, reviews_label, image_url,
         for_you, branch_only_id, options_json, is_active, ingredients_ar, sort_order)
       VALUES (?, 'koshary', ?, ?, 'وصف', 'desc', ?, 500, 10, 4.8, '1k', '', 0, NULL, '[]', 1, '', ?)`,
      [id, `صنف تحميل ${i}`, `Load item ${i}`, 4000 + i * 100, i],
    );
  }

  async function seedUser(
    id: string,
    role: string,
    branchId: string | null,
    phone: string,
  ): Promise<string> {
    await db.execute(
      `INSERT INTO users (id, name, phone, role, branch_id, password_salt, password_hash,
         is_online, lat, lng, verified_identity, verified_until, created_at)
       VALUES (?, ?, ?, ?, ?, 'load-salt', 'load-hash', 1, NULL, NULL, 1, ?, ?)`,
      [id, `Load ${id}`, phone, role, branchId, now + 3_600_000, now],
    );
    return signAuthToken(
      {
        sub: id,
        role: role as 'customer' | 'branch_staff' | 'courier' | 'owner',
        phone,
        name: `Load ${id}`,
        branchId,
        exp: now + 7 * 24 * 3600_000,
      },
      jwtSecret,
    );
  }

  const ownerToken = await seedUser('load_owner', 'owner', null, '01000000001');
  const staffTokens = new Map<string, string>();
  for (const [i, b] of branches.entries()) {
    staffTokens.set(b.id, await seedUser(`load_staff_${b.id}`, 'branch_staff', b.id, `0100000010${i}`));
  }
  const customerTokens: string[] = [];
  for (let i = 0; i < 300; i++) {
    customerTokens.push(
      await seedUser(`load_customer_${i}`, 'customer', null, `011${String(10_000_000 + i)}`),
    );
  }
  const courierPool: string[] = [];
  for (let i = 0; i < 60; i++) {
    courierPool.push(
      await seedUser(`load_courier_${i}`, 'courier', branches[i % 3].id, `012${String(10_000_000 + i)}`),
    );
  }

  // Realtime: counting publisher simulating fan-out to N subscribers.
  let realtimeEvents = 0;
  let realtimeDeliveries = 0;
  const eventTypeCounts = new Map<string, number>();
  const app = createApp(db, {
    jwtSecret,
    slaAcceptSeconds: 600,
    autoTransferSeconds: 300,
    demoOtpHint: false,
    allowDemoSeed: false,
    enforceSensitiveOtp: false,
    environment: 'production',
    passwordPbkdf2Iterations: 1000,
    realtimePublisher: {
      publish: async (event: StoredRealtimeEvent) => {
        realtimeEvents++;
        eventTypeCounts.set(event.eventType, (eventTypeCounts.get(event.eventType) ?? 0) + 1);
        // Simulate per-subscriber visibility + frame send cost.
        for (let i = 0; i < subscriberCount; i++) realtimeDeliveries++;
      },
    },
  });

  async function request(
    metrics: Map<string, OpMetrics>,
    op: string,
    method: string,
    urlPath: string,
    token: string | undefined,
    body?: unknown,
    headers: Record<string, string> = {},
  ): Promise<{ status: number; json: Record<string, unknown> }> {
    const started = performance.now();
    let status = 0;
    let json: Record<string, unknown> = {};
    try {
      const res = await app.handle(
        new Request(`https://load-test.invalid${urlPath}`, {
          method,
          headers: {
            ...(token ? { Authorization: `Bearer ${token}` } : {}),
            ...(body !== undefined ? { 'Content-Type': 'application/json' } : {}),
            ...headers,
          },
          body: body !== undefined ? JSON.stringify(body) : undefined,
        }),
      );
      status = res.status;
      json = (await res.json().catch(() => ({}))) as Record<string, unknown>;
    } catch {
      status = 599;
    }
    const m = metrics.get(op) ?? { count: 0, errors: 0, latenciesMs: [] };
    m.count++;
    if (status >= 400) m.errors++;
    m.latenciesMs.push(performance.now() - started);
    metrics.set(op, m);
    return { status, json };
  }

  // Courier pool with waiters (one active order per courier).
  const freeCouriers = [...courierPool];
  const courierWaiters: Array<(token: string) => void> = [];
  const acquireCourier = (): Promise<string> => {
    const token = freeCouriers.pop();
    if (token) return Promise.resolve(token);
    return new Promise((resolve) => courierWaiters.push(resolve));
  };
  const releaseCourier = (token: string) => {
    const waiter = courierWaiters.shift();
    if (waiter) waiter(token);
    else freeCouriers.push(token);
  };

  let globalOrderSeq = 0;
  const stageReports: Array<Record<string, unknown>> = [];
  let aborted = false;

  for (const stage of stages) {
    if (aborted) {
      stageReports.push({ stage: stage.name, skipped: true, reason: 'previous stage failed' });
      continue;
    }
    const metrics = new Map<string, OpMetrics>();
    const errorsByCode = new Map<string, number>();
    let ordersCreated = 0;
    let ordersDelivered = 0;
    const eventsBefore = realtimeEvents;
    const stageStarted = performance.now();
    let backgroundStop = false;

    const background = stage.backgroundReads
      ? (async () => {
          let tick = 0;
          while (!backgroundStop) {
            tick++;
            await Promise.all([
              request(metrics, 'dashboard', 'GET', '/api/v1/admin/dashboard', ownerToken),
              request(metrics, 'menu', 'GET', '/api/v1/menu?branchId=br_load_a', undefined),
              request(metrics, 'branches', 'GET', '/api/v1/branches', undefined),
              request(
                metrics,
                'events_feed',
                'GET',
                '/api/v1/events/feed?since=0',
                staffTokens.get('br_load_a'),
              ),
            ]);
            if (tick % 5 === 0) {
              await request(metrics, 'orders_list', 'GET', '/api/v1/orders', ownerToken);
            }
            await sleep(2000);
          }
        })()
      : Promise.resolve();

    let inFlight = 0;
    const slotWaiters: Array<() => void> = [];
    const acquireSlot = async () => {
      if (inFlight < concurrency) {
        inFlight++;
        return;
      }
      await new Promise<void>((resolve) => slotWaiters.push(resolve));
      inFlight++;
    };
    const releaseSlot = () => {
      inFlight--;
      slotWaiters.shift()?.();
    };

    async function runOrder(index: number): Promise<void> {
      await acquireSlot();
      try {
        const seq = globalOrderSeq++;
        const customer = customerTokens[seq % customerTokens.length];
        const branch = branches[seq % branches.length];
        const pin = { lat: branch.lat + 0.005, lng: branch.lng };
        const created = await request(metrics, 'create_order', 'POST', '/api/v1/orders', customer, {
          ...pin,
          pinSource: 'gps',
          label: 'البيت',
          area: 'منطقة التحميل',
          street: 'شارع التحميل 1',
          items: [{ itemId: itemIds[seq % itemIds.length], qty: 1, selectedOptions: [] }],
        }, { 'Idempotency-Key': `load-${stage.name}-${index}-${seq}` });
        if (created.status !== 201) {
          const code = String(created.json.code ?? created.status);
          errorsByCode.set(code, (errorsByCode.get(code) ?? 0) + 1);
          return;
        }
        ordersCreated++;
        const order = created.json.order as Record<string, unknown>;
        const orderId = String(order.id);
        const staff = staffTokens.get(String(order.branch_id)) ?? ownerToken;
        const accept = await request(metrics, 'accept', 'POST', `/api/v1/orders/${orderId}/accept`, staff);
        if (accept.status !== 200) return;
        const ready = await request(metrics, 'ready', 'POST', `/api/v1/orders/${orderId}/ready`, staff);
        if (ready.status !== 200) return;
        const courier = await acquireCourier();
        try {
          const pickup = await request(
            metrics, 'pickup', 'POST', `/api/v1/courier/orders/${orderId}/pickup`, courier,
          );
          if (pickup.status !== 200) return;
          const deliver = await request(
            metrics, 'deliver', 'POST', `/api/v1/courier/orders/${orderId}/deliver`, courier,
            { pin: order.delivery_pin, ...pin, accuracyMeters: 15 },
          );
          if (deliver.status === 200) ordersDelivered++;
          else {
            const code = String(deliver.json.code ?? deliver.status);
            errorsByCode.set(code, (errorsByCode.get(code) ?? 0) + 1);
          }
        } finally {
          releaseCourier(courier);
        }
      } finally {
        releaseSlot();
      }
    }

    const intervalMs = (stage.durationSec * 1000) / stage.orders;
    const tasks: Array<Promise<void>> = [];
    for (let i = 0; i < stage.orders; i++) {
      const targetStart = stageStarted + i * intervalMs;
      const wait = targetStart - performance.now();
      if (wait > 0) await sleep(wait);
      tasks.push(runOrder(i));
    }
    await Promise.all(tasks);
    backgroundStop = true;
    await background;

    const durationMs = performance.now() - stageStarted;
    const totalRequests = [...metrics.values()].reduce((a, m) => a + m.count, 0);
    const totalErrors = [...metrics.values()].reduce((a, m) => a + m.errors, 0);
    const dbCounts = await db.queryFirst<Record<string, unknown>>(
      `SELECT COUNT(1) AS total,
              COUNT(DISTINCT order_number) AS distinct_numbers,
              COUNT(DISTINCT customer_id || ':' || idempotency_key) AS distinct_idem,
              SUM(CASE WHEN status = 'delivered' THEN 1 ELSE 0 END) AS delivered
       FROM orders`,
    );
    const report = {
      stage: stage.name,
      targetOrders: stage.orders,
      targetDurationSec: stage.durationSec,
      actualDurationSec: Math.round(durationMs / 100) / 10,
      ordersCreated,
      ordersDelivered,
      totalRequests,
      totalErrors,
      errorRatePct: totalRequests ? Math.round((totalErrors / totalRequests) * 10000) / 100 : 0,
      errorsByCode: Object.fromEntries(errorsByCode),
      ops: summarize(metrics),
      realtimeEvents: realtimeEvents - eventsBefore,
      realtimeSimulatedDeliveries: (realtimeEvents - eventsBefore) * subscriberCount,
      db: {
        totalOrders: Number(dbCounts?.total ?? 0),
        distinctOrderNumbers: Number(dbCounts?.distinct_numbers ?? 0),
        distinctIdempotencyKeys: Number(dbCounts?.distinct_idem ?? 0),
        deliveredOrders: Number(dbCounts?.delivered ?? 0),
      },
    };
    stageReports.push(report);
    log(
      `[load] ${stage.name}: created=${ordersCreated}/${stage.orders} delivered=${ordersDelivered} ` +
        `requests=${totalRequests} errors=${totalErrors} duration=${report.actualDurationSec}s ` +
        `create p50/p95=${(report.ops as Record<string, Record<string, unknown>>).create_order?.p50Ms}/` +
        `${(report.ops as Record<string, Record<string, unknown>>).create_order?.p95Ms}ms`,
    );
    if (totalErrors > 0 || ordersCreated !== stage.orders || ordersDelivered !== stage.orders) {
      aborted = true;
      log(`[load] STOP: stage failed, later stages skipped until fixed`);
    }
  }

  const finalCounts = await db.queryFirst<Record<string, unknown>>(
    `SELECT COUNT(1) AS total, COUNT(DISTINCT order_number) AS distinct_numbers,
            SUM(CASE WHEN status = 'delivered' THEN 1 ELSE 0 END) AS delivered,
            SUM(CASE WHEN status NOT IN ('delivered') THEN 1 ELSE 0 END) AS not_delivered
     FROM orders`,
  );
  return {
    generatedAt: new Date().toISOString(),
    environment: 'isolated in-memory SQLite + in-process app.handle (no network, no production)',
    concurrency,
    realtimeSubscribers: subscriberCount,
    stages: stageReports,
    realtimeEventTypes: Object.fromEntries(eventTypeCounts),
    finalDb: {
      totalOrders: Number(finalCounts?.total ?? 0),
      distinctOrderNumbers: Number(finalCounts?.distinct_numbers ?? 0),
      deliveredOrders: Number(finalCounts?.delivered ?? 0),
      notDeliveredOrders: Number(finalCounts?.not_delivered ?? 0),
    },
  };
}

const isMain =
  process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url);
if (isMain) {
  const selected = (process.env.LOAD_STAGES ?? '')
    .split(',')
    .map((s) => Number(s.trim()))
    .filter((n) => n >= 1 && n <= LOAD_STAGES.length);
  let stages = selected.length
    ? LOAD_STAGES.filter((_, i) => selected.includes(i + 1))
    : [...LOAD_STAGES];
  const sustainedSec = Number(process.env.LOAD_SUSTAINED_SECONDS ?? '');
  if (Number.isFinite(sustainedSec) && sustainedSec > 0) {
    stages = stages.map((s) =>
      s.name.startsWith('stage4') ? { ...s, durationSec: sustainedSec } : s,
    );
  }
  const report = await runLoadTest({
    stages,
    concurrency: Number(process.env.LOAD_CONCURRENCY ?? '') || 25,
  });
  console.log(JSON.stringify(report, null, 2));
  if (process.env.LOAD_REPORT_PATH) {
    fs.writeFileSync(process.env.LOAD_REPORT_PATH, JSON.stringify(report, null, 2));
  }
  const failed = (report.stages as Array<Record<string, unknown>>).some(
    (s) => s.skipped === true || Number(s.totalErrors ?? 0) > 0,
  );
  process.exit(failed ? 1 : 0);
}
