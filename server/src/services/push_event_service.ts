import type { IDatabaseAdapter } from '../contracts/database.ts';
import type { UserRecord, UserRole } from '../domain/types.ts';
import { FcmService, type FcmConfig, type FetchFn } from './fcm_service.ts';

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
  /**
   * Small structured payload for stop-ringing/state sync on every device
   * (e.g. {orderStatus, acceptDeadlineAt}). Never PIN/phone/coordinates.
   */
  readonly data?: Record<string, unknown>;
  readonly nowMs?: number;
}

/** @deprecated Use FcmConfig from fcm_service.ts. Kept for compatibility. */
export type FcmPushEnvConfig = FcmConfig;

/** Minimal viewer identity used for event visibility (WS attachment / feed). */
export interface EventViewer {
  readonly id: string;
  readonly role: UserRole;
  readonly branchId: string | null;
  readonly isOnline: boolean;
}

export interface StoredRealtimeEvent {
  readonly seq: number;
  readonly eventType: string;
  readonly orderId: string | null;
  readonly branchId: string | null;
  readonly customerId: string | null;
  readonly courierId: string | null;
  readonly targetRoles: readonly UserRole[];
  readonly titleAr: string;
  readonly bodyAr: string;
  readonly soundKey: string;
  readonly data: Record<string, unknown>;
  readonly createdAt: number;
}

/** Wire shape sent to clients (feed + WebSocket). Never includes phone/PIN. */
export function toClientEvent(event: StoredRealtimeEvent): Record<string, unknown> {
  return {
    seq: event.seq,
    eventType: event.eventType,
    orderId: event.orderId,
    branchId: event.branchId,
    titleAr: event.titleAr,
    bodyAr: event.bodyAr,
    soundKey: event.soundKey,
    data: event.data ?? {},
    createdAt: event.createdAt,
  };
}

export function rowToStoredEvent(row: Record<string, unknown>): StoredRealtimeEvent {
  let roles: UserRole[] = [];
  try {
    roles = JSON.parse(String(row.target_roles_json || '[]')) as UserRole[];
  } catch {
    roles = [];
  }
  let data: Record<string, unknown> = {};
  try {
    const parsed = JSON.parse(String(row.data_json || '{}')) as unknown;
    if (parsed && typeof parsed === 'object' && !Array.isArray(parsed)) {
      data = parsed as Record<string, unknown>;
    }
  } catch {
    data = {};
  }
  return {
    seq: Number(row.seq),
    eventType: String(row.event_type),
    orderId: row.order_id ? String(row.order_id) : null,
    branchId: row.branch_id ? String(row.branch_id) : null,
    customerId: row.customer_id ? String(row.customer_id) : null,
    courierId: row.courier_id ? String(row.courier_id) : null,
    targetRoles: roles,
    titleAr: String(row.title_ar),
    bodyAr: String(row.body_ar),
    soundKey: String(row.sound_key ?? 'order_update'),
    data,
    createdAt: Number(row.created_at),
  };
}

/**
 * Single source of truth for who may receive an event. Used by the feed,
 * the WebSocket hub catch-up/live fan-out, and FCM targeting.
 * Fail-closed: branch staff without a branch, customers who do not own the
 * order, and offline couriers (for unassigned ready events) get nothing.
 */
export function isEventVisibleToViewer(
  event: Pick<StoredRealtimeEvent, 'targetRoles' | 'branchId' | 'customerId' | 'courierId'>,
  viewer: EventViewer,
): boolean {
  if (!event.targetRoles.includes(viewer.role)) return false;
  if (viewer.role === 'owner') return true;
  if (viewer.role === 'customer') {
    return Boolean(event.customerId) && event.customerId === viewer.id;
  }
  if (viewer.role === 'branch_staff') {
    return Boolean(viewer.branchId && event.branchId && event.branchId === viewer.branchId);
  }
  if (viewer.role === 'courier') {
    if (event.courierId) return event.courierId === viewer.id;
    return viewer.isOnline;
  }
  return false;
}

/** Publisher into the Durable Object hub (injected by worker.ts). */
export interface RealtimePublisher {
  publish(event: StoredRealtimeEvent): Promise<void>;
}

