/**
 * FCM HTTP v1 sender with OAuth2 service-account JWT flow.
 *
 * Preferred configuration (Worker secrets, never in source):
 *   FCM_PROJECT_ID
 *   FCM_SERVICE_ACCOUNT_JSON        (whole service-account JSON; preferred)
 *   -- or FCM_SERVICE_ACCOUNT_EMAIL (client_email from the service-account JSON)
 *   FCM_SERVICE_ACCOUNT_PRIVATE_KEY (private_key PEM; literal "\n" escapes are accepted)
 * Legacy fallback (short-lived, discouraged):
 *   FCM_ACCESS_TOKEN                (pre-minted OAuth access token)
 *
 * Access tokens are cached in-isolate until ~60s before expiry. No credential
 * value is ever logged or returned to clients.
 */

export interface FcmConfig {
  readonly projectId?: string;
  /** Whole service-account JSON (secret FCM_SERVICE_ACCOUNT_JSON). Preferred. */
  readonly serviceAccountJson?: string;
  readonly serviceAccountEmail?: string;
  readonly serviceAccountPrivateKey?: string;
  /** Legacy static bearer token; used only when no service account is configured. */
  readonly bearerAccessToken?: string;
}

export type FetchFn = (input: string, init?: RequestInit) => Promise<Response>;

export interface FcmMessageInput {
  readonly token: string;
  readonly titleAr: string;
  readonly bodyAr: string;
  readonly eventType: string;
  readonly orderId?: string | null;
  readonly branchId?: string | null;
  readonly soundKey?: string;
  readonly seq?: number;
  readonly orderStatus?: string;
  readonly acceptDeadlineAt?: number;
}

export interface FcmSendResult {
  readonly ok: boolean;
  /** True when FCM says the registration token is dead and must be deleted. */
  readonly invalidToken: boolean;
  readonly status: number;
  readonly errorCode?: string;
}

const TOKEN_ENDPOINT = 'https://oauth2.googleapis.com/token';
const FCM_SCOPE = 'https://www.googleapis.com/auth/firebase.messaging';

/** Android notification channels the Flutter apps must create with these ids. */
export const FCM_CHANNEL_BY_SOUND: Readonly<Record<string, string>> = {
  urgent_order: 'qadora_urgent_orders',
  ready_pickup: 'qadora_ready_pickup',
  alert_warning: 'qadora_alerts',
  order_update: 'qadora_order_updates',
};

function base64UrlEncode(bytes: Uint8Array): string {
  let binary = '';
  for (let i = 0; i < bytes.length; i++) binary += String.fromCharCode(bytes[i]);
  return btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/g, '');
}

function pemToPkcs8(pem: string): Uint8Array {
  const normalized = pem.replace(/\\n/g, '\n');
  const body = normalized
    .replace(/-----BEGIN PRIVATE KEY-----/g, '')
    .replace(/-----END PRIVATE KEY-----/g, '')
    .replace(/\s+/g, '');
  const binary = atob(body);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
  return bytes;
}

