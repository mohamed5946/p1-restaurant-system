-- 0003_qadora_production_upgrade.sql
-- Upgrades schema for Qadora identity, full product/options management, per-branch choice overrides,
-- atomic cancel before branch accept, failed delivery & branch return confirmation, OTP session enforcement,
-- media storage (D1 fallback + R2 key support), and push/realtime event stream.

PRAGMA foreign_keys = OFF;

-- 1. Upgrade users table with server-enforced OTP verification window
ALTER TABLE users ADD COLUMN verified_until INTEGER NOT NULL DEFAULT 0;

-- 2. Upgrade menu_items with display ordering and ingredients/details
ALTER TABLE menu_items ADD COLUMN ingredients_ar TEXT NOT NULL DEFAULT '';
ALTER TABLE menu_items ADD COLUMN sort_order INTEGER NOT NULL DEFAULT 0;

-- 3. Per-branch individual option/add-on availability overrides
CREATE TABLE IF NOT EXISTS branch_choice_overrides (
  branch_id TEXT NOT NULL REFERENCES branches(id),
  item_id TEXT NOT NULL REFERENCES menu_items(id),
  choice_id TEXT NOT NULL,
  is_available INTEGER NOT NULL DEFAULT 1,
  updated_at INTEGER NOT NULL,
  PRIMARY KEY (branch_id, item_id, choice_id)
);

-- 4. Stored product media assets (serves WebP/JPEG/PNG directly or tracks Cloudflare R2 object keys)
CREATE TABLE IF NOT EXISTS media_assets (
  id TEXT PRIMARY KEY,
  mime_type TEXT NOT NULL,
  size_bytes INTEGER NOT NULL,
  storage_backend TEXT NOT NULL DEFAULT 'sql' CHECK (storage_backend IN ('sql', 'r2')),
  r2_key TEXT NULL,
  data_base64 TEXT NULL,
  uploaded_by TEXT NULL,
  created_at INTEGER NOT NULL
);

-- 5. Recreate orders table to expand status CHECK constraint for failed delivery & branch return lifecycle
CREATE TABLE IF NOT EXISTS orders_v2 (
  id TEXT PRIMARY KEY,
  order_number TEXT NOT NULL UNIQUE,
  customer_id TEXT NOT NULL REFERENCES users(id),
  customer_name TEXT NOT NULL,
  customer_phone TEXT NOT NULL,
  idempotency_key TEXT NOT NULL,
  branch_id TEXT NOT NULL REFERENCES branches(id),
  routed_automatically INTEGER NOT NULL DEFAULT 1,
  routing_reason TEXT NOT NULL,
  distance_km REAL NOT NULL DEFAULT 0,
  eta_minutes INTEGER NOT NULL,
  delivery_label TEXT NOT NULL,
  delivery_street TEXT NOT NULL,
  delivery_area TEXT NOT NULL,
  delivery_landmark TEXT NOT NULL DEFAULT '',
  delivery_lat REAL NULL,
  delivery_lng REAL NULL,
  status TEXT NOT NULL CHECK (
    status IN (
      'pending_acceptance',
      'preparing',
      'ready',
      'out_for_delivery',
      'delivered',
      'cancelled',
      'returning_to_branch',
      'returned_to_branch'
    )
  ),
  subtotal_piasters INTEGER NOT NULL,
  discount_piasters INTEGER NOT NULL DEFAULT 0,
  delivery_fee_piasters INTEGER NOT NULL DEFAULT 0,
  total_piasters INTEGER NOT NULL,
  voucher_code TEXT NULL,
  payment_method TEXT NOT NULL DEFAULT 'cod',
  customer_note TEXT NOT NULL DEFAULT '',
  delivery_pin TEXT NOT NULL,
  courier_id TEXT NULL REFERENCES users(id),
  courier_name TEXT NULL,
  courier_phone TEXT NULL,
  accepted_by TEXT NULL,
  accept_deadline_at INTEGER NOT NULL,
  accepted_at INTEGER NULL,
  ready_at INTEGER NULL,
  picked_up_at INTEGER NULL,
  delivered_at INTEGER NULL,
  cancelled_at INTEGER NULL,
  cancelled_by_role TEXT NULL,
  cancel_reason TEXT NOT NULL DEFAULT '',
  failure_reason TEXT NOT NULL DEFAULT '',
  failure_note TEXT NOT NULL DEFAULT '',
  failed_at INTEGER NULL,
  returned_confirmed_at INTEGER NULL,
  returned_confirmed_by TEXT NULL,
  settled_id TEXT NULL REFERENCES courier_settlements(id),
  receipt_printed_at INTEGER NULL,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL,
  UNIQUE (customer_id, idempotency_key)
);

