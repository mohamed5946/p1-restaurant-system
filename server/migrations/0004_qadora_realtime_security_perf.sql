-- 0004_qadora_realtime_security_perf.sql
-- Server-push update: unified audit log, reverse-WhatsApp OTP challenges,
-- and indexes for dashboard/menu/staff/orders/realtime hot paths.
-- Backward compatible: no existing table is altered or dropped; new code
-- degrades gracefully (audit best-effort) if deployed before this migration,
-- except reverse-WhatsApp endpoints which require otp_reverse_challenges.
-- Idempotent-ish: every statement uses IF NOT EXISTS, so re-running the file
-- manually is safe. Wrangler still tracks it as applied once.

-- 1. Unified audit log for sensitive/admin/OTP/auth actions.
--    meta_json must never contain secrets, OTP codes, passwords or tokens.
CREATE TABLE IF NOT EXISTS audit_log (
  id TEXT PRIMARY KEY,
  actor_id TEXT NULL,
  actor_role TEXT NULL,
  action TEXT NOT NULL,
  target_type TEXT NULL,
  target_id TEXT NULL,
  branch_id TEXT NULL,
  ip TEXT NULL,
  meta_json TEXT NOT NULL DEFAULT '{}',
  created_at INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_audit_log_created ON audit_log(created_at DESC);
CREATE INDEX IF NOT EXISTS idx_audit_log_actor ON audit_log(actor_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_audit_log_action ON audit_log(action, created_at DESC);

-- 2. Reverse-WhatsApp OTP: user sends the shown code from their own number
--    to the restaurant number; inbound confirmation verifies ownership.
CREATE TABLE IF NOT EXISTS otp_reverse_challenges (
  id TEXT PRIMARY KEY,
  phone TEXT NOT NULL,
  purpose TEXT NOT NULL,
  code_hash TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'pending'
    CHECK (status IN ('pending', 'confirmed', 'expired')),
  attempts_left INTEGER NOT NULL DEFAULT 5,
  locked_until INTEGER NOT NULL DEFAULT 0,
  expires_at INTEGER NOT NULL,
  created_at INTEGER NOT NULL,
  confirmed_at INTEGER NULL
);
CREATE INDEX IF NOT EXISTS idx_otp_reverse_phone
  ON otp_reverse_challenges(phone, purpose, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_otp_reverse_expiry
  ON otp_reverse_challenges(status, expires_at);

-- 3. Performance indexes (dashboard / orders / menu / staff / realtime).
-- Overdue-accept sweep + dashboard overdue list.
CREATE INDEX IF NOT EXISTS idx_orders_pending_deadline
  ON orders(status, accept_deadline_at);
-- Dashboard day totals and branch sales grouping.
CREATE INDEX IF NOT EXISTS idx_orders_created_status
  ON orders(created_at, status);
CREATE INDEX IF NOT EXISTS idx_orders_branch_created
  ON orders(branch_id, created_at DESC);
-- Courier cash summary (delivered + unsettled) and ready list ordering.
CREATE INDEX IF NOT EXISTS idx_orders_courier_delivered
  ON orders(courier_id, status, settled_id, delivered_at DESC);
CREATE INDEX IF NOT EXISTS idx_orders_ready_at
  ON orders(status, ready_at ASC);
-- Order items batch fetch by many order ids.
CREATE INDEX IF NOT EXISTS idx_order_items_order
  ON order_items(order_id, id);
-- Menu listing order + admin list.
CREATE INDEX IF NOT EXISTS idx_menu_items_active_sort
  ON menu_items(is_active, sort_order ASC, id ASC);
CREATE INDEX IF NOT EXISTS idx_menu_items_category
  ON menu_items(category_id, sort_order ASC);
-- Staff list + courier online checks.
CREATE INDEX IF NOT EXISTS idx_users_role_branch
  ON users(role, branch_id);
-- FCM targeting by role and dead-token cleanup; token refresh by user.
CREATE INDEX IF NOT EXISTS idx_push_tokens_role
  ON push_device_tokens(role, branch_id);
CREATE INDEX IF NOT EXISTS idx_push_tokens_user
  ON push_device_tokens(user_id);
-- Realtime catch-up/retention and rate-limit housekeeping.
CREATE INDEX IF NOT EXISTS idx_realtime_events_created
  ON realtime_events(created_at);
CREATE INDEX IF NOT EXISTS idx_rate_limits_window
  ON rate_limits(window_start);
CREATE INDEX IF NOT EXISTS idx_otp_challenges_expiry
  ON otp_challenges(expires_at);
CREATE INDEX IF NOT EXISTS idx_order_audit_created
  ON order_audit_logs(created_at DESC);
