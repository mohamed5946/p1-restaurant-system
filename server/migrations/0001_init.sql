-- 0001_init.sql: p1 Restaurant System Schema (D1 / SQLite compatible)
-- All monetary amounts are stored strictly in integer piasters (1 EGP = 100 piasters).

CREATE TABLE IF NOT EXISTS branches (
  id TEXT PRIMARY KEY,
  name_ar TEXT NOT NULL,
  name_en TEXT NOT NULL,
  address_ar TEXT NOT NULL,
  lat REAL NOT NULL,
  lng REAL NOT NULL,
  delivery_radius_km REAL NOT NULL DEFAULT 8.5,
  zones_json TEXT NOT NULL DEFAULT '[]',
  is_open INTEGER NOT NULL DEFAULT 1,
  max_active_orders INTEGER NOT NULL DEFAULT 25,
  prep_base_minutes INTEGER NOT NULL DEFAULT 14,
  delivery_fee_piasters INTEGER NOT NULL DEFAULT 2500,
  printer_ip TEXT NOT NULL DEFAULT '',
  printer_port INTEGER NOT NULL DEFAULT 9100,
  created_at INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS users (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  phone TEXT NOT NULL UNIQUE,
  role TEXT NOT NULL CHECK (role IN ('customer', 'branch_staff', 'courier', 'owner')),
  branch_id TEXT NULL REFERENCES branches(id),
  password_salt TEXT NOT NULL,
  password_hash TEXT NOT NULL,
  is_online INTEGER NOT NULL DEFAULT 1,
  lat REAL NULL,
  lng REAL NULL,
  verified_identity INTEGER NOT NULL DEFAULT 0,
  created_at INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS otp_challenges (
  phone TEXT NOT NULL,
  purpose TEXT NOT NULL,
  code_hash TEXT NOT NULL,
  attempts_left INTEGER NOT NULL DEFAULT 4,
  locked_until INTEGER NOT NULL DEFAULT 0,
  expires_at INTEGER NOT NULL,
  PRIMARY KEY (phone, purpose)
);

CREATE TABLE IF NOT EXISTS categories (
  id TEXT PRIMARY KEY,
  name_ar TEXT NOT NULL,
  name_en TEXT NOT NULL,
  icon_key TEXT NOT NULL,
  tint_hex TEXT NOT NULL,
  sort_order INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE IF NOT EXISTS menu_items (
  id TEXT PRIMARY KEY,
  category_id TEXT NOT NULL REFERENCES categories(id),
  name_ar TEXT NOT NULL,
  name_en TEXT NOT NULL,
  description_ar TEXT NOT NULL,
  description_en TEXT NOT NULL,
  base_price_piasters INTEGER NOT NULL CHECK (base_price_piasters >= 0),
  calories INTEGER NOT NULL DEFAULT 350,
  prep_minutes INTEGER NOT NULL DEFAULT 12,
  rating REAL NOT NULL DEFAULT 4.8,
  reviews_label TEXT NOT NULL DEFAULT '1.2k',
  image_url TEXT NOT NULL,
  for_you INTEGER NOT NULL DEFAULT 0,
  branch_only_id TEXT NULL REFERENCES branches(id),
  options_json TEXT NOT NULL DEFAULT '[]',
  is_active INTEGER NOT NULL DEFAULT 1
);

CREATE TABLE IF NOT EXISTS branch_item_overrides (
  branch_id TEXT NOT NULL REFERENCES branches(id),
  item_id TEXT NOT NULL REFERENCES menu_items(id),
  is_available INTEGER NOT NULL DEFAULT 1,
  override_price_piasters INTEGER NULL,
  pending_price_piasters INTEGER NULL,
  price_status TEXT NOT NULL DEFAULT 'none' CHECK (price_status IN ('none', 'pending', 'approved', 'rejected')),
  requested_by TEXT NULL,
  approved_by TEXT NULL,
  updated_at INTEGER NOT NULL,
  PRIMARY KEY (branch_id, item_id)
);

CREATE TABLE IF NOT EXISTS vouchers (
  code TEXT PRIMARY KEY,
  badge_ar TEXT NOT NULL,
  title_ar TEXT NOT NULL,
  subtitle_ar TEXT NOT NULL,
  discount_type TEXT NOT NULL CHECK (discount_type IN ('percent', 'free_delivery', 'fixed_piasters')),
  discount_value INTEGER NOT NULL,
  min_subtotal_piasters INTEGER NOT NULL DEFAULT 0,
  max_discount_piasters INTEGER NOT NULL DEFAULT 50000,
  is_active INTEGER NOT NULL DEFAULT 1
);

CREATE TABLE IF NOT EXISTS voucher_redemptions (
  customer_id TEXT NOT NULL,
  voucher_code TEXT NOT NULL,
  order_id TEXT NOT NULL,
  redeemed_at INTEGER NOT NULL,
  PRIMARY KEY (customer_id, voucher_code)
);

CREATE TABLE IF NOT EXISTS courier_settlements (
  id TEXT PRIMARY KEY,
  courier_id TEXT NOT NULL REFERENCES users(id),
  courier_name TEXT NOT NULL,
  orders_count INTEGER NOT NULL,
  collected_cash_piasters INTEGER NOT NULL,
  notes TEXT NOT NULL DEFAULT '',
  created_at INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS orders (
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
  delivery_lat REAL NULL,
  delivery_lng REAL NULL,
  status TEXT NOT NULL CHECK (status IN ('pending_acceptance', 'preparing', 'ready', 'out_for_delivery', 'delivered', 'cancelled')),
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
  settled_id TEXT NULL REFERENCES courier_settlements(id),
  receipt_printed_at INTEGER NULL,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL,
  UNIQUE (customer_id, idempotency_key)
);

CREATE TABLE IF NOT EXISTS order_items (
  id TEXT PRIMARY KEY,
  order_id TEXT NOT NULL REFERENCES orders(id),
  item_id TEXT NOT NULL,
  name_ar TEXT NOT NULL,
  mods_summary_ar TEXT NOT NULL,
  options_snapshot_json TEXT NOT NULL,
  unit_price_piasters INTEGER NOT NULL,
  qty INTEGER NOT NULL CHECK (qty > 0),
  line_total_piasters INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS order_audit_logs (
  id TEXT PRIMARY KEY,
  order_id TEXT NOT NULL REFERENCES orders(id),
  actor_id TEXT NULL,
  actor_role TEXT NOT NULL,
  action TEXT NOT NULL,
  from_status TEXT NULL,
  to_status TEXT NULL,
  from_branch_id TEXT NULL,
  to_branch_id TEXT NULL,
  reason TEXT NOT NULL,
  meta_json TEXT NOT NULL DEFAULT '{}',
  created_at INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS customer_notifications (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL REFERENCES users(id),
  order_id TEXT NULL,
  title_ar TEXT NOT NULL,
  body_ar TEXT NOT NULL,
  is_read INTEGER NOT NULL DEFAULT 0,
  created_at INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS rate_limits (
  bucket_key TEXT PRIMARY KEY,
  count INTEGER NOT NULL,
  window_start INTEGER NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_orders_branch_status ON orders(branch_id, status, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_orders_customer ON orders(customer_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_orders_status ON orders(status, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_orders_courier ON orders(courier_id, status);
CREATE INDEX IF NOT EXISTS idx_audit_order ON order_audit_logs(order_id, created_at ASC);
CREATE INDEX IF NOT EXISTS idx_notifications_user ON customer_notifications(user_id, created_at DESC);
