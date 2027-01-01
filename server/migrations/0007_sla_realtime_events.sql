-- 0007_sla_realtime_events.sql
-- 10-minute branch approval window + stop-ringing realtime events.
--
-- realtime_events.data_json: small structured payload for clients
-- ({orderStatus, acceptDeadlineAt, ...}) so every device can stop ringing
-- immediately on accept/reject/expire/cancel/ready/claimed without a
-- refetch. Never contains PIN, phone or coordinates.
--
-- orders.accept_expired_notified_at: set once when the approval-window
-- expiry event (order_acceptance_expired) is emitted for the current
-- branch assignment; reset on branch transfer so the new branch gets its
-- own expiry event.
--
-- NOTE: ALTER TABLE ADD COLUMN is not idempotent in SQLite; wrangler tracks
-- this migration as applied once.

ALTER TABLE realtime_events ADD COLUMN data_json TEXT NOT NULL DEFAULT '{}';
ALTER TABLE orders ADD COLUMN accept_expired_notified_at INTEGER NULL;
