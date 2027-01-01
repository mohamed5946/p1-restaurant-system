import { D1DatabaseAdapter, type D1DatabaseLike } from '../adapters/d1_adapter.ts';
import type { UserRole } from '../domain/types.ts';
import {
  isEventVisibleToViewer,
  rowToStoredEvent,
  toClientEvent,
  type EventViewer,
  type StoredRealtimeEvent,
} from './push_event_service.ts';

/**
 * Durable Object WebSocket hub (SQLite-backed class, free-plan compatible).
 *
 * Design: D1 `realtime_events` stays the source of truth. This single hub
 * object (idFromName('qadora-realtime')) only fans out live events to
 * connected sockets and replays catch-up from D1 on connect. It stores no
 * event data itself, so hibernation/eviction loses nothing: clients reconnect
 * with ?since=<lastSeq> and catch up from D1 (or /events/feed).
 *
 * Auth: the Worker authenticates the Bearer token (header only, never query
 * string) and forwards the upgrade with internal identity headers that it
 * sets itself, overwriting anything the client sent. The hub trusts only
 * those headers because the DO is not directly reachable from the internet.
 *
 * Wire protocol (JSON text frames):
 *   server -> {type:'hello', latestSeq, serverTimeMs}
 *   server -> {type:'event', event:{seq,eventType,orderId,branchId,titleAr,bodyAr,soundKey,createdAt}}
 *   server -> {type:'caught_up', latestSeq}
 *   client -> 'ping'            (auto-answered 'pong' even while hibernated)
 *   client -> {type:'ping'}     -> server {type:'pong', serverTimeMs}
 */

interface HubEnv {
  readonly DB: D1DatabaseLike;
}

interface SocketAttachment extends EventViewer {
  readonly connectedAt: number;
}

interface DurableObjectStateLike {
  acceptWebSocket(ws: WebSocket): void;
  getWebSockets(): WebSocket[];
  setWebSocketAutoResponse?(pair: unknown): void;
}

// Accessed via globalThis so this module also loads under Node (tests),
// where these Cloudflare-only constructors do not exist.
type WebSocketPairCtor = new () => { 0: WebSocket; 1: WebSocket };
type AutoResponsePairCtor = new (request: string, response: string) => unknown;

type HibernatableWebSocket = WebSocket & {
  serializeAttachment(value: unknown): void;
  deserializeAttachment(): unknown;
};

export const REALTIME_HUB_NAME = 'qadora-realtime';

export class RealtimeHub {
  private readonly state: DurableObjectStateLike;
  private readonly env: HubEnv;

  constructor(state: DurableObjectStateLike, env: HubEnv) {
    this.state = state;
    this.env = env;
    // Heartbeat that works while hibernated: client sends text "ping".
    try {
      const PairCtor = (globalThis as Record<string, unknown>)
        .WebSocketRequestResponsePair as AutoResponsePairCtor | undefined;
      if (PairCtor) {
        this.state.setWebSocketAutoResponse?.(new PairCtor('ping', 'pong'));
      }
    } catch {
      // Older runtime without auto-response: webSocketMessage still answers.
    }
  }

  async fetch(request: Request): Promise<Response> {
    const url = new URL(request.url);

    if (request.method === 'POST' && url.pathname === '/publish') {
      const event = (await request.json().catch(() => null)) as StoredRealtimeEvent | null;
      if (!event || typeof event.seq !== 'number') {
        return new Response(JSON.stringify({ ok: false }), { status: 400 });
      }
      const delivered = await this.fanOut(event);
      return new Response(JSON.stringify({ ok: true, delivered }), {
        headers: { 'Content-Type': 'application/json' },
      });
    }

    if (request.headers.get('Upgrade')?.toLowerCase() === 'websocket') {
      return this.handleUpgrade(request, url);
    }

    return new Response(JSON.stringify({ ok: false, error: 'not found' }), { status: 404 });
  }