INSERT INTO orders_v2 (
  id, order_number, customer_id, customer_name, customer_phone,
  idempotency_key, branch_id, routed_automatically, routing_reason,
  distance_km, eta_minutes, delivery_label, delivery_street, delivery_area,
  delivery_lat, delivery_lng, status, subtotal_piasters, discount_piasters,
  delivery_fee_piasters, total_piasters, voucher_code, payment_method,
  customer_note, delivery_pin, courier_id, courier_name, courier_phone,
  accepted_by, accept_deadline_at, accepted_at, ready_at, picked_up_at,
  delivered_at, settled_id, receipt_printed_at, created_at, updated_at
)
SELECT
  id, order_number, customer_id, customer_name, customer_phone,
  idempotency_key, branch_id, routed_automatically, routing_reason,
  distance_km, eta_minutes, delivery_label, delivery_street, delivery_area,
  delivery_lat, delivery_lng, status, subtotal_piasters, discount_piasters,
  delivery_fee_piasters, total_piasters, voucher_code, payment_method,
  customer_note, delivery_pin, courier_id, courier_name, courier_phone,
  accepted_by, accept_deadline_at, accepted_at, ready_at, picked_up_at,
  delivered_at, settled_id, receipt_printed_at, created_at, updated_at
FROM orders;

DROP TABLE orders;
ALTER TABLE orders_v2 RENAME TO orders;

CREATE INDEX IF NOT EXISTS idx_orders_branch_status ON orders(branch_id, status, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_orders_customer ON orders(customer_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_orders_status ON orders(status, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_orders_courier ON orders(courier_id, status);

-- 6. Upgrade order_items snapshot to preserve product image and per-item note immutably
ALTER TABLE order_items ADD COLUMN image_url_snapshot TEXT NOT NULL DEFAULT '';
ALTER TABLE order_items ADD COLUMN item_note TEXT NOT NULL DEFAULT '';

-- 7. Push device tokens (for FCM HTTP v1 dispatch) & realtime event cursor feed
CREATE TABLE IF NOT EXISTS push_device_tokens (
  token TEXT PRIMARY KEY,
  user_id TEXT NOT NULL REFERENCES users(id),
  role TEXT NOT NULL,
  branch_id TEXT NULL,
  platform TEXT NOT NULL DEFAULT 'android',
  updated_at INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS realtime_events (
  seq INTEGER PRIMARY KEY AUTOINCREMENT,
  event_type TEXT NOT NULL,
  order_id TEXT NULL,
  branch_id TEXT NULL,
  customer_id TEXT NULL,
  courier_id TEXT NULL,
  target_roles_json TEXT NOT NULL DEFAULT '[]',
  title_ar TEXT NOT NULL,
  body_ar TEXT NOT NULL,
  sound_key TEXT NOT NULL DEFAULT 'default',
  created_at INTEGER NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_realtime_events_seq ON realtime_events(seq DESC);

-- 8. Ensure Qadora base categories exist and purge legacy demo data if unreferenced.
-- No promo vouchers are seeded: real offers require explicit owner approval.
DELETE FROM branch_item_overrides WHERE item_id IN (
  'double-classic', 'mushroom-swiss', 'crispy-chicken', 'spicy-broast-box',
  'ribeye-steak', 'mixed-kofta-grill', 'fries-box', 'coleslaw-cup',
  'choco-donut', 'fresh-lemon-mint', 'nasr-family-feast', 'korba-smoked-brisket'
);
DELETE FROM menu_items WHERE id IN (
  'double-classic', 'mushroom-swiss', 'crispy-chicken', 'spicy-broast-box',
  'ribeye-steak', 'mixed-kofta-grill', 'fries-box', 'coleslaw-cup',
  'choco-donut', 'fresh-lemon-mint', 'nasr-family-feast', 'korba-smoked-brisket'
);
DELETE FROM categories WHERE id IN ('burger', 'chicken', 'grill', 'sides', 'dessert', 'drinks')
  AND NOT EXISTS (SELECT 1 FROM menu_items m WHERE m.category_id = categories.id);

DELETE FROM users WHERE phone IN ('01000000001', '01000000002', '01000000003', '01000000004', '01000000005')
  AND NOT EXISTS (SELECT 1 FROM orders o WHERE o.customer_id = users.id OR o.courier_id = users.id);

DELETE FROM branches WHERE id IN ('br_nasr', 'br_helio')
  AND NOT EXISTS (SELECT 1 FROM orders o WHERE o.branch_id = branches.id)
  AND NOT EXISTS (SELECT 1 FROM users u WHERE u.branch_id = branches.id);

DELETE FROM vouchers WHERE code IN ('SAVE15', 'FREE30', 'FOODIE30', 'QADORA15', 'FREEDEL');

INSERT OR IGNORE INTO categories (id, name_ar, name_en, icon_key, tint_hex, sort_order) VALUES
('koshary', 'كشري', 'Koshary', 'koshary', '#5E2299', 1),
('tagine', 'طواجن', 'Tagines', 'tagine', '#EA9508', 2),
('crepe', 'كريبات', 'Crepes', 'crepe', '#FAAE09', 3),
('pizza', 'بيتزا', 'Pizza', 'pizza', '#342F50', 4);

PRAGMA foreign_keys = ON;
