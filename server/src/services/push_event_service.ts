import type { IDatabaseAdapter } from '../contracts/database.ts';
import type { UserRecord, UserRole } from '../domain/types.ts';

export type RealtimeSoundKey =
  | 'urgent_order'
  | 'order_update'
  | 'ready_pickup'
  | 'alert_warning';

export interface RealtimeEventPayload {
  readonly eventType: string;
  readonly orderId?: string | null;
  readonly branchId?: string | null;
  readonly customerId?: string | null;
  readonly courierId?: string | null;
  readonly targetRoles: readonly UserRole[];
  readonly titleAr: string;
  readonly bodyAr: string;
  readonly soundKey?: RealtimeSoundKey;
  readonly nowMs?: number;
}

export interface FcmPushEnvConfig {
  readonly projectId?: string;
  readonly bearerAccessToken?: string;
}

/**
 * Push & Realtime Event Bus:
 * 1. Persists lightweight cursor-indexed events in `realtime_events` for SSE / instant delta feed
 *    (replaces wasteful full-payload polling on Cloudflare Workers free tier).
 * 2. Registers device FCM tokens in `push_device_tokens` and dispatches FCM HTTP v1 pushes
 *    automatically when `FCM_PROJECT_ID` + access token are configured in Worker secrets.
 */
export class PushEventService {
  private readonly db: IDatabaseAdapter;
  private readonly fcm?: FcmPushEnvConfig;

  constructor(db: IDatabaseAdapter, fcm?: FcmPushEnvConfig) {
    this.db = db;
    this.fcm = fcm;
  }

  async registerDeviceToken(params: {
    readonly user: UserRecord;
    readonly token: string;
    readonly platform?: string;
    readonly nowMs?: number;
  }): Promise<void> {
    const cleanToken = params.token.trim();
    if (cleanToken.length < 12 || cleanToken.length > 512) {
      throw new Error('رمز إشعارات الجهاز غير صالح');
    }
    const nowMs = params.nowMs ?? Date.now();
    await this.db.execute(
      `INSERT INTO push_device_tokens (token, user_id, role, branch_id, platform, updated_at)
       VALUES (?, ?, ?, ?, ?, ?)
       ON CONFLICT(token) DO UPDATE SET
         user_id = excluded.user_id,
         role = excluded.role,
         branch_id = excluded.branch_id,
         platform = excluded.platform,
         updated_at = excluded.updated_at`,
      [
        cleanToken,
        params.user.id,
        params.user.role,
        params.user.branchId,
        (params.platform ?? 'android').trim().slice(0, 24),
        nowMs,
      ],
    );
  }

  async emit(event: RealtimeEventPayload): Promise<void> {
    const nowMs = event.nowMs ?? Date.now();
    const sound = event.soundKey ?? 'order_update';
    await this.db.execute(
      `INSERT INTO realtime_events (
         event_type, order_id, branch_id, customer_id, courier_id,
         target_roles_json, title_ar, body_ar, sound_key, created_at
       ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      [
        event.eventType,
        event.orderId ?? null,
        event.branchId ?? null,
        event.customerId ?? null,
        event.courierId ?? null,
        JSON.stringify(event.targetRoles),
        event.titleAr,
        event.bodyAr,
        sound,
        nowMs,
      ],
    );

    // Opportunistic housekeeping: keep only latest 500 events so D1 storage stays tiny
    await this.db.execute(
      `DELETE FROM realtime_events
       WHERE seq < COALESCE((SELECT MAX(seq) - 500 FROM realtime_events), 0)`,
    );

    if (this.fcm?.projectId && this.fcm?.bearerAccessToken) {
      await this.dispatchFcmIfConfigured(event).catch(() => {});
    }
  }

  async listEventsForUser(params: {
    readonly viewer: UserRecord;
    readonly sinceSeq: number;
    readonly limit?: number;
  }): Promise<{
    readonly latestSeq: number;
    readonly events: Array<Record<string, unknown>>;
  }> {
    const headRow = await this.db.queryFirst<{ max_seq: number | null }>(
      'SELECT MAX(seq) AS max_seq FROM realtime_events',
    );
    const latestSeq = Number(headRow?.max_seq ?? 0);

    if (params.sinceSeq >= latestSeq) {
      return { latestSeq, events: [] };
    }

    const rows = await this.db.queryAll<Record<string, unknown>>(
      `SELECT * FROM realtime_events
       WHERE seq > ?
       ORDER BY seq ASC
       LIMIT ?`,
      [Math.max(0, Math.floor(params.sinceSeq)), Math.min(100, params.limit ?? 40)],
    );

    const filtered = rows.filter((r) => this.isVisibleToViewer(r, params.viewer));
    return {
      latestSeq,
      events: filtered.map((r) => ({
        seq: Number(r.seq),
        eventType: String(r.event_type),
        orderId: r.order_id ? String(r.order_id) : null,
        branchId: r.branch_id ? String(r.branch_id) : null,
        titleAr: String(r.title_ar),
        bodyAr: String(r.body_ar),
        soundKey: String(r.sound_key ?? 'order_update'),
        createdAt: Number(r.created_at),
      })),
    };
  }

  private isVisibleToViewer(row: Record<string, unknown>, viewer: UserRecord): boolean {
    const roles = JSON.parse(String(row.target_roles_json || '[]')) as UserRole[];
    if (!roles.includes(viewer.role)) return false;

    if (viewer.role === 'owner') return true;
    if (viewer.role === 'customer') {
      return String(row.customer_id ?? '') === viewer.id;
    }
    if (viewer.role === 'branch_staff') {
      return Boolean(viewer.branchId && row.branch_id && String(row.branch_id) === viewer.branchId);
    }
    if (viewer.role === 'courier') {
      if (!viewer.isOnline && !row.courier_id) return false;
      if (row.courier_id) {
        return String(row.courier_id) === viewer.id;
      }
      return true;
    }
    return false;
  }

  private async dispatchFcmIfConfigured(event: RealtimeEventPayload): Promise<void> {
    if (!this.fcm?.projectId || !this.fcm?.bearerAccessToken) return;

    const tokensRows = await this.db.queryAll<{
      token: string;
      user_id: string;
      role: UserRole;
      branch_id: string | null;
    }>('SELECT token, user_id, role, branch_id FROM push_device_tokens');

    const targets = tokensRows.filter((t) => {
      if (!event.targetRoles.includes(t.role)) return false;
      if (t.role === 'owner') return true;
      if (t.role === 'customer') return t.user_id === event.customerId;
      if (t.role === 'branch_staff') return Boolean(t.branch_id && event.branchId && t.branch_id === event.branchId);
      if (t.role === 'courier') return !event.courierId || t.user_id === event.courierId;
      return false;
    });

    const endpoint = `https://fcm.googleapis.com/v1/projects/${this.fcm.projectId}/messages:send`;
    for (const target of targets) {
      await fetch(endpoint, {
        method: 'POST',
        headers: {
          Authorization: `Bearer ${this.fcm.bearerAccessToken}`,
          'Content-Type': 'application/json',
        },
        body: JSON.stringify({
          message: {
            token: target.token,
            notification: {
              title: event.titleAr,
              body: event.bodyAr,
            },
            data: {
              eventType: event.eventType,
              orderId: event.orderId ?? '',
              branchId: event.branchId ?? '',
              soundKey: event.soundKey ?? 'order_update',
            },
          },
        }),
      });
    }
  }
}
