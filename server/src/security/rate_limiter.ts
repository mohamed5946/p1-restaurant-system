import type { IDatabaseAdapter } from '../contracts/database.ts';

export interface RateLimitDecision {
  readonly allowed: boolean;
  readonly remaining: number;
  readonly retryAfterSec: number;
}

export class SlidingWindowRateLimiter {
  private readonly db: IDatabaseAdapter;

  constructor(db: IDatabaseAdapter) {
    this.db = db;
  }

  async check(
    scope: string,
    subject: string,
    maxRequests: number,
    windowMs: number,
    nowMs: number = Date.now(),
  ): Promise<RateLimitDecision> {
    const key = `${scope}::${subject}`;
    const existing = await this.db.queryFirst<{ count: number; window_start: number }>(
      'SELECT count, window_start FROM rate_limits WHERE bucket_key = ?',
      [key],
    );

    if (!existing || nowMs - Number(existing.window_start) >= windowMs) {
      await this.db.execute(
        `INSERT INTO rate_limits (bucket_key, count, window_start)
         VALUES (?, 1, ?)
         ON CONFLICT(bucket_key) DO UPDATE SET count = 1, window_start = excluded.window_start`,
        [key, nowMs],
      );
      return { allowed: true, remaining: Math.max(0, maxRequests - 1), retryAfterSec: 0 };
    }

    const currentCount = Number(existing.count);
    if (currentCount >= maxRequests) {
      const elapsed = nowMs - Number(existing.window_start);
      const retryAfterSec = Math.max(1, Math.ceil((windowMs - elapsed) / 1000));
      return { allowed: false, remaining: 0, retryAfterSec };
    }

    await this.db.execute(
      'UPDATE rate_limits SET count = count + 1 WHERE bucket_key = ?',
      [key],
    );
    return {
      allowed: true,
      remaining: Math.max(0, maxRequests - (currentCount + 1)),
      retryAfterSec: 0,
    };
  }
}