/** Build the signed service-account JWT (RS256) for the OAuth token exchange. */
export async function buildServiceAccountJwt(params: {
  readonly clientEmail: string;
  readonly privateKeyPem: string;
  readonly nowSec?: number;
}): Promise<string> {
  const nowSec = params.nowSec ?? Math.floor(Date.now() / 1000);
  const encoder = new TextEncoder();
  const header = base64UrlEncode(encoder.encode(JSON.stringify({ alg: 'RS256', typ: 'JWT' })));
  const claims = base64UrlEncode(
    encoder.encode(
      JSON.stringify({
        iss: params.clientEmail,
        scope: FCM_SCOPE,
        aud: TOKEN_ENDPOINT,
        iat: nowSec,
        exp: nowSec + 3600,
      }),
    ),
  );
  const signingInput = `${header}.${claims}`;
  const key = await crypto.subtle.importKey(
    'pkcs8',
    pemToPkcs8(params.privateKeyPem) as BufferSource,
    { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' },
    false,
    ['sign'],
  );
  const signature = await crypto.subtle.sign(
    'RSASSA-PKCS1-v1_5',
    key,
    encoder.encode(signingInput),
  );
  return `${signingInput}.${base64UrlEncode(new Uint8Array(signature))}`;
}

interface CachedToken {
  readonly accessToken: string;
  readonly expiresAtMs: number;
}

const tokenCache = new Map<string, CachedToken>();

/** Test hook: drop cached OAuth tokens between scenarios. */
export function clearFcmTokenCache(): void {
  tokenCache.clear();
}

interface ResolvedCredentials {
  readonly projectId?: string;
  readonly email?: string;
  readonly privateKey?: string;
}

function resolveCredentials(config: FcmConfig): ResolvedCredentials {
  let email = config.serviceAccountEmail;
  let privateKey = config.serviceAccountPrivateKey;
  let projectId = config.projectId;
  if (config.serviceAccountJson) {
    try {
      const parsed = JSON.parse(config.serviceAccountJson) as {
        client_email?: string;
        private_key?: string;
        project_id?: string;
      };
      email = email ?? parsed.client_email;
      privateKey = privateKey ?? parsed.private_key;
      projectId = projectId ?? parsed.project_id;
    } catch {
      // Malformed secret: behave as unconfigured rather than leaking details.
    }
  }
  return { projectId, email, privateKey };
}

export class FcmService {
  private readonly config: FcmConfig;
  private readonly credentials: ResolvedCredentials;
  private readonly fetchFn: FetchFn;

  constructor(config: FcmConfig, fetchFn: FetchFn = (input, init) => fetch(input, init)) {
    this.config = config;
    this.credentials = resolveCredentials(config);
    this.fetchFn = fetchFn;
  }

  get configured(): boolean {
    return Boolean(
      this.credentials.projectId &&
        ((this.credentials.email && this.credentials.privateKey) ||
          this.config.bearerAccessToken),
    );
  }

  get authMode(): 'service_account' | 'static_token' | 'none' {
    if (this.credentials.projectId && this.credentials.email && this.credentials.privateKey) {
      return 'service_account';
    }
    if (this.credentials.projectId && this.config.bearerAccessToken) return 'static_token';
    return 'none';
  }

  private async getAccessToken(nowMs: number = Date.now()): Promise<string | null> {
    const serviceAccountEmail = this.credentials.email;
    const serviceAccountPrivateKey = this.credentials.privateKey;
    const bearerAccessToken = this.config.bearerAccessToken;
    if (!serviceAccountEmail || !serviceAccountPrivateKey) {
      return bearerAccessToken ?? null;
    }
    const cacheKey = serviceAccountEmail;
    const cached = tokenCache.get(cacheKey);
    if (cached && cached.expiresAtMs - 60_000 > nowMs) return cached.accessToken;

    const jwt = await buildServiceAccountJwt({
      clientEmail: serviceAccountEmail,
      privateKeyPem: serviceAccountPrivateKey,
      nowSec: Math.floor(nowMs / 1000),
    });
    const res = await this.fetchFn(TOKEN_ENDPOINT, {
      method: 'POST',
      headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
      body: new URLSearchParams({
        grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
        assertion: jwt,
      }).toString(),
    });
    if (!res.ok) return null;
    const payload = (await res.json().catch(() => ({}))) as {
      access_token?: string;
      expires_in?: number;
    };
    if (!payload.access_token) return null;
    tokenCache.set(cacheKey, {
      accessToken: payload.access_token,
      expiresAtMs: nowMs + Math.max(60, Number(payload.expires_in ?? 3600)) * 1000,
    });
    return payload.access_token;
  }

  /** Pure payload builder (unit-testable; no network). */
  buildMessage(input: FcmMessageInput): Record<string, unknown> {
    const soundKey = input.soundKey ?? 'order_update';
    const channelId = FCM_CHANNEL_BY_SOUND[soundKey] ?? FCM_CHANNEL_BY_SOUND.order_update;
    const urgent = soundKey === 'urgent_order' || soundKey === 'ready_pickup' || soundKey === 'alert_warning';
    return {
      message: {
        token: input.token,
        notification: { title: input.titleAr, body: input.bodyAr },
        data: {
          eventType: input.eventType,
          orderId: input.orderId ?? '',
          branchId: input.branchId ?? '',
          soundKey,
          seq: input.seq !== undefined ? String(input.seq) : '',
          orderStatus: input.orderStatus ?? '',
          acceptDeadlineAt:
            input.acceptDeadlineAt !== undefined ? String(input.acceptDeadlineAt) : '',
        },
        android: {
          priority: 'high',
          ttl: '3600s',
          ...(input.orderId ? { collapse_key: `order_${input.orderId}` } : {}),
          notification: {
            channel_id: channelId,
            sound: soundKey,
            notification_priority: urgent ? 'PRIORITY_MAX' : 'PRIORITY_HIGH',
            visibility: 'PUBLIC',
            ...(input.orderId ? { tag: `order_${input.orderId}` } : {}),
          },
        },
      },
    };
  }

  async send(input: FcmMessageInput): Promise<FcmSendResult> {
    if (!this.configured) return { ok: false, invalidToken: false, status: 0, errorCode: 'FCM_NOT_CONFIGURED' };
    let accessToken: string | null = null;
    try {
      accessToken = await this.getAccessToken();
    } catch {
      accessToken = null;
    }
    if (!accessToken) return { ok: false, invalidToken: false, status: 0, errorCode: 'FCM_AUTH_FAILED' };

    const endpoint = `https://fcm.googleapis.com/v1/projects/${this.credentials.projectId}/messages:send`;
    let res: Response;
    try {
      res = await this.fetchFn(endpoint, {
        method: 'POST',
        headers: {
          Authorization: `Bearer ${accessToken}`,
          'Content-Type': 'application/json',
        },
        body: JSON.stringify(this.buildMessage(input)),
      });
    } catch {
      return { ok: false, invalidToken: false, status: 0, errorCode: 'FCM_NETWORK_ERROR' };
    }
    if (res.ok) return { ok: true, invalidToken: false, status: res.status };

    let errorCode = '';
    let errorMessage = '';
    try {
      const payload = (await res.json()) as {
        error?: {
          status?: string;
          message?: string;
          details?: Array<{ errorCode?: string }>;
        };
      };
      errorCode =
        payload.error?.details?.find((d) => d.errorCode)?.errorCode ??
        payload.error?.status ??
        '';
      errorMessage = payload.error?.message ?? '';
    } catch {
      errorCode = '';
    }
    // INVALID_ARGUMENT also covers payload errors, so only treat it as a dead
    // token when FCM's message actually blames the registration token.
    const invalidToken =
      errorCode === 'UNREGISTERED' ||
      res.status === 404 ||
      (errorCode === 'INVALID_ARGUMENT' && /registration token|not a valid FCM/i.test(errorMessage));
    return { ok: false, invalidToken, status: res.status, errorCode: errorCode || undefined };
  }
}