export interface PushEventServiceOptions {
  readonly fcm?: FcmConfig;
  readonly fetchFn?: FetchFn;
  readonly realtimePublisher?: RealtimePublisher;
  /**
   * Worker ExecutionContext.waitUntil: when provided, live/FCM fan-out runs
   * after the response so order creation never waits on push delivery.
   * The D1 event insert itself is always awaited (source of truth).
   */
  readonly waitUntil?: (promise: Promise<unknown>) => void;
}

/**
 * Push & Realtime Event Bus:
 * 1. Persists cursor-indexed events in `realtime_events` (catch-up feed).
 * 2. Publishes live to the Durable Object WebSocket hub (server push, no polling).
 * 3. Dispatches FCM HTTP v1 background pushes when configured, deleting
 *    dead registration tokens reported by FCM.
 */
export class PushEventService {
  private readonly db: IDatabaseAdapter;
  private readonly fcm: FcmService;
  private readonly realtimePublisher?: RealtimePublisher;
  private readonly waitUntil?: (promise: Promise<unknown>) => void;

  constructor(db: IDatabaseAdapter, options: PushEventServiceOptions | FcmConfig = {}) {
    this.db = db;
    // Back-compat: old callers passed a bare FcmConfig as the 2nd argument.
    const opts: PushEventServiceOptions =
      'projectId' in options || 'bearerAccessToken' in options
        ? { fcm: options as FcmConfig }
        : (options as PushEventServiceOptions);
    this.fcm = new FcmService(opts.fcm ?? {}, opts.fetchFn);
    this.realtimePublisher = opts.realtimePublisher;
    this.waitUntil = opts.waitUntil;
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

  /** Remove one of the caller's own tokens (logout / token rotation). */
  async unregisterDeviceToken(params: {
    readonly user: UserRecord;
    readonly token: string;
  }): Promise<boolean> {
    const res = await this.db.execute(
      'DELETE FROM push_device_tokens WHERE token = ? AND user_id = ?',
      [params.token.trim(), params.user.id],
    );
    return res.changes > 0;
  }

  /** Atomically replace an old token with the refreshed one for this user. */
  async refreshDeviceToken(params: {
    readonly user: UserRecord;
    readonly oldToken?: string;
    readonly newToken: string;
    readonly platform?: string;
    readonly nowMs?: number;
  }): Promise<void> {
    await this.registerDeviceToken({
      user: params.user,
      token: params.newToken,
      platform: params.platform,
      nowMs: params.nowMs,
    });
    if (params.oldToken && params.oldToken.trim() !== params.newToken.trim()) {
      await this.unregisterDeviceToken({ user: params.user, token: params.oldToken });
    }
  }

  async emit(event: RealtimeEventPayload): Promise<StoredRealtimeEvent> {
    const nowMs = event.nowMs ?? Date.now();
    const sound = event.soundKey ?? 'order_update';
    const inserted = await this.db.queryFirst<{ seq: number }>(
      `INSERT INTO realtime_events (
         event_type, order_id, branch_id, customer_id, courier_id,
         target_roles_json, title_ar, body_ar, sound_key, data_json, created_at
       ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
       RETURNING seq`,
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
        JSON.stringify(event.data ?? {}),
        nowMs,
      ],
    );
    const stored: StoredRealtimeEvent = {
      seq: Number(inserted?.seq ?? 0),
      eventType: event.eventType,
      orderId: event.orderId ?? null,
      branchId: event.branchId ?? null,
      customerId: event.customerId ?? null,
      courierId: event.courierId ?? null,
      targetRoles: event.targetRoles,
      titleAr: event.titleAr,
      bodyAr: event.bodyAr,
      soundKey: sound,
      data: event.data ?? {},
      createdAt: nowMs,
    };

    // Retention: keep latest ~1000 events; cheap indexed delete, only when
    // the table has clearly grown past the window (seq modulo gate).
    if (stored.seq > 0 && stored.seq % 50 === 0) {
      await this.db
        .execute(
          `DELETE FROM realtime_events
           WHERE seq < COALESCE((SELECT MAX(seq) - 1000 FROM realtime_events), 0)`,
        )
        .catch(() => {});
    }

    // Live WebSocket fan-out and background FCM run in parallel; neither may
    // fail or (when waitUntil exists) delay the order operation.
    const fanOut = Promise.allSettled([
      this.realtimePublisher ? this.realtimePublisher.publish(stored) : Promise.resolve(),
      this.fcm.configured ? this.dispatchFcm(stored) : Promise.resolve(),
    ]);
    if (this.waitUntil) this.waitUntil(fanOut);
    else await fanOut;
    return stored;
  }

