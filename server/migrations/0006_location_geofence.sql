-- 0006_location_geofence.sql
-- Branch pins, customer delivery pins, active-order location edits and
-- geofenced delivery completion.
--
-- orders gains:
--   delivery_pin_source / delivery_accuracy_meters: how the snapshot pin
--     was captured ('gps' | 'manual'); a manual pin away from device GPS is
--     accepted as-is, the stored pin is the delivery target.
--   location_edit_count / last_location_edit_at: anti-abuse counters for
--     the location-edit flow (max 3 applied edits, cooldown).
--   delivered_distance_meters / delivered_accuracy_meters /
--   geofence_override_*: geofence validation result at completion.
--     Courier raw coordinates are NOT stored (distance/accuracy only).
--
-- order_location_changes: full history of every quoted/confirmed edit.
-- The order row always holds the CURRENT snapshot; this table preserves
-- original + every updated location with fee/total before/after, so the
-- snapshot is immutable except through this audited flow.
-- Statuses: quoted -> applied | pending_branch_approval -> applied/rejected
--           quoted/pending -> expired | superseded.
--
-- NOTE: ALTER TABLE ADD COLUMN is not idempotent in SQLite; wrangler tracks
-- this migration as applied once. Apply BEFORE deploying code that reads
-- these columns.

ALTER TABLE orders ADD COLUMN delivery_pin_source TEXT NOT NULL DEFAULT 'gps';
ALTER TABLE orders ADD COLUMN delivery_accuracy_meters REAL NULL;
ALTER TABLE orders ADD COLUMN location_edit_count INTEGER NOT NULL DEFAULT 0;
ALTER TABLE orders ADD COLUMN last_location_edit_at INTEGER NULL;
ALTER TABLE orders ADD COLUMN delivered_distance_meters REAL NULL;
ALTER TABLE orders ADD COLUMN delivered_accuracy_meters REAL NULL;
ALTER TABLE orders ADD COLUMN geofence_override_by TEXT NULL;
ALTER TABLE orders ADD COLUMN geofence_override_reason TEXT NULL;
ALTER TABLE orders ADD COLUMN geofence_override_at INTEGER NULL;

CREATE TABLE IF NOT EXISTS order_location_changes (
  id TEXT PRIMARY KEY,
  order_id TEXT NOT NULL REFERENCES orders(id),
  customer_id TEXT NOT NULL,
  branch_id TEXT NOT NULL REFERENCES branches(id),
  status TEXT NOT NULL CHECK (status IN (
    'quoted', 'pending_branch_approval', 'applied',
    'rejected', 'expired', 'superseded'
  )),
  old_lat REAL NULL,
  old_lng REAL NULL,
  old_label TEXT NOT NULL DEFAULT '',
  old_area TEXT NOT NULL DEFAULT '',
  old_street TEXT NOT NULL DEFAULT '',
  old_landmark TEXT NOT NULL DEFAULT '',
  new_lat REAL NOT NULL,
  new_lng REAL NOT NULL,
  new_label TEXT NOT NULL DEFAULT '',
  new_area TEXT NOT NULL DEFAULT '',
  new_street TEXT NOT NULL DEFAULT '',
  new_landmark TEXT NOT NULL DEFAULT '',
  pin_source TEXT NOT NULL DEFAULT 'manual',
  old_distance_km REAL NOT NULL DEFAULT 0,
  new_distance_km REAL NOT NULL DEFAULT 0,
  branch_radius_km REAL NOT NULL DEFAULT 0,
  outside_zone INTEGER NOT NULL DEFAULT 0,
  requires_branch_approval INTEGER NOT NULL DEFAULT 0,
  old_delivery_fee_piasters INTEGER NOT NULL DEFAULT 0,
  new_delivery_fee_piasters INTEGER NOT NULL DEFAULT 0,
  extra_fee_piasters INTEGER NOT NULL DEFAULT 0,
  old_total_piasters INTEGER NOT NULL DEFAULT 0,
  new_total_piasters INTEGER NOT NULL DEFAULT 0,
  customer_confirmed_at INTEGER NULL,
  decided_by TEXT NULL,
  decided_by_role TEXT NULL,
  decision_reason TEXT NOT NULL DEFAULT '',
  expires_at INTEGER NOT NULL,
  applied_at INTEGER NULL,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_order_location_changes_order
  ON order_location_changes(order_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_order_location_changes_branch_status
  ON order_location_changes(branch_id, status, created_at DESC);
