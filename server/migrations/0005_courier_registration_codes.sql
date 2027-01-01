-- 0005_courier_registration_codes.sql
-- Courier first-time registration code (replaces SMS/WhatsApp identity OTP
-- for courier account creation): one 4-digit code per branch, shown in the
-- restaurant app to the owner / that branch's staff, renewed every 120
-- seconds and immediately after each successful use.
--
-- Storage: only an HMAC hash (comparison) + AES-GCM ciphertext (so the
-- authorised endpoint can display the current code) are kept. The plaintext
-- code is never stored, logged, audited or put in realtime payloads.
-- previous_code_hash lets the server answer COURIER_CODE_EXPIRED (instead of
-- "wrong code") when a courier submits the just-rotated code.
-- failed_attempts counts wrong guesses against the CURRENT code; at the
-- service threshold the code is rotated early (branch is never locked for
-- everyone). Per-identity lockout lives in courier_registration_attempts.
--
-- Idempotent-ish: IF NOT EXISTS everywhere, safe to re-run manually.
-- Wrangler still tracks it as applied once. Apply BEFORE deploying code
-- that requires courier codes, otherwise courier registration fails closed.

CREATE TABLE IF NOT EXISTS courier_registration_codes (
  branch_id TEXT PRIMARY KEY REFERENCES branches(id),
  code_hash TEXT NOT NULL,
  code_ciphertext TEXT NOT NULL,
  previous_code_hash TEXT NULL,
  previous_expires_at INTEGER NULL,
  expires_at INTEGER NOT NULL,
  created_at INTEGER NOT NULL,
  used_at INTEGER NULL,
  failed_attempts INTEGER NOT NULL DEFAULT 0,
  rotation_seq INTEGER NOT NULL DEFAULT 1,
  updated_at INTEGER NOT NULL
);

-- Guessing lockout keyed by hash(ip + phone + branch): raw phone/IP are not
-- stored. 5 failures lock that identity for 10 minutes; the branch code
-- itself stays usable by everyone else.
CREATE TABLE IF NOT EXISTS courier_registration_attempts (
  attempt_key TEXT PRIMARY KEY,
  branch_id TEXT NOT NULL REFERENCES branches(id),
  failed_attempts INTEGER NOT NULL DEFAULT 0,
  locked_until INTEGER NOT NULL DEFAULT 0,
  last_failed_at INTEGER NOT NULL DEFAULT 0,
  updated_at INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_courier_reg_attempts_branch
  ON courier_registration_attempts(branch_id, updated_at DESC);
CREATE INDEX IF NOT EXISTS idx_courier_reg_attempts_updated
  ON courier_registration_attempts(updated_at);
