import type { IDatabaseAdapter } from '../contracts/database.ts';

/**
 * Unified audit log for sensitive/admin/OTP/auth actions (migration 0004:
 * `audit_log`). Writes are best-effort: if the table is not migrated yet the
 * request must not fail, but the miss is logged (action name only, no data).
 * Meta must never contain secrets, OTP codes, passwords or tokens — callers
 * pass ids/counts/flags only; known-sensitive keys are stripped defensively.
 */

const SENSITIVE_KEY = /(password|secret|token|otp|code|pin|authorization|key)/i;

function sanitizeMeta(meta: Record<string, unknown>): Record<string, unknown> {
  const out: Record<string, unknown> = {};
  for (const [k, v] of Object.entries(meta)) {
    if (SENSITIVE_KEY.test(k)) continue;
    if (typeof v === 'string') out[k] = v.slice(0, 200);
    else if (typeof v === 'number' || typeof v === 'boolean' || v === null) out[k] = v;
  }
  return out;
}

export interface AuditEntry {
  readonly actorId?: string | null;
  readonly actorRole?: string | null;
  readonly action: string;
  readonly targetType?: string | null;
  readonly targetId?: string | null;
  readonly branchId?: string | null;
  readonly ip?: string | null;
  readonly meta?: Record<string, unknown>;
  readonly nowMs?: number;
}

export class AuditService {
  private readonly db: IDatabaseAdapter;

  constructor(db: IDatabaseAdapter) {
    this.db = db;
  }

  async record(entry: AuditEntry): Promise<void> {
    try {
      await this.db.execute(
        `INSERT INTO audit_log (
           id, actor_id, actor_role, action, target_type, target_id,
           branch_id, ip, meta_json, created_at
         ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
        [
          `aud_${crypto.randomUUID()}`,
          entry.actorId ?? null,
          entry.actorRole ?? null,
          entry.action.slice(0, 80),
          entry.targetType ?? null,
          entry.targetId ?? null,
          entry.branchId ?? null,
          entry.ip ?? null,
          JSON.stringify(sanitizeMeta(entry.meta ?? {})),
          entry.nowMs ?? Date.now(),
        ],
      );
    } catch {
      console.log(JSON.stringify({ level: 'warn', code: 'AUDIT_WRITE_FAILED', action: entry.action }));
    }
  }
}