  async listEventsForUser(params: {
    readonly viewer: UserRecord;
    readonly sinceSeq: number;
    readonly limit?: number;
  }): Promise<{
    readonly latestSeq: number;
    readonly events: Array<Record<string, unknown>>;
  }> {
    const since = Math.max(0, Math.floor(params.sinceSeq) || 0);
    const rows = await this.db.queryAll<Record<string, unknown>>(
      `SELECT * FROM realtime_events
       WHERE seq > ?
       ORDER BY seq ASC
       LIMIT ?`,
      [since, Math.min(200, Math.max(1, params.limit ?? 100))],
    );
    let latestSeq = since;
    if (rows.length > 0) {
      latestSeq = Number(rows[rows.length - 1].seq);
      // If we returned a full page there may be more; report the true head so
      // the client knows to page again immediately.
      if (rows.length >= Math.min(200, Math.max(1, params.limit ?? 100))) {
        const head = await this.db.queryFirst<{ max_seq: number | null }>(
          'SELECT MAX(seq) AS max_seq FROM realtime_events',
        );
        latestSeq = Math.max(latestSeq, Number(head?.max_seq ?? latestSeq));
      }
    } else {
      const head = await this.db.queryFirst<{ max_seq: number | null }>(
        'SELECT MAX(seq) AS max_seq FROM realtime_events',
      );
      latestSeq = Math.max(since, Number(head?.max_seq ?? 0));
    }
    const viewer: EventViewer = {
      id: params.viewer.id,
      role: params.viewer.role,
      branchId: params.viewer.branchId,
      isOnline: params.viewer.isOnline,
    };
    return {
      latestSeq,
      events: rows
        .map(rowToStoredEvent)
        .filter((e) => isEventVisibleToViewer(e, viewer))
        .map(toClientEvent),
    };
  }

  private async dispatchFcm(event: StoredRealtimeEvent): Promise<void> {
    // Targeted query instead of scanning every token: role filter in SQL,
    // ownership/branch/online rules in the shared visibility function.
    const rolePlaceholders = event.targetRoles.map(() => '?').join(', ');
    if (event.targetRoles.length === 0) return;
    const rows = await this.db.queryAll<{
      token: string;
      user_id: string;
      role: UserRole;
      branch_id: string | null;
      is_online: number | null;
    }>(
      `SELECT t.token, t.user_id, t.role, t.branch_id, u.is_online
       FROM push_device_tokens t
       LEFT JOIN users u ON u.id = t.user_id
       WHERE t.role IN (${rolePlaceholders})`,
      [...event.targetRoles],
    );
    const targets = rows.filter((t) =>
      isEventVisibleToViewer(event, {
        id: t.user_id,
        role: t.role,
        branchId: t.branch_id,
        isOnline: Number(t.is_online ?? 0) === 1,
      }),
    );

    const CONCURRENCY = 10;
    for (let i = 0; i < targets.length; i += CONCURRENCY) {
      const chunk = targets.slice(i, i + CONCURRENCY);
      const results = await Promise.all(
        chunk.map(async (target) => ({
          target,
          result: await this.fcm.send({
            token: target.token,
            titleAr: event.titleAr,
            bodyAr: event.bodyAr,
            eventType: event.eventType,
            orderId: event.orderId,
            branchId: event.branchId,
            soundKey: event.soundKey,
            seq: event.seq,
            orderStatus:
              typeof event.data?.orderStatus === 'string' ? event.data.orderStatus : undefined,
            acceptDeadlineAt:
              typeof event.data?.acceptDeadlineAt === 'number'
                ? event.data.acceptDeadlineAt
                : undefined,
          }),
        })),
      );
      const dead = results.filter((r) => r.result.invalidToken).map((r) => r.target.token);
      if (dead.length > 0) {
        const placeholders = dead.map(() => '?').join(', ');
        await this.db
          .execute(`DELETE FROM push_device_tokens WHERE token IN (${placeholders})`, dead)
          .catch(() => {});
      }
    }
  }
}
