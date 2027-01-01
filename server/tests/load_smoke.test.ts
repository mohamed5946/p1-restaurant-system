import assert from 'node:assert/strict';
import test from 'node:test';

import { runLoadTest } from '../scripts/load_test.ts';

/**
 * Burst smoke version of Mohamed's load plan (full stages run via
 * `node scripts/load_test.ts`): 100 full-lifecycle orders issued as fast
 * as concurrency allows against an isolated in-memory DB. Asserts no
 * errors, no duplicates and no lost orders.
 */
test('Load smoke: 100 concurrent full-lifecycle orders, zero errors/duplicates/lost', async () => {
  const report = await runLoadTest({
    stages: [{ name: 'smoke-100-burst', orders: 100, durationSec: 1, backgroundReads: true }],
    concurrency: 25,
    log: () => {},
  });
  const stage = (report.stages as Array<Record<string, unknown>>)[0];
  console.log(
    `LOAD SMOKE orders=${stage.ordersCreated} delivered=${stage.ordersDelivered} ` +
      `requests=${stage.totalRequests} errors=${stage.totalErrors} ` +
      `durationSec=${stage.actualDurationSec} ops=${JSON.stringify(stage.ops)}`,
  );
  assert.equal(stage.ordersCreated, 100);
  assert.equal(stage.ordersDelivered, 100);
  assert.equal(stage.totalErrors, 0, JSON.stringify(stage.errorsByCode));
  const db = stage.db as Record<string, unknown>;
  assert.equal(db.totalOrders, 100);
  assert.equal(db.distinctOrderNumbers, 100);
  assert.equal(db.distinctIdempotencyKeys, 100);
  assert.equal(db.deliveredOrders, 100);
});