  private async handleUpgrade(request: Request, url: URL): Promise<Response> {
    const viewer: SocketAttachment = {
      id: request.headers.get('x-qadora-user-id') ?? '',
      role: (request.headers.get('x-qadora-user-role') ?? '') as UserRole,
      branchId: request.headers.get('x-qadora-branch-id') || null,
      isOnline: request.headers.get('x-qadora-is-online') === '1',
      connectedAt: Date.now(),
    };
    if (!viewer.id || !['customer', 'branch_staff', 'courier', 'owner'].includes(viewer.role)) {
      return new Response(JSON.stringify({ ok: false, error: 'unauthorized' }), { status: 401 });
    }
    const since = Math.max(0, Math.floor(Number(url.searchParams.get('since') ?? '0')) || 0);

    const PairCtor = (globalThis as Record<string, unknown>)
      .WebSocketPair as WebSocketPairCtor;
    const pair = new PairCtor();
    const client = pair[0];
    const server = pair[1] as HibernatableWebSocket;
    this.state.acceptWebSocket(server);
    server.serializeAttachment(viewer);

    // Catch-up from D1 (source of truth), visibility-filtered per recipient.
    const db = new D1DatabaseAdapter(this.env.DB);
    let latestSeq = since;
    try {
      const rows = await db.queryAll<Record<string, unknown>>(
        'SELECT * FROM realtime_events WHERE seq > ? ORDER BY seq ASC LIMIT 200',
        [since],
      );
      const head = await db.queryFirst<{ max_seq: number | null }>(
        'SELECT MAX(seq) AS max_seq FROM realtime_events',
      );
      latestSeq = Math.max(since, Number(head?.max_seq ?? since));
      server.send(
        JSON.stringify({ type: 'hello', latestSeq, serverTimeMs: Date.now() }),
      );
      for (const row of rows) {
        const event = rowToStoredEvent(row);
        if (isEventVisibleToViewer(event, viewer)) {
          server.send(JSON.stringify({ type: 'event', event: toClientEvent(event) }));
        }
      }
      server.send(JSON.stringify({ type: 'caught_up', latestSeq }));
    } catch {
      try {
        server.send(JSON.stringify({ type: 'hello', latestSeq, serverTimeMs: Date.now() }));
        server.send(JSON.stringify({ type: 'caught_up', latestSeq }));
      } catch {
        // Socket already gone; client will reconnect and catch up via feed.
      }
    }

    return new Response(null, { status: 101, webSocket: client } as ResponseInit);
  }

  private async fanOut(event: StoredRealtimeEvent): Promise<number> {
    const sockets = this.state.getWebSockets() as HibernatableWebSocket[];
    if (sockets.length === 0) return 0;

    // Courier online state can change after connect; refresh it for
    // unassigned (ready) events so offline couriers stop receiving them.
    let onlineCourierIds: Set<string> | null = null;
    if (!event.courierId && event.targetRoles.includes('courier')) {
      const courierIds = sockets
        .map((s) => s.deserializeAttachment() as SocketAttachment | null)
        .filter((a) => a?.role === 'courier')
        .map((a) => (a as SocketAttachment).id);
      if (courierIds.length > 0) {
        try {
          const db = new D1DatabaseAdapter(this.env.DB);
          const placeholders = courierIds.map(() => '?').join(', ');
          const rows = await db.queryAll<{ id: string; is_online: number }>(
            `SELECT id, is_online FROM users WHERE id IN (${placeholders})`,
            courierIds,
          );
          onlineCourierIds = new Set(
            rows.filter((r) => Number(r.is_online) === 1).map((r) => r.id),
          );
        } catch {
          onlineCourierIds = null; // fall back to connect-time state
        }
      }
    }

    const frame = JSON.stringify({ type: 'event', event: toClientEvent(event) });
    let delivered = 0;
    for (const socket of sockets) {
      const attachment = socket.deserializeAttachment() as SocketAttachment | null;
      if (!attachment) continue;
      const viewer: EventViewer =
        attachment.role === 'courier' && onlineCourierIds
          ? { ...attachment, isOnline: onlineCourierIds.has(attachment.id) }
          : attachment;
      if (!isEventVisibleToViewer(event, viewer)) continue;
      try {
        socket.send(frame);
        delivered++;
      } catch {
        try {
          socket.close(1011, 'send failed');
        } catch {
          // already closed
        }
      }
    }
    return delivered;
  }

  webSocketMessage(ws: WebSocket, message: string | ArrayBuffer): void {
    if (typeof message !== 'string') return;
    if (message === 'ping') {
      ws.send('pong');
      return;
    }
    try {
      const parsed = JSON.parse(message) as { type?: string };
      if (parsed.type === 'ping') {
        ws.send(JSON.stringify({ type: 'pong', serverTimeMs: Date.now() }));
      }
    } catch {
      // Unknown frames are ignored; the protocol is server-push only.
    }
  }

  webSocketClose(ws: WebSocket, code: number, reason: string): void {
    try {
      ws.close(code, reason);
    } catch {
      // already closed
    }
  }

  webSocketError(): void {
    // Hibernation runtime cleans the socket up; nothing persisted to fix.
  }
}

/** Structural type for the DO namespace binding used by worker.ts/app.ts. */
export interface RealtimeHubNamespaceLike {
  idFromName(name: string): unknown;
  get(id: unknown): { fetch(request: Request): Promise<Response> };
}

export function hubStub(namespace: RealtimeHubNamespaceLike) {
  return namespace.get(namespace.idFromName(REALTIME_HUB_NAME));
}
