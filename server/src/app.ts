import {
  HybridMediaStorageAdapter,
  type IMediaStorageAdapter,
  type R2BucketLike,
} from './adapters/media_storage_adapters.ts';
import { ensureTestAccountsSeeded } from './bootstrap.ts';
import type { IDatabaseAdapter } from './contracts/database.ts';
import { normalizePinSource, optionalValidPin } from './domain/geo.ts';
import { PricingValidationError } from './domain/pricing.ts';
import { BranchRoutingError, BranchRoutingService } from './domain/routing.ts';
import { OrderTransitionError } from './domain/state_machine.ts';
import type { RequestedOrderItem, UserRecord, UserRole } from './domain/types.ts';
import { CatalogRepository } from './repositories/catalog_repository.ts';
import { OrderRepository } from './repositories/order_repository.ts';
import { AuthValidationError, UserRepository } from './repositories/user_repository.ts';
import {
  constantTimeEqual,
  hashSimpleCode,
  signAuthToken,
  validateImageUpload,
  verifyAuthToken,
} from './security/crypto.ts';
import { SlidingWindowRateLimiter } from './security/rate_limiter.ts';
import { AuditService } from './services/audit_service.ts';
import {
  CourierRegistrationCodeService,
  CourierRegistrationError,
  type CourierCodeRotationReason,
} from './services/courier_registration_code_service.ts';
import type { FcmConfig, FetchFn } from './services/fcm_service.ts';
import {
  createOtpAdapter,
  ReverseWhatsappOtpService,
  type OtpConfig,
} from './services/otp_service.ts';
import { OrderLocationService } from './services/order_location_service.ts';
import {
  PushEventService,
  type RealtimePublisher,
  type StoredRealtimeEvent,
} from './services/push_event_service.ts';

export interface AppConfig {
  readonly jwtSecret: string;
  /** Branch approval window in seconds (default 600 = 10 minutes). */
  readonly slaAcceptSeconds: number;
  /** Grace AFTER the approval deadline before auto-transfer (default 300). */
  readonly autoTransferSeconds: number;
  readonly demoOtpHint: boolean;
  /** Legacy single origin; prefer allowedOrigins. Comma-separated list ok. */
  readonly allowedOrigin?: string;
  /** Browser origins allowed by CORS. Native apps send no Origin and need none. */
  readonly allowedOrigins?: readonly string[];
  /**
   * 'production' locks demo OTP hint + demo seed off. Worker defaults this to
   * 'production' when ENVIRONMENT is unset (fail closed); direct createApp
   * callers (tests/local) default to 'development'.
   */
  readonly environment?: string;
  /** Explicit trial mode: the ONLY way demo OTP hint may show in production. */
  readonly trialMode?: boolean;
  readonly allowDemoSeed?: boolean;
  readonly seedPasscodePrefix?: string;
  readonly ownerBootstrapSecret?: string;
  readonly enforceSensitiveOtp?: boolean;
  readonly mediaBucket?: R2BucketLike;
  readonly fcmConfig?: FcmConfig;
  readonly otpConfig?: OtpConfig & { readonly whatsappAppSecret?: string };
  /** Durable Object hub stub (worker injects); enables GET /realtime/ws. */
  readonly realtimeHubStub?: { fetch(request: Request): Promise<Response> };
  readonly realtimePublisher?: RealtimePublisher;
  readonly waitUntil?: (promise: Promise<unknown>) => void;
  readonly fetchFn?: FetchFn;
  readonly passwordPbkdf2Iterations?: number;
  /** Geofenced delivery radius in metres (env DELIVERY_GEOFENCE_RADIUS_METERS, default 200). */
  readonly deliveryGeofenceRadiusMeters?: number;
  /** Extra fee per km outside branch zone on location edit (piasters, default 500). */
  readonly locationEditExtraFeePerKmPiasters?: number;
}

const CORS_HEADERS: Readonly<Record<string, string>> = {
  'Access-Control-Allow-Methods': 'GET, POST, PATCH, DELETE, OPTIONS',
  'Access-Control-Allow-Headers':
    'Content-Type, Authorization, Idempotency-Key, If-None-Match, X-Client-App, X-Webhook-Secret',
  'Access-Control-Expose-Headers': 'ETag',
  'Access-Control-Max-Age': '86400',
};

function jsonResponse(
  status: number,
  payload: Record<string, unknown>,
  originHeader: string | null,
  extraHeaders: Readonly<Record<string, string>> = {},
): Response {
  return new Response(JSON.stringify(payload), {
    status,
    headers: {
      'Content-Type': 'application/json; charset=utf-8',
      'Cache-Control': extraHeaders['Cache-Control'] ?? 'no-store',
      'X-Content-Type-Options': 'nosniff',
      'X-Frame-Options': 'DENY',
      'Referrer-Policy': 'no-referrer',
      'Content-Security-Policy': "default-src 'none'; frame-ancestors 'none'",
      'Strict-Transport-Security': 'max-age=31536000; includeSubDomains',
      'Permissions-Policy': 'camera=(), microphone=(), geolocation=()',
      ...(originHeader
        ? { 'Access-Control-Allow-Origin': originHeader, Vary: 'Origin' }
        : {}),
      ...CORS_HEADERS,
      ...extraHeaders,
    },
  });
}

function notModifiedResponse(
  etag: string,
  originHeader: string | null,
  cacheControl: string,
): Response {
  return new Response(null, {
    status: 304,
    headers: {
      ETag: etag,
      'Cache-Control': cacheControl,
      'X-Content-Type-Options': 'nosniff',
      ...(originHeader
        ? { 'Access-Control-Allow-Origin': originHeader, Vary: 'Origin' }
        : {}),
      ...CORS_HEADERS,
    },
  });
}

/** Public, short-lived cache for menu/branches/categories (ETag revalidated). */
const PUBLIC_CACHE = 'public, max-age=30, stale-while-revalidate=120';

async function parseJsonBody(req: Request): Promise<Record<string, unknown>> {
  const text = await req.text();
  if (!text || text.trim().length === 0) return {};
  if (text.length > 512 * 1024) {
    throw new AuthValidationError('حجم الطلب يتجاوز الحد المسموح', 413);
  }
  try {
    const parsed = JSON.parse(text);
    if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) {
      throw new AuthValidationError('صيغة JSON غير صالحة', 400);
    }
    return parsed as Record<string, unknown>;
  } catch (err) {
    if (err instanceof AuthValidationError) throw err;
    throw new AuthValidationError('تعذر قراءة بيانات الطلب (JSON غير صالح)', 400);
  }
}

function getClientIp(req: Request): string {
  return (
    req.headers.get('CF-Connecting-IP') ??
    req.headers.get('X-Forwarded-For')?.split(',')[0]?.trim() ??
    'anonymous'
  );
}

export function createApp(
  db: IDatabaseAdapter,
  config: AppConfig,
  mediaOverride?: IMediaStorageAdapter,
) {
  const environment = (config.environment ?? 'development').trim().toLowerCase();
  const isProduction = environment === 'production';
  // Demo OTP hint: only with DEMO_OTP_HINT=true AND (non-production OR the
  // explicit trial flag). Production alone can never leak a code.
  const demoHintAllowed =
    config.demoOtpHint === true && (!isProduction || config.trialMode === true);
  const demoSeedAllowed = config.allowDemoSeed === true && !isProduction;
  const allowedOrigins: readonly string[] =
    config.allowedOrigins ??
    (config.allowedOrigin ? config.allowedOrigin.split(',').map((o) => o.trim()).filter(Boolean) : []);

  const users = new UserRepository(db, {
    passwordIterations: config.passwordPbkdf2Iterations,
  });
  const catalog = new CatalogRepository(db);
  const audit = new AuditService(db);
  const otpAdapter = createOtpAdapter(config.otpConfig, config.fetchFn);
  const reverseOtp = new ReverseWhatsappOtpService(db, config.otpConfig ?? {});
  const hubPublisher: RealtimePublisher | undefined =
    config.realtimePublisher ??
    (config.realtimeHubStub
      ? {
          publish: async (event: StoredRealtimeEvent) => {
            await config.realtimeHubStub?.fetch(
              new Request('https://realtime-hub.internal/publish', {
                method: 'POST',
                headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify(event),
              }),
            );
          },
        }
      : undefined);
  const pushEvents = new PushEventService(db, {
    fcm: config.fcmConfig,
    fetchFn: config.fetchFn,
    realtimePublisher: hubPublisher,
    waitUntil: config.waitUntil,
  });
  const orders = new OrderRepository(db, catalog, pushEvents, {
    deliveryGeofenceRadiusMeters: config.deliveryGeofenceRadiusMeters,
  });
  const orderLocations = new OrderLocationService(db, {
    catalog,
    orders,
    pushEvents,
    extraFeePerKmPiasters: config.locationEditExtraFeePerKmPiasters,
  });
  const media = mediaOverride ?? new HybridMediaStorageAdapter(db, config.mediaBucket);
  const routing = new BranchRoutingService();
  const courierCodes = new CourierRegistrationCodeService(db, { jwtSecret: config.jwtSecret });
  const rateLimiter = new SlidingWindowRateLimiter(db);
  const enforceOtp = config.enforceSensitiveOtp !== false;

  async function requireAuth(
    req: Request,
    allowedRoles?: readonly UserRole[],
    nowMs: number = Date.now(),
  ): Promise<UserRecord> {
    const header = req.headers.get('Authorization') ?? '';
    if (!header.startsWith('Bearer ')) {
      throw new AuthValidationError('يرجى تسجيل الدخول أولًا (توكن المصادقة مفقود)', 401);
    }
    const token = header.slice('Bearer '.length).trim();
    const claims = await verifyAuthToken(token, config.jwtSecret, nowMs);
    if (!claims) {
      throw new AuthValidationError('جلسة الدخول منتهية أو غير صالحة — أعد تسجيل الدخول', 401);
    }
    const user = await users.findById(claims.sub);
    if (!user) {
      throw new AuthValidationError('الحساب لم يعد موجودًا', 401);
    }
    if (allowedRoles && !allowedRoles.includes(user.role)) {
      throw new AuthValidationError(`غير مصرح لدور (${user.role}) بتنفيذ هذا الإجراء`, 403);
    }
    return user;
  }

  function requireSensitiveOtpIfEnabled(user: UserRecord, nowMs: number): void {
    if (enforceOtp) {
      try {
        users.assertSensitiveActionVerified(user, nowMs);
      } catch (err) {
        void audit.record({
          actorId: user.id,
          actorRole: user.role,
          action: 'sensitive_otp_denied',
          nowMs,
        });
        throw err;
      }
    }
  }

  /**
   * CORS: native apps send no Origin and are unaffected. Browsers only get
   * an Access-Control-Allow-Origin echo for explicitly configured origins;
   * '*' is honoured only outside production. No wildcard fallback.
   */
  function resolveCorsOrigin(req: Request): string | null {
    const requestOrigin = req.headers.get('Origin');
    if (!requestOrigin) return null;
    if (allowedOrigins.includes(requestOrigin)) return requestOrigin;
    if (allowedOrigins.includes('*') && !isProduction) return '*';
    return null;
  }

  async function enforceRateLimit(
    scope: string,
    subject: string,
    maxRequests: number,
    windowMs: number,
    origin: string | null,
    nowMs: number,
  ): Promise<Response | null> {
    const decision = await rateLimiter.check(scope, subject, maxRequests, windowMs, nowMs);
    if (!decision.allowed) {
      return jsonResponse(
        429,
        {
          ok: false,
          code: 'RATE_LIMITED',
          error: `تم تجاوز الحد المسموح للطلبات — حاول بعد ${decision.retryAfterSec} ثانية`,
          retryAfterSec: decision.retryAfterSec,
        },
        origin,
        { 'Retry-After': String(decision.retryAfterSec) },
      );
    }
    return null;
  }

  async function computeWeakEtag(payloadObj: unknown): Promise<string> {
    const digest = await hashSimpleCode('etag', JSON.stringify(payloadObj));
    return `W/"${digest.slice(0, 20)}"`;
  }

  return {
    /**
     * Approval-window expiry + auto-transfer sweep. Called by the Worker
     * cron trigger (every minute) and lazily from orders/dashboard reads,
     * so order_acceptance_expired fires even when nobody is fetching.
     */
    async sweepOverdueOrders(nowMs: number = Date.now()): Promise<void> {
      await orders.sweepAndEscalateOverdueOrders({
        autoTransferAfterMs: config.autoTransferSeconds * 1000,
        slaAcceptSeconds: config.slaAcceptSeconds,
        nowMs,
      });
    },
    async handle(req: Request, nowMs: number = Date.now()): Promise<Response> {
      const startMs = Date.now();
      const requestId = crypto.randomUUID();
      const url = new URL(req.url);
      const path = url.pathname.replace(/\/+$/, '') || '/';
      const method = req.method.toUpperCase();
      const origin = resolveCorsOrigin(req);
      const clientIp = getClientIp(req);
      const auditLog = (entry: {
        actorId?: string | null;
        actorRole?: string | null;
        action: string;
        targetType?: string | null;
        targetId?: string | null;
        branchId?: string | null;
        meta?: Record<string, unknown>;
      }): void => {
        void audit.record({ ...entry, ip: clientIp, nowMs });
      };

      /**
       * Courier registration code rotated: audit + realtime event to the
       * owner and that branch's staff ONLY. The payload never contains the
       * code; the restaurant UI refetches it from the authorised endpoint.
       * Best-effort: a push failure must not fail registration/display.
       */
      const announceCourierCodeRotation = async (
        branchId: string,
        reason: CourierCodeRotationReason,
        actor?: UserRecord,
      ): Promise<void> => {
        auditLog({
          actorId: actor?.id ?? null,
          actorRole: actor?.role ?? null,
          action: 'courier_registration_code_rotated',
          targetType: 'branch',
          targetId: branchId,
          branchId,
          meta: { reason },
        });
        try {
          await pushEvents.emit({
            eventType: 'courier_registration_code_rotated',
            branchId,
            targetRoles: ['owner', 'branch_staff'],
            titleAr: 'تم تجديد كود تسجيل الدليفري',
            bodyAr: 'تم تجديد كود تسجيل الدليفري لهذا الفرع — افتح شاشة الكود لعرض الكود الحالي',
            soundKey: 'order_update',
            nowMs,
          });
        } catch {
          console.log(
            JSON.stringify({ level: 'warn', code: 'COURIER_CODE_ROTATION_EMIT_FAILED', branchId }),
          );
        }
      };

      if (method === 'OPTIONS') {
        if (req.headers.get('Origin') && !origin) {
          return jsonResponse(403, { ok: false, code: 'CORS_ORIGIN_DENIED', error: 'Origin غير مسموح' }, null);
        }
        return new Response(null, {
          status: 204,
          headers: {
            ...(origin ? { 'Access-Control-Allow-Origin': origin, Vary: 'Origin' } : {}),
            'X-Content-Type-Options': 'nosniff',
            'X-Frame-Options': 'DENY',
            'Referrer-Policy': 'no-referrer',
            'Strict-Transport-Security': 'max-age=31536000; includeSubDomains',
            ...CORS_HEADERS,
          },
        });
      }

      if (path.includes('/.') || path.endsWith('.env') || path.endsWith('.sql')) {
        return jsonResponse(404, { ok: false, error: 'المسار غير موجود' }, origin);
      }

      try {
        // Strictly opt-in test fixture seeding ONLY (hard-disabled in production)
        if (demoSeedAllowed) {
          await ensureTestAccountsSeeded(db, config.seedPasscodePrefix);
        }

        // 1. Health check
        if (method === 'GET' && (path === '/' || path === '/api/v1/health')) {
          const row = await db.queryFirst<{ n: number }>(
            'SELECT COUNT(1) AS n FROM branches',
          );
          return jsonResponse(
            200,
            {
              ok: true,
              service: 'qadora-restaurant-api',
              brandAr: 'قدورة',
              requestId,
              serverTimeMs: nowMs,
              branchesCount: Number(row?.n ?? 0),
              realtime: config.realtimeHubStub ? 'websocket' : 'feed',
            },
            origin,
          );
        }

        // 2. One-Time Production First-Owner Bootstrap (when zero owners exist)
        if (method === 'POST' && path === '/api/v1/auth/bootstrap-owner') {
          const rl = await enforceRateLimit(
            'bootstrap_owner',
            getClientIp(req),
            5,
            60_000,
            origin,
            nowMs,
          );
          if (rl) return rl;

          const body = await parseJsonBody(req);
          const owner = await users.bootstrapFirstOwner({
            name: String(body.name ?? ''),
            phone: String(body.phone ?? ''),
            password: String(body.password ?? ''),
            providedSecret: String(body.bootstrapSecret ?? ''),
            configuredBootstrapSecret: config.ownerBootstrapSecret,
            nowMs,
          });
          const token = await signAuthToken(
            {
              sub: owner.id,
              role: owner.role,
              phone: owner.phone,
              name: owner.name,
              branchId: null,
              exp: nowMs + 7 * 24 * 60 * 60 * 1000,
            },
            config.jwtSecret,
          );
          auditLog({ actorId: owner.id, actorRole: owner.role, action: 'owner_bootstrap', targetType: 'user', targetId: owner.id });
          return jsonResponse(201, { ok: true, token, user: owner }, origin);
        }

        // 3. Auth: Register (Customer or Courier)
        if (method === 'POST' && path === '/api/v1/auth/register') {
          const rl = await enforceRateLimit(
            'auth_register',
            getClientIp(req),
            10,
            60_000,
            origin,
            nowMs,
          );
          if (rl) return rl;

          const body = await parseJsonBody(req);
          const role = String(body.role ?? 'customer');
          if (role !== 'customer' && role !== 'courier') {
            throw new AuthValidationError('التسجيل الذاتي متاح للعميل أو الدليفري فقط', 403);
          }
          let user: UserRecord;
          if (role === 'courier') {
            // Courier account creation requires the branch's current
            // 4-digit registration code (shown in the restaurant app,
            // renewed every 120s and after each use). No SMS/WhatsApp OTP.
            const rawCode = body.courierRegistrationCode;
            const code =
              typeof rawCode === 'number' && Number.isInteger(rawCode) && rawCode >= 0 && rawCode <= 9999
                ? String(rawCode).padStart(4, '0')
                : String(rawCode ?? '');
            const branchId = typeof body.branchId === 'string' ? body.branchId : '';
            try {
              user = await courierCodes.registerCourier({
                users,
                name: String(body.name ?? ''),
                phone: String(body.phone ?? ''),
                password: String(body.password ?? ''),
                branchId,
                code,
                ip: clientIp,
                nowMs,
              });
            } catch (err) {
              if (err instanceof CourierRegistrationError) {
                auditLog({
                  action:
                    err.reason === 'locked'
                      ? 'courier_registration_code_locked'
                      : 'courier_registration_code_failed',
                  targetType: 'branch',
                  targetId: branchId || null,
                  branchId: branchId || null,
                  meta: { reason: err.reason },
                });
                if (err.rotatedBranchId) {
                  await announceCourierCodeRotation(err.rotatedBranchId, 'failed_attempts');
                }
              }
              throw err;
            }
            auditLog({
              actorId: user.id,
              actorRole: user.role,
              action: 'courier_registration_code_used',
              targetType: 'branch',
              targetId: user.branchId,
              branchId: user.branchId,
            });
            if (user.branchId) {
              await announceCourierCodeRotation(user.branchId, 'used', user);
            }
          } else {
            user = await users.register({
              name: String(body.name ?? ''),
              phone: String(body.phone ?? ''),
              password: String(body.password ?? ''),
              role,
              nowMs,
            });
          }
          const token = await signAuthToken(
            {
              sub: user.id,
              role: user.role,
              phone: user.phone,
              name: user.name,
              branchId: user.branchId,
              exp: nowMs + 7 * 24 * 60 * 60 * 1000,
            },
            config.jwtSecret,
          );
          auditLog({ actorId: user.id, actorRole: user.role, action: 'auth_register', targetType: 'user', targetId: user.id, branchId: user.branchId });
          return jsonResponse(201, { ok: true, token, user }, origin);
        }

        // 4. Auth: Login
        if (method === 'POST' && path === '/api/v1/auth/login') {
          const rl = await enforceRateLimit(
            'auth_login',
            getClientIp(req),
            12,
            60_000,
            origin,
            nowMs,
          );
          if (rl) return rl;

          const body = await parseJsonBody(req);
          const expectedRoles = Array.isArray(body.expectedRoles)
            ? (body.expectedRoles.map(String) as UserRole[])
            : undefined;
          const user = await users.authenticate({
            phone: String(body.phone ?? ''),
            password: String(body.password ?? ''),
            expectedRoles,
          });
          const token = await signAuthToken(
            {
              sub: user.id,
              role: user.role,
              phone: user.phone,
              name: user.name,
              branchId: user.branchId,
              exp: nowMs + 7 * 24 * 60 * 60 * 1000,
            },
            config.jwtSecret,
          );
          auditLog({ actorId: user.id, actorRole: user.role, action: 'auth_login', targetType: 'user', targetId: user.id });
          return jsonResponse(200, { ok: true, token, user }, origin);
        }

        // 5. Auth: Current Session
        if (method === 'GET' && path === '/api/v1/auth/me') {
          const user = await requireAuth(req, undefined, nowMs);
          return jsonResponse(200, { ok: true, user }, origin);
        }

        // 6. Auth: 6-Digit Identity OTP Request & Verify (+ reverse WhatsApp)
        if (method === 'POST' && path === '/api/v1/auth/otp/request') {
          const rl = await enforceRateLimit('otp_req', getClientIp(req), 6, 60_000, origin, nowMs);
          if (rl) return rl;

          const body = await parseJsonBody(req);
          const phone = String(body.phone ?? '');
          const purpose = String(body.purpose ?? 'identity_verify');
          const challenge = await users.createOtpChallenge({ phone, purpose, nowMs });

          // Delivery: demo hint only in trial/non-production; otherwise the
          // configured provider adapter (WhatsApp/SMS) or honest not_configured.
          let channel: string;
          let deliveryStatus: string;
          if (demoHintAllowed) {
            channel = 'demo';
            deliveryStatus = 'demo_hint';
          } else {
            const delivery = await otpAdapter.send(phone.trim(), challenge.code, purpose);
            channel = delivery.channel;
            deliveryStatus = delivery.status;
          }
          auditLog({
            action: 'otp_request',
            targetType: 'phone',
            meta: { channel, deliveryStatus, purpose },
          });
          return jsonResponse(
            200,
            {
              ok: true,
              sent: deliveryStatus === 'sent' || deliveryStatus === 'demo_hint',
              channel,
              deliveryStatus,
              expiresAt: challenge.expiresAt,
              reverseWhatsappAvailable: reverseOtp.configured,
              ...(demoHintAllowed ? { demoCode: challenge.code } : {}),
            },
            origin,
          );
        }

        if (method === 'POST' && path === '/api/v1/auth/otp/verify') {
          const rl = await enforceRateLimit(
            'otp_verify',
            getClientIp(req),
            12,
            60_000,
            origin,
            nowMs,
          );
          if (rl) return rl;

          const body = await parseJsonBody(req);
          const result = await users.verifyOtpChallenge({
            phone: String(body.phone ?? ''),
            purpose: String(body.purpose ?? 'identity_verify'),
            code: String(body.code ?? ''),
            nowMs,
          });
          auditLog({
            action: result.verified ? 'otp_verify_success' : 'otp_verify_failed',
            targetType: 'phone',
            meta: { attemptsLeft: result.attemptsLeft, locked: result.lockedUntil > nowMs },
          });
          return jsonResponse(
            result.verified ? 200 : result.lockedUntil > nowMs ? 423 : 400,
            {
              ok: result.verified,
              ...result,
            },
            origin,
          );
        }

        // Reverse WhatsApp: app shows a code; user sends it from their own
        // number to the restaurant number (no outbound message cost).
        if (method === 'POST' && path === '/api/v1/auth/otp/reverse/start') {
          const rl = await enforceRateLimit('otp_reverse_start', getClientIp(req), 6, 60_000, origin, nowMs);
          if (rl) return rl;
          if (!reverseOtp.configured) {
            return jsonResponse(
              503,
              {
                ok: false,
                code: 'REVERSE_WHATSAPP_NOT_CONFIGURED',
                channel: 'reverse_whatsapp',
                deliveryStatus: 'not_configured',
                error: 'التحقق العكسي عبر واتساب غير مهيأ على السيرفر بعد',
              },
              origin,
            );
          }
          const body = await parseJsonBody(req);
          const phone = String(body.phone ?? '').trim();
          const purpose = String(body.purpose ?? 'identity_verify');
          const challenge = await reverseOtp.start({ phone, purpose, nowMs });
          auditLog({ action: 'otp_reverse_start', targetType: 'phone', meta: { purpose } });
          return jsonResponse(
            200,
            {
              ok: true,
              channel: 'reverse_whatsapp',
              deliveryStatus: 'awaiting_user_message',
              status: 'pending',
              challengeId: challenge.challengeId,
              code: challenge.code,
              restaurantWhatsappNumber: challenge.restaurantWhatsappNumber,
              whatsappUrl: challenge.whatsappUrl,
              expiresAt: challenge.expiresAt,
            },
            origin,
          );
        }

        if (method === 'GET' && path === '/api/v1/auth/otp/reverse/status') {
          const challengeId = url.searchParams.get('challengeId') ?? '';
          const phone = url.searchParams.get('phone') ?? '';
          const result = await reverseOtp.status({ challengeId, phone, nowMs });
          return jsonResponse(
            result.status === 'not_found' ? 404 : 200,
            { ok: result.status !== 'not_found', channel: 'reverse_whatsapp', ...result },
            origin,
          );
        }

        // Inbound confirmation webhook (WhatsApp provider / operator tool).
        // Authenticated by shared secret header OR Meta X-Hub-Signature-256
        // HMAC when WHATSAPP_APP_SECRET is configured. Never CORS-dependent.
        if (method === 'POST' && path === '/api/v1/auth/otp/reverse/confirm') {
          const rawBody = await req.text();
          if (rawBody.length > 64 * 1024) {
            return jsonResponse(413, { ok: false, error: 'حجم الطلب يتجاوز الحد المسموح' }, origin);
          }
          const configuredSecret = config.otpConfig?.reverseWebhookSecret?.trim() ?? '';
          const appSecret = config.otpConfig?.whatsappAppSecret?.trim() ?? '';
          let authorized = false;
          const providedSecret = req.headers.get('X-Webhook-Secret') ?? '';
          if (configuredSecret.length >= 16 && providedSecret) {
            authorized = await constantTimeEqual(providedSecret, configuredSecret);
          }
          const signature = req.headers.get('X-Hub-Signature-256') ?? '';
          if (!authorized && appSecret && signature.startsWith('sha256=')) {
            const key = await crypto.subtle.importKey(
              'raw',
              new TextEncoder().encode(appSecret),
              { name: 'HMAC', hash: 'SHA-256' },
              false,
              ['sign'],
            );
            const digest = await crypto.subtle.sign(
              'HMAC',
              key,
              new TextEncoder().encode(rawBody),
            );
            const hex = [...new Uint8Array(digest)]
              .map((b) => b.toString(16).padStart(2, '0'))
              .join('');
            authorized = await constantTimeEqual(signature.slice('sha256='.length), hex);
          }
          if (!configuredSecret && !appSecret) {
            return jsonResponse(
              503,
              { ok: false, code: 'REVERSE_WEBHOOK_NOT_CONFIGURED', error: 'Webhook التحقق غير مهيأ' },
              origin,
            );
          }
          if (!authorized) {
            auditLog({ action: 'otp_reverse_confirm_denied', targetType: 'webhook' });
            return jsonResponse(401, { ok: false, error: 'توقيع Webhook غير صالح' }, origin);
          }
          let body: Record<string, unknown> = {};
          try {
            body = JSON.parse(rawBody) as Record<string, unknown>;
          } catch {
            return jsonResponse(400, { ok: false, error: 'صيغة JSON غير صالحة' }, origin);
          }
          const result = await reverseOtp.confirmInbound({
            fromPhone: String(body.fromPhone ?? body.from ?? ''),
            messageText: String(body.messageText ?? body.text ?? ''),
            purpose: typeof body.purpose === 'string' ? body.purpose : undefined,
            nowMs,
          });
          auditLog({
            action: result.verified ? 'otp_reverse_confirmed' : 'otp_reverse_confirm_failed',
            targetType: 'phone',
            meta: { reason: result.reason },
          });
          return jsonResponse(result.verified ? 200 : 400, { ok: result.verified, ...result }, origin);
        }

        // 7. Public/Customer: Branches & Server-Authoritative Routing + Menu (with ETag cache validation)
        if (method === 'GET' && path === '/api/v1/branches') {
          const branches = await catalog.listBranches();
          const etag = await computeWeakEtag(branches);
          if (req.headers.get('If-None-Match') === etag) {
            return notModifiedResponse(etag, origin, PUBLIC_CACHE);
          }
          return jsonResponse(200, { ok: true, branches }, origin, {
            ETag: etag,
            'Cache-Control': PUBLIC_CACHE,
          });
        }

        if (method === 'GET' && path === '/api/v1/categories') {
          const categories = await catalog.listCategories();
          const etag = await computeWeakEtag(categories);
          if (req.headers.get('If-None-Match') === etag) {
            return notModifiedResponse(etag, origin, PUBLIC_CACHE);
          }
          return jsonResponse(200, { ok: true, categories }, origin, {
            ETag: etag,
            'Cache-Control': PUBLIC_CACHE,
          });
        }

        if (method === 'POST' && path === '/api/v1/routing/resolve') {
          const body = await parseJsonBody(req);
          const [branches, categories, vouchers] = await Promise.all([
            catalog.listBranches(),
            catalog.listCategories(),
            catalog.listActiveVouchers(),
          ]);

          if (branches.length === 0) {
            return jsonResponse(
              422,
              {
                ok: false,
                code: 'NO_BRANCHES_CONFIGURED',
                error: 'لم تتم إضافة فروع مطعم قدورة بعد — يضيف المدير الفروع من لوحة الإدارة',
                categories,
                vouchers,
              },
              origin,
            );
          }

          const menusByBranch = await catalog.getMenusByBranchMap(branches);
          const reqItems = Array.isArray(body.items)
            ? body.items.map((x) => String((x as Record<string, unknown>).itemId ?? ''))
            : [];

          const routingPin = optionalValidPin(
            typeof body.lat === 'number' ? body.lat : null,
            typeof body.lng === 'number' ? body.lng : null,
            'موقع التوصيل',
          );
          const decision = routing.resolve({
            branches,
            menusByBranchId: menusByBranch,
            lat: routingPin?.lat ?? null,
            lng: routingPin?.lng ?? null,
            area: typeof body.area === 'string' ? body.area : null,
            street: typeof body.street === 'string' ? body.street : null,
            manualBranchId: typeof body.manualBranchId === 'string' ? body.manualBranchId : null,
            requiredItemIds: reqItems.filter((id) => id.length > 0),
          });

          // Reuse the already-loaded branch menu instead of querying it again.
          const items = [...(menusByBranch.get(decision.selectedBranch.id)?.values() ?? [])].filter(
            (i) => i.isAvailable,
          );

          return jsonResponse(
            200,
            {
              ok: true,
              selectedBranch: decision.selectedBranch,
              distanceKm: decision.distanceKm,
              etaMinutes: decision.etaMinutes,
              routedAutomatically: decision.routedAutomatically,
              routingReasonAr: decision.routingReasonAr,
              candidates: decision.candidates,
              menu: { categories, items, vouchers },
            },
            origin,
          );
        }

        if (method === 'GET' && path === '/api/v1/menu') {
          const requestedBranchId = url.searchParams.get('branchId');
          const branchId =
            requestedBranchId ?? (await catalog.listBranches())[0]?.id ?? '';
          const includeAll = url.searchParams.get('includeUnavailable') === '1';
          const includeUnpublished = url.searchParams.get('includeUnpublished') === '1';
          if (includeUnpublished) {
            await requireAuth(req, ['owner', 'branch_staff'], nowMs);
          }
          const [branch, categories, items, vouchers] = await Promise.all([
            branchId ? catalog.getBranchById(branchId) : Promise.resolve(null),
            catalog.listCategories(),
            branchId
              ? catalog.listMenuForBranch(branchId, includeAll, includeUnpublished)
              : Promise.resolve([]),
            catalog.listActiveVouchers(),
          ]);
          if (!branch) {
            return jsonResponse(404, { ok: false, error: 'الفرع غير موجود' }, origin);
          }
          const payload = { ok: true, branch, categories, items, vouchers };
          const etag = await computeWeakEtag(payload);
          const cacheControl = includeUnpublished ? 'no-store' : PUBLIC_CACHE;
          if (req.headers.get('If-None-Match') === etag) {
            return notModifiedResponse(etag, origin, cacheControl);
          }
          return jsonResponse(200, payload, origin, {
            ETag: etag,
            'Cache-Control': cacheControl,
          });
        }

        // 8. Orders: Create, Cancel Before Accept, Accept, Ready, Transfer, Return Confirm
        if (method === 'POST' && path === '/api/v1/orders') {
          const customer = await requireAuth(req, ['customer'], nowMs);
          const rl = await enforceRateLimit(
            'create_order',
            customer.id,
            15,
            60_000,
            origin,
            nowMs,
          );
          if (rl) return rl;

          const body = await parseJsonBody(req);
          const headerIdem = req.headers.get('Idempotency-Key') ?? '';
          const idempotencyKey = headerIdem.trim() || String(body.idempotencyKey ?? '').trim();

          const rawItems = Array.isArray(body.items) ? body.items : [];
          const items: RequestedOrderItem[] = rawItems.map((entry) => {
            const obj = entry as Record<string, unknown>;
            return {
              itemId: String(obj.itemId ?? ''),
              qty: Number(obj.qty ?? 0),
              selectedOptions: Array.isArray(obj.selectedOptions)
                ? obj.selectedOptions.map(String)
                : [],
              itemNote: typeof obj.itemNote === 'string' ? obj.itemNote : '',
            };
          });

          const created = await orders.createOrder({
            customer,
            idempotencyKey,
            lat: typeof body.lat === 'number' ? body.lat : null,
            lng: typeof body.lng === 'number' ? body.lng : null,
            pinSource: normalizePinSource(body.pinSource),
            accuracyMeters:
              typeof body.accuracyMeters === 'number' ? body.accuracyMeters : null,
            label: String(body.label ?? 'عنواني'),
            area: String(body.area ?? ''),
            street: String(body.street ?? ''),
            landmark: typeof body.landmark === 'string' ? body.landmark : '',
            manualBranchId: typeof body.manualBranchId === 'string' ? body.manualBranchId : null,
            voucherCode: typeof body.voucherCode === 'string' ? body.voucherCode : null,
            customerNote: typeof body.customerNote === 'string' ? body.customerNote : '',
            items,
            slaAcceptSeconds: config.slaAcceptSeconds,
            nowMs,
          });

          return jsonResponse(created.deduplicated ? 200 : 201, { ok: true, ...created }, origin);
        }

        if (method === 'GET' && path === '/api/v1/orders') {
          const viewer = await requireAuth(req, undefined, nowMs);
          if (viewer.role === 'owner' || viewer.role === 'branch_staff') {
            await orders.sweepAndEscalateOverdueOrders({
              autoTransferAfterMs: config.autoTransferSeconds * 1000,
              slaAcceptSeconds: config.slaAcceptSeconds,
              nowMs,
            });
          }
          const list = await orders.listOrdersForViewer({
            viewer,
            branchIdFilter: url.searchParams.get('branchId'),
            statusFilter: url.searchParams.get('status'),
            nowMs,
          });
          return jsonResponse(200, { ok: true, orders: list }, origin);
        }

        const orderDetailMatch = path.match(/^\/api\/v1\/orders\/([^/]+)$/);
        if (method === 'GET' && orderDetailMatch) {
          const viewer = await requireAuth(req, undefined, nowMs);
          const order = await orders.getOrderDetail(orderDetailMatch[1], viewer, nowMs);
          if (viewer.role !== 'courier') {
            order.pendingLocationChange = await orderLocations.pendingForOrder(
              orderDetailMatch[1],
              nowMs,
            );
          }
          return jsonResponse(200, { ok: true, order }, origin);
        }

        // Active-order delivery-location edit (see order_location_service.ts
        // for the full contract): quote -> confirm -> branch approve/reject
        // when the new pin is outside the branch zone.
        const locationQuoteMatch = path.match(
          /^\/api\/v1\/orders\/([^/]+)\/location\/quote$/,
        );
        if (method === 'POST' && locationQuoteMatch) {
          const customer = await requireAuth(req, ['customer'], nowMs);
          const rl = await enforceRateLimit('location_quote', customer.id, 10, 60_000, origin, nowMs);
          if (rl) return rl;
          const body = await parseJsonBody(req);
          const quote = await orderLocations.quote({
            orderId: locationQuoteMatch[1],
            customer,
            input: {
              lat: body.lat,
              lng: body.lng,
              label: typeof body.label === 'string' ? body.label : undefined,
              area: typeof body.area === 'string' ? body.area : undefined,
              street: typeof body.street === 'string' ? body.street : undefined,
              landmark: typeof body.landmark === 'string' ? body.landmark : undefined,
              pinSource: normalizePinSource(body.pinSource ?? 'manual'),
            },
            nowMs,
          });
          auditLog({ actorId: customer.id, actorRole: customer.role, action: 'order_location_quote', targetType: 'order', targetId: locationQuoteMatch[1], meta: { outsideZone: quote.outsideZone === true, extraFeePiasters: Number(quote.extraFeePiasters ?? 0) } });
          return jsonResponse(200, { ok: true, quote }, origin);
        }

        const locationConfirmMatch = path.match(
          /^\/api\/v1\/orders\/([^/]+)\/location\/confirm$/,
        );
        if (method === 'POST' && locationConfirmMatch) {
          const customer = await requireAuth(req, ['customer'], nowMs);
          const rl = await enforceRateLimit('location_confirm', customer.id, 10, 60_000, origin, nowMs);
          if (rl) return rl;
          const body = await parseJsonBody(req);
          const result = await orderLocations.confirm({
            orderId: locationConfirmMatch[1],
            customer,
            quoteId: String(body.quoteId ?? ''),
            acceptExtraFee: body.acceptExtraFee === true,
            nowMs,
          });
          auditLog({ actorId: customer.id, actorRole: customer.role, action: 'order_location_confirm', targetType: 'order', targetId: locationConfirmMatch[1], meta: { status: String(result.locationChange.status ?? '') } });
          return jsonResponse(200, { ok: true, ...result }, origin);
        }

        const locationHistoryMatch = path.match(
          /^\/api\/v1\/orders\/([^/]+)\/location-changes$/,
        );
        if (method === 'GET' && locationHistoryMatch) {
          const viewer = await requireAuth(req, undefined, nowMs);
          const locationChanges = await orderLocations.history({
            orderId: locationHistoryMatch[1],
            viewer,
            nowMs,
          });
          return jsonResponse(200, { ok: true, locationChanges }, origin);
        }

        const locationDecisionMatch = path.match(
          /^\/api\/v1\/admin\/orders\/([^/]+)\/location-change\/(approve|reject)$/,
        );
        if (method === 'POST' && locationDecisionMatch) {
          const actor = await requireAuth(req, ['owner', 'branch_staff'], nowMs);
          const body = await parseJsonBody(req);
          const result = await orderLocations.decide({
            orderId: locationDecisionMatch[1],
            actor,
            changeId: typeof body.changeId === 'string' ? body.changeId : undefined,
            approve: locationDecisionMatch[2] === 'approve',
            reason: typeof body.reason === 'string' ? body.reason : undefined,
            nowMs,
          });
          auditLog({ actorId: actor.id, actorRole: actor.role, action: `order_location_change_${locationDecisionMatch[2]}`, targetType: 'order', targetId: locationDecisionMatch[1] });
          return jsonResponse(200, { ok: true, ...result }, origin);
        }

        // Geofence override: branch manager/owner only, mandatory reason,
        // customer PIN still required. Couriers cannot self-override.
        const deliverOverrideMatch = path.match(
          /^\/api\/v1\/admin\/orders\/([^/]+)\/deliver-override$/,
        );
        if (method === 'POST' && deliverOverrideMatch) {
          const actor = await requireAuth(req, ['owner', 'branch_staff'], nowMs);
          const rl = await enforceRateLimit('deliver_override', actor.id, 10, 60_000, origin, nowMs);
          if (rl) return rl;
          const body = await parseJsonBody(req);
          const order = await orders.overrideDeliverOrder({
            orderId: deliverOverrideMatch[1],
            actor,
            confirmationPin: String(body.pin ?? ''),
            reason: String(body.reason ?? ''),
            lat: typeof body.lat === 'number' ? body.lat : null,
            lng: typeof body.lng === 'number' ? body.lng : null,
            accuracyMeters:
              typeof body.accuracyMeters === 'number' ? body.accuracyMeters : null,
            nowMs,
          });
          auditLog({ actorId: actor.id, actorRole: actor.role, action: 'delivery_geofence_override', targetType: 'order', targetId: deliverOverrideMatch[1] });
          return jsonResponse(200, { ok: true, order }, origin);
        }

        // Customer Cancel Before Branch Acceptance
        const cancelMatch = path.match(/^\/api\/v1\/orders\/([^/]+)\/cancel$/);
        if (method === 'POST' && cancelMatch) {
          const customer = await requireAuth(req, ['customer'], nowMs);
          const body = await parseJsonBody(req);
          const order = await orders.cancelOrderByCustomer({
            orderId: cancelMatch[1],
            customer,
            reason: typeof body.reason === 'string' ? body.reason : undefined,
            nowMs,
          });
          return jsonResponse(200, { ok: true, order }, origin);
        }

        const acceptMatch = path.match(/^\/api\/v1\/orders\/([^/]+)\/accept$/);
        if (method === 'POST' && acceptMatch) {
          const actor = await requireAuth(req, ['branch_staff', 'owner'], nowMs);
          const result = await orders.acceptOrder({
            orderId: acceptMatch[1],
            actor,
            nowMs,
          });
          return jsonResponse(200, { ok: true, ...result }, origin);
        }

        const rejectMatch = path.match(/^\/api\/v1\/orders\/([^/]+)\/reject$/);
        if (method === 'POST' && rejectMatch) {
          const actor = await requireAuth(req, ['branch_staff', 'owner'], nowMs);
          const body = await parseJsonBody(req);
          const order = await orders.rejectOrderByBranch({
            orderId: rejectMatch[1],
            actor,
            reason: String(body.reason ?? ''),
            nowMs,
          });
          auditLog({ actorId: actor.id, actorRole: actor.role, action: 'order_rejected', targetType: 'order', targetId: rejectMatch[1] });
          return jsonResponse(200, { ok: true, order }, origin);
        }

        const readyMatch = path.match(/^\/api\/v1\/orders\/([^/]+)\/ready$/);
        if (method === 'POST' && readyMatch) {
          const actor = await requireAuth(req, ['branch_staff', 'owner'], nowMs);
          const order = await orders.markOrderReady({
            orderId: readyMatch[1],
            actor,
            nowMs,
          });
          return jsonResponse(200, { ok: true, order }, origin);
        }

        const transferMatch = path.match(/^\/api\/v1\/orders\/([^/]+)\/transfer$/);
        if (method === 'POST' && transferMatch) {
          const actor = await requireAuth(req, ['owner', 'branch_staff'], nowMs);
          const body = await parseJsonBody(req);
          const order = await orders.transferOrderBranch({
            orderId: transferMatch[1],
            targetBranchId: String(body.targetBranchId ?? ''),
            reason: String(body.reason ?? ''),
            actor,
            slaAcceptSeconds: config.slaAcceptSeconds,
            nowMs,
          });
          return jsonResponse(200, { ok: true, order }, origin);
        }

        const confirmReturnMatch = path.match(/^\/api\/v1\/orders\/([^/]+)\/confirm-return$/);
        if (method === 'POST' && confirmReturnMatch) {
          const actor = await requireAuth(req, ['branch_staff', 'owner'], nowMs);
          const order = await orders.branchConfirmReturnedOrder({
            orderId: confirmReturnMatch[1],
            actor,
            nowMs,
          });
          return jsonResponse(200, { ok: true, order }, origin);
        }

        // 9. Notifications & Realtime Push Event Feed / SSE Stream / Device Token Registration
        if (method === 'GET' && path === '/api/v1/notifications') {
          const user = await requireAuth(req, undefined, nowMs);
          const list = await db.queryAll<Record<string, unknown>>(
            'SELECT * FROM customer_notifications WHERE user_id = ? ORDER BY created_at DESC LIMIT 40',
            [user.id],
          );
          return jsonResponse(200, { ok: true, notifications: list }, origin);
        }

        if (method === 'POST' && path === '/api/v1/notifications/read-all') {
          const user = await requireAuth(req, undefined, nowMs);
          await db.execute('UPDATE customer_notifications SET is_read = 1 WHERE user_id = ?', [
            user.id,
          ]);
          return jsonResponse(200, { ok: true }, origin);
        }

        if (method === 'POST' && path === '/api/v1/push/register-token') {
          const user = await requireAuth(req, undefined, nowMs);
          const body = await parseJsonBody(req);
          await pushEvents.registerDeviceToken({
            user,
            token: String(body.token ?? ''),
            platform: typeof body.platform === 'string' ? body.platform : 'android',
            nowMs,
          });
          auditLog({ actorId: user.id, actorRole: user.role, action: 'push_token_register' });
          return jsonResponse(200, { ok: true }, origin);
        }

        if (method === 'POST' && path === '/api/v1/push/refresh-token') {
          const user = await requireAuth(req, undefined, nowMs);
          const body = await parseJsonBody(req);
          await pushEvents.refreshDeviceToken({
            user,
            oldToken: typeof body.oldToken === 'string' ? body.oldToken : undefined,
            newToken: String(body.newToken ?? body.token ?? ''),
            platform: typeof body.platform === 'string' ? body.platform : 'android',
            nowMs,
          });
          auditLog({ actorId: user.id, actorRole: user.role, action: 'push_token_refresh' });
          return jsonResponse(200, { ok: true }, origin);
        }

        // Unregister on logout: DELETE with JSON body, or POST alias for
        // clients whose HTTP stack cannot send a DELETE body.
        if (
          (method === 'DELETE' || method === 'POST') &&
          (path === '/api/v1/push/register-token' || path === '/api/v1/push/unregister-token')
        ) {
          const user = await requireAuth(req, undefined, nowMs);
          const body = await parseJsonBody(req);
          const removed = await pushEvents.unregisterDeviceToken({
            user,
            token: String(body.token ?? ''),
          });
          auditLog({
            actorId: user.id,
            actorRole: user.role,
            action: 'push_token_unregister',
            meta: { removed },
          });
          return jsonResponse(200, { ok: true, removed }, origin);
        }

        if (method === 'GET' && path === '/api/v1/events/feed') {
          const viewer = await requireAuth(req, undefined, nowMs);
          const sinceSeq = Number(url.searchParams.get('since') ?? '0') || 0;
          const feed = await pushEvents.listEventsForUser({ viewer, sinceSeq });
          return jsonResponse(200, { ok: true, ...feed }, origin);
        }

        // Server-pushed realtime (primary path): authenticated WebSocket
        // upgrade to the Durable Object hub. Bearer header only — a JWT in
        // the query string is rejected so tokens never land in logs.
        //   GET /api/v1/realtime/ws?since=<seq>
        //   Authorization: Bearer <jwt>   Upgrade: websocket
        // Frames: hello / event / caught_up / pong (see realtime_hub.ts).
        if (method === 'GET' && path === '/api/v1/realtime/ws') {
          if (url.searchParams.has('token') || url.searchParams.has('access_token')) {
            return jsonResponse(
              400,
              {
                ok: false,
                code: 'TOKEN_IN_QUERY_REJECTED',
                error: 'أرسل توكن المصادقة في ترويسة Authorization فقط',
              },
              origin,
            );
          }
          const viewer = await requireAuth(req, undefined, nowMs);
          if (req.headers.get('Upgrade')?.toLowerCase() !== 'websocket') {
            return jsonResponse(
              426,
              {
                ok: false,
                code: 'UPGRADE_REQUIRED',
                error: 'هذا المسار يتطلب ترقية WebSocket',
                fallback: '/api/v1/events/feed',
              },
              origin,
            );
          }
          if (!config.realtimeHubStub) {
            return jsonResponse(
              501,
              {
                ok: false,
                code: 'REALTIME_WS_UNAVAILABLE',
                error: 'قناة WebSocket غير مهيأة على هذا السيرفر',
                fallback: '/api/v1/events/feed',
              },
              origin,
            );
          }
          const sinceSeq = Math.max(0, Math.floor(Number(url.searchParams.get('since') ?? '0')) || 0);
          // Identity headers are set by the server after auth, overwriting
          // anything the client may have sent with the same names.
          const hubRequest = new Request(
            `https://realtime-hub.internal/ws?since=${sinceSeq}`,
            {
              method: 'GET',
              headers: {
                Upgrade: 'websocket',
                'x-qadora-user-id': viewer.id,
                'x-qadora-user-role': viewer.role,
                'x-qadora-branch-id': viewer.branchId ?? '',
                'x-qadora-is-online': viewer.isOnline ? '1' : '0',
              },
            },
          );
          return config.realtimeHubStub.fetch(hubRequest);
        }

        // Deprecated one-shot sync snapshot (kept for compatibility). Live
        // updates go through /realtime/ws; catch-up through /events/feed.
        if (method === 'GET' && path === '/api/v1/events/stream') {
          const viewer = await requireAuth(req, undefined, nowMs);
          const sinceSeq = Number(url.searchParams.get('since') ?? '0') || 0;
          const feed = await pushEvents.listEventsForUser({ viewer, sinceSeq });
          const lines: string[] = [
            `event: sync`,
            `data: ${JSON.stringify({ latestSeq: feed.latestSeq, events: feed.events })}`,
            '',
          ];
          return new Response(lines.join('\n'), {
            status: 200,
            headers: {
              'Content-Type': 'text/event-stream; charset=utf-8',
              'Cache-Control': 'no-cache, no-store',
              'X-Content-Type-Options': 'nosniff',
              ...(origin
                ? { 'Access-Control-Allow-Origin': origin, Vary: 'Origin' }
                : {}),
              ...CORS_HEADERS,
            },
          });
        }

        // 10. Branch & Owner Controls + Full Product & Option Groups CRUD
        const branchStatusMatch = path.match(/^\/api\/v1\/branches\/([^/]+)\/status$/);
        if (method === 'PATCH' && branchStatusMatch) {
          const actor = await requireAuth(req, ['branch_staff', 'owner'], nowMs);
          const targetBranchId = branchStatusMatch[1];
          if (
            actor.role === 'branch_staff' &&
            actor.branchId !== targetBranchId
          ) {
            throw new AuthValidationError('لا يمكنك تعديل إعدادات فرع آخر', 403);
          }
          const body = await parseJsonBody(req);
          if (
            actor.role === 'owner' &&
            (body.nameAr !== undefined ||
              body.addressAr !== undefined ||
              body.lat !== undefined ||
              body.lng !== undefined ||
              body.deliveryRadiusKm !== undefined ||
              body.deliveryFeePiasters !== undefined ||
              body.zones !== undefined)
          ) {
            requireSensitiveOtpIfEnabled(actor, nowMs);
          }
          const before = await catalog.getBranchById(targetBranchId);
          const branch = await catalog.updateBranchSettings({
            branchId: targetBranchId,
            nameAr: typeof body.nameAr === 'string' ? body.nameAr : undefined,
            nameEn: typeof body.nameEn === 'string' ? body.nameEn : undefined,
            addressAr: typeof body.addressAr === 'string' ? body.addressAr : undefined,
            lat: typeof body.lat === 'number' ? body.lat : undefined,
            lng: typeof body.lng === 'number' ? body.lng : undefined,
            deliveryRadiusKm:
              typeof body.deliveryRadiusKm === 'number' ? body.deliveryRadiusKm : undefined,
            zones: Array.isArray(body.zones) ? body.zones.map(String) : undefined,
            deliveryFeePiasters:
              typeof body.deliveryFeePiasters === 'number'
                ? body.deliveryFeePiasters
                : undefined,
            prepBaseMinutes:
              typeof body.prepBaseMinutes === 'number' ? body.prepBaseMinutes : undefined,
            isOpen: typeof body.isOpen === 'boolean' ? body.isOpen : undefined,
            maxActiveOrders:
              typeof body.maxActiveOrders === 'number' ? body.maxActiveOrders : undefined,
            printerIp: typeof body.printerIp === 'string' ? body.printerIp : undefined,
            printerPort: typeof body.printerPort === 'number' ? body.printerPort : undefined,
          });
          auditLog({
            actorId: actor.id,
            actorRole: actor.role,
            action: 'branch_settings_update',
            targetType: 'branch',
            targetId: branch.id,
            branchId: branch.id,
            meta: before
              ? {
                  nameArBefore: before.nameAr,
                  nameArAfter: branch.nameAr,
                  addressArBefore: before.addressAr,
                  addressArAfter: branch.addressAr,
                  latBefore: before.lat,
                  lngBefore: before.lng,
                  latAfter: branch.lat,
                  lngAfter: branch.lng,
                  radiusKmBefore: before.deliveryRadiusKm,
                  radiusKmAfter: branch.deliveryRadiusKm,
                  feePiastersBefore: before.deliveryFeePiasters,
                  feePiastersAfter: branch.deliveryFeePiasters,
                }
              : {},
          });
          return jsonResponse(200, { ok: true, branch }, origin);
        }

        if (method === 'POST' && path === '/api/v1/branches') {
          const owner = await requireAuth(req, ['owner'], nowMs);
          requireSensitiveOtpIfEnabled(owner, nowMs);
          const body = await parseJsonBody(req);
          const branch = await catalog.createBranch({
            id: typeof body.id === 'string' ? body.id : undefined,
            nameAr: String(body.nameAr ?? ''),
            nameEn: String(body.nameEn ?? body.nameAr ?? ''),
            addressAr: String(body.addressAr ?? ''),
            // Exact pin required: missing/invalid coordinates are rejected
            // by the repository instead of defaulting to a guessed location.
            lat: typeof body.lat === 'number' ? body.lat : Number.NaN,
            lng: typeof body.lng === 'number' ? body.lng : Number.NaN,
            deliveryRadiusKm: Number(body.deliveryRadiusKm ?? 8.5),
            zones: Array.isArray(body.zones) ? body.zones.map(String) : [],
            deliveryFeePiasters: Number(body.deliveryFeePiasters ?? 2500),
            prepBaseMinutes:
              typeof body.prepBaseMinutes === 'number' ? body.prepBaseMinutes : 15,
            maxActiveOrders:
              typeof body.maxActiveOrders === 'number' ? body.maxActiveOrders : 25,
            printerIp: typeof body.printerIp === 'string' ? body.printerIp : '',
            printerPort: typeof body.printerPort === 'number' ? body.printerPort : 9100,
          });
          auditLog({ actorId: owner.id, actorRole: owner.role, action: 'branch_create', targetType: 'branch', targetId: branch.id, branchId: branch.id });
          return jsonResponse(201, { ok: true, branch }, origin);
        }

        // Courier registration code for display in the restaurant app.
        // Owner: any branch (branchId required). Branch staff: own branch
        // only, fail closed on mismatch. Customer/courier: forbidden.
        // The UI fetches on open / expiry countdown / rotation event only.
        if (method === 'GET' && path === '/api/v1/admin/courier-registration-code') {
          const actor = await requireAuth(req, ['owner', 'branch_staff'], nowMs);
          const rl = await enforceRateLimit(
            'courier_code_view',
            actor.id,
            30,
            60_000,
            origin,
            nowMs,
          );
          if (rl) return rl;

          const requestedBranchId = url.searchParams.get('branchId')?.trim() || null;
          let branchId: string;
          if (actor.role === 'owner') {
            if (!requestedBranchId) {
              throw new AuthValidationError(
                'حدد الفرع لعرض كود تسجيل الدليفري الخاص به',
                400,
                'COURIER_BRANCH_REQUIRED',
              );
            }
            branchId = requestedBranchId;
          } else {
            if (!actor.branchId) {
              throw new AuthValidationError('حساب موظف الفرع غير مرتبط بفرع', 403);
            }
            if (requestedBranchId && requestedBranchId !== actor.branchId) {
              throw new AuthValidationError('لا يمكنك عرض كود تسجيل دليفري لفرع آخر', 403);
            }
            branchId = actor.branchId;
          }

          const current = await courierCodes.getCurrentCode(branchId, nowMs);
          auditLog({
            actorId: actor.id,
            actorRole: actor.role,
            action: 'courier_registration_code_viewed',
            targetType: 'branch',
            targetId: branchId,
            branchId,
          });
          if (current.rotated && current.rotationReason) {
            await announceCourierCodeRotation(branchId, current.rotationReason, actor);
          }
          return jsonResponse(
            200,
            {
              ok: true,
              branchId: current.branchId,
              code: current.code,
              expiresAt: current.expiresAt,
              serverTimeMs: nowMs,
              ttlSeconds: current.ttlSeconds,
            },
            origin,
          );
        }

        if (method === 'GET' && path === '/api/v1/admin/staff') {
          await requireAuth(req, ['owner'], nowMs);
          const staff = await users.listStaffAccounts();
          const payload = { ok: true, staff };
          const etag = await computeWeakEtag(payload);
          if (req.headers.get('If-None-Match') === etag) {
            return notModifiedResponse(etag, origin, 'private, no-cache');
          }
          return jsonResponse(200, payload, origin, {
            ETag: etag,
            'Cache-Control': 'private, no-cache',
          });
        }

        if (method === 'POST' && path === '/api/v1/admin/staff') {
          const owner = await requireAuth(req, ['owner'], nowMs);
          requireSensitiveOtpIfEnabled(owner, nowMs);
          const body = await parseJsonBody(req);
          const role = body.role === 'owner' ? 'owner' : 'branch_staff';
          const created = await users.createStaffAccount({
            name: String(body.name ?? ''),
            phone: String(body.phone ?? ''),
            password: String(body.password ?? ''),
            role,
            branchId: typeof body.branchId === 'string' ? body.branchId : null,
            nowMs,
          });
          auditLog({ actorId: owner.id, actorRole: owner.role, action: 'staff_create', targetType: 'user', targetId: created.id, branchId: created.branchId, meta: { role: created.role } });
          return jsonResponse(201, { ok: true, user: created }, origin);
        }

        const branchChoiceMatch = path.match(
          /^\/api\/v1\/branches\/([^/]+)\/items\/([^/]+)\/choices\/([^/]+)$/,
        );
        if (method === 'PATCH' && branchChoiceMatch) {
          const actor = await requireAuth(req, ['branch_staff', 'owner'], nowMs);
          const [, branchId, itemId, choiceId] = branchChoiceMatch;
          if (actor.role === 'branch_staff' && actor.branchId !== branchId) {
            throw new AuthValidationError('لا يمكنك تعديل إضافات فرع آخر', 403);
          }
          const body = await parseJsonBody(req);
          const item = await catalog.updateBranchChoiceAvailability({
            branchId,
            itemId,
            choiceId,
            isAvailable: body.isAvailable !== false,
          });
          return jsonResponse(200, { ok: true, item }, origin);
        }

        const branchItemMatch = path.match(/^\/api\/v1\/branches\/([^/]+)\/items\/([^/]+)$/);
        if (method === 'PATCH' && branchItemMatch) {
          const actor = await requireAuth(req, ['branch_staff', 'owner'], nowMs);
          const [, branchId, itemId] = branchItemMatch;
          if (actor.role === 'branch_staff' && actor.branchId !== branchId) {
            throw new AuthValidationError('لا يمكنك تعديل منيو فرع آخر', 403);
          }
          const body = await parseJsonBody(req);
          if (actor.role === 'owner' && body.requestOverridePricePiasters !== undefined) {
            requireSensitiveOtpIfEnabled(actor, nowMs);
          }
          const item = await catalog.updateBranchItemControl({
            branchId,
            itemId,
            actorId: actor.id,
            actorRole: actor.role,
            isAvailable: typeof body.isAvailable === 'boolean' ? body.isAvailable : undefined,
            requestOverridePricePiasters:
              body.requestOverridePricePiasters === null
                ? null
                : typeof body.requestOverridePricePiasters === 'number'
                  ? body.requestOverridePricePiasters
                  : undefined,
          });
          return jsonResponse(200, { ok: true, item }, origin);
        }

        const priceDecisionMatch = path.match(
          /^\/api\/v1\/admin\/price-overrides\/([^/]+)\/([^/]+)\/decision$/,
        );
        if (method === 'POST' && priceDecisionMatch) {
          const owner = await requireAuth(req, ['owner'], nowMs);
          requireSensitiveOtpIfEnabled(owner, nowMs);
          const body = await parseJsonBody(req);
          const item = await catalog.decidePriceOverride({
            branchId: priceDecisionMatch[1],
            itemId: priceDecisionMatch[2],
            ownerId: owner.id,
            approve: Boolean(body.approve),
          });
          auditLog({ actorId: owner.id, actorRole: owner.role, action: 'price_override_decision', targetType: 'menu_item', targetId: item.id, branchId: priceDecisionMatch[1], meta: { approve: Boolean(body.approve) } });
          return jsonResponse(200, { ok: true, item }, origin);
        }

        if (method === 'POST' && path === '/api/v1/admin/categories') {
          const owner = await requireAuth(req, ['owner'], nowMs);
          requireSensitiveOtpIfEnabled(owner, nowMs);
          const body = await parseJsonBody(req);
          const category = await catalog.createCategory({
            id: typeof body.id === 'string' ? body.id : undefined,
            nameAr: String(body.nameAr ?? ''),
            nameEn: typeof body.nameEn === 'string' ? body.nameEn : undefined,
            iconKey: typeof body.iconKey === 'string' ? body.iconKey : undefined,
            tintHex: typeof body.tintHex === 'string' ? body.tintHex : undefined,
            sortOrder: typeof body.sortOrder === 'number' ? body.sortOrder : undefined,
          });
          auditLog({ actorId: owner.id, actorRole: owner.role, action: 'category_create', targetType: 'category', targetId: category.id });
          return jsonResponse(201, { ok: true, category }, origin);
        }

        if (method === 'GET' && path === '/api/v1/admin/menu-items') {
          await requireAuth(req, ['owner', 'branch_staff'], nowMs);
          const branchId = url.searchParams.get('branchId');
          const [categories, items] = await Promise.all([
            catalog.listCategories(),
            catalog.listAllMenuItemsForAdmin(branchId),
          ]);
          const payload = { ok: true, categories, items };
          const etag = await computeWeakEtag(payload);
          if (req.headers.get('If-None-Match') === etag) {
            return notModifiedResponse(etag, origin, 'private, no-cache');
          }
          return jsonResponse(200, payload, origin, {
            ETag: etag,
            'Cache-Control': 'private, no-cache',
          });
        }

        if (method === 'POST' && path === '/api/v1/admin/menu-items') {
          const owner = await requireAuth(req, ['owner'], nowMs);
          requireSensitiveOtpIfEnabled(owner, nowMs);
          const body = await parseJsonBody(req);
          const item = await catalog.createMenuItem({
            id: typeof body.id === 'string' ? body.id : undefined,
            categoryId: String(body.categoryId ?? 'koshary'),
            nameAr: String(body.nameAr ?? ''),
            nameEn: typeof body.nameEn === 'string' ? body.nameEn : undefined,
            descriptionAr: String(body.descriptionAr ?? ''),
            descriptionEn:
              typeof body.descriptionEn === 'string' ? body.descriptionEn : undefined,
            ingredientsAr:
              typeof body.ingredientsAr === 'string' ? body.ingredientsAr : undefined,
            basePricePiasters: Number(body.basePricePiasters ?? 0),
            calories: typeof body.calories === 'number' ? body.calories : 0,
            prepMinutes: typeof body.prepMinutes === 'number' ? body.prepMinutes : 12,
            rating: typeof body.rating === 'number' ? body.rating : 4.8,
            reviewsLabel: typeof body.reviewsLabel === 'string' ? body.reviewsLabel : 'جديد',
            imageUrl: typeof body.imageUrl === 'string' ? body.imageUrl : '',
            forYou: typeof body.forYou === 'boolean' ? body.forYou : true,
            branchOnlyId:
              typeof body.branchOnlyId === 'string' && body.branchOnlyId.length > 0
                ? body.branchOnlyId
                : null,
            sortOrder: typeof body.sortOrder === 'number' ? body.sortOrder : 0,
            isActive: typeof body.isActive === 'boolean' ? body.isActive : true,
            options: body.options,
          });
          auditLog({ actorId: owner.id, actorRole: owner.role, action: 'menu_item_create', targetType: 'menu_item', targetId: item.id });
          return jsonResponse(201, { ok: true, itemId: item.id, item }, origin);
        }

        const adminMenuItemMatch = path.match(/^\/api\/v1\/admin\/menu-items\/([^/]+)$/);
        if (method === 'PATCH' && adminMenuItemMatch) {
          const owner = await requireAuth(req, ['owner'], nowMs);
          requireSensitiveOtpIfEnabled(owner, nowMs);
          const body = await parseJsonBody(req);
          const item = await catalog.updateMenuItem({
            itemId: adminMenuItemMatch[1],
            categoryId: typeof body.categoryId === 'string' ? body.categoryId : undefined,
            nameAr: typeof body.nameAr === 'string' ? body.nameAr : undefined,
            nameEn: typeof body.nameEn === 'string' ? body.nameEn : undefined,
            descriptionAr:
              typeof body.descriptionAr === 'string' ? body.descriptionAr : undefined,
            descriptionEn:
              typeof body.descriptionEn === 'string' ? body.descriptionEn : undefined,
            ingredientsAr:
              typeof body.ingredientsAr === 'string' ? body.ingredientsAr : undefined,
            basePricePiasters:
              typeof body.basePricePiasters === 'number' ? body.basePricePiasters : undefined,
            calories: typeof body.calories === 'number' ? body.calories : undefined,
            prepMinutes: typeof body.prepMinutes === 'number' ? body.prepMinutes : undefined,
            rating: typeof body.rating === 'number' ? body.rating : undefined,
            reviewsLabel: typeof body.reviewsLabel === 'string' ? body.reviewsLabel : undefined,
            imageUrl: typeof body.imageUrl === 'string' ? body.imageUrl : undefined,
            forYou: typeof body.forYou === 'boolean' ? body.forYou : undefined,
            branchOnlyId:
              body.branchOnlyId === null
                ? null
                : typeof body.branchOnlyId === 'string'
                  ? body.branchOnlyId
                  : undefined,
            sortOrder: typeof body.sortOrder === 'number' ? body.sortOrder : undefined,
            isActive: typeof body.isActive === 'boolean' ? body.isActive : undefined,
            options: body.options !== undefined ? body.options : undefined,
          });
          auditLog({ actorId: owner.id, actorRole: owner.role, action: 'menu_item_update', targetType: 'menu_item', targetId: item.id });
          return jsonResponse(200, { ok: true, item }, origin);
        }

        if (method === 'GET' && path === '/api/v1/admin/dashboard') {
          await requireAuth(req, ['owner'], nowMs);
          await orders.sweepAndEscalateOverdueOrders({
            autoTransferAfterMs: config.autoTransferSeconds * 1000,
            slaAcceptSeconds: config.slaAcceptSeconds,
            nowMs,
          });
          const dashboard = await orders.getOwnerDashboard(nowMs);
          return jsonResponse(200, { ok: true, ...dashboard }, origin);
        }

        // 11. Courier Endpoints
        if (method === 'PATCH' && path === '/api/v1/courier/status') {
          const courier = await requireAuth(req, ['courier'], nowMs);
          const body = await parseJsonBody(req);
          const presencePin = optionalValidPin(
            typeof body.lat === 'number' ? body.lat : null,
            typeof body.lng === 'number' ? body.lng : null,
            'موقع المندوب',
          );
          const updated = await users.updateCourierPresence({
            courierId: courier.id,
            isOnline: typeof body.isOnline === 'boolean' ? body.isOnline : courier.isOnline,
            lat: presencePin?.lat ?? null,
            lng: presencePin?.lng ?? null,
          });
          return jsonResponse(200, { ok: true, user: updated }, origin);
        }

        if (method === 'GET' && path === '/api/v1/courier/ready-orders') {
          const courier = await requireAuth(req, ['courier'], nowMs);
          const latParam = url.searchParams.get('lat');
          const lngParam = url.searchParams.get('lng');
          const courierPin = optionalValidPin(
            latParam ? Number(latParam) : null,
            lngParam ? Number(lngParam) : null,
            'موقع المندوب',
          );
          const readyOrders = await orders.listReadyOrdersForCourier({
            courier,
            lat: courierPin?.lat ?? null,
            lng: courierPin?.lng ?? null,
            nowMs,
          });
          return jsonResponse(
            200,
            {
              ok: true,
              isOnline: courier.isOnline,
              orders: readyOrders,
            },
            origin,
          );
        }

        const pickupMatch = path.match(/^\/api\/v1\/courier\/orders\/([^/]+)\/pickup$/);
        if (method === 'POST' && pickupMatch) {
          const courier = await requireAuth(req, ['courier'], nowMs);
          const order = await orders.courierPickupOrder({
            orderId: pickupMatch[1],
            courier,
            nowMs,
          });
          return jsonResponse(200, { ok: true, order }, origin);
        }

        const deliverMatch = path.match(/^\/api\/v1\/courier\/orders\/([^/]+)\/deliver$/);
        if (method === 'POST' && deliverMatch) {
          const courier = await requireAuth(req, ['courier'], nowMs);
          const rl = await enforceRateLimit(
            'deliver_pin',
            `${courier.id}:${deliverMatch[1]}`,
            6,
            60_000,
            origin,
            nowMs,
          );
          if (rl) return rl;

          const body = await parseJsonBody(req);
          if (body.geofenceOverride !== undefined || body.overrideReason !== undefined) {
            throw new AuthValidationError(
              'لا يمكن للمندوب تجاوز نطاق التسليم بنفسه — تواصل مع مدير الفرع',
              403,
              'GEOFENCE_OVERRIDE_FORBIDDEN',
            );
          }
          const order = await orders.courierDeliverOrder({
            orderId: deliverMatch[1],
            courier,
            confirmationPin: String(body.pin ?? ''),
            lat: typeof body.lat === 'number' ? body.lat : null,
            lng: typeof body.lng === 'number' ? body.lng : null,
            accuracyMeters:
              typeof body.accuracyMeters === 'number' ? body.accuracyMeters : null,
            nowMs,
          });
          return jsonResponse(200, { ok: true, order }, origin);
        }

        const failDeliveryMatch = path.match(
          /^\/api\/v1\/courier\/orders\/([^/]+)\/fail-delivery$/,
        );
        if (method === 'POST' && failDeliveryMatch) {
          const courier = await requireAuth(req, ['courier'], nowMs);
          const body = await parseJsonBody(req);
          const order = await orders.courierReportDeliveryFailed({
            orderId: failDeliveryMatch[1],
            courier,
            reason: String(body.reason ?? ''),
            note: typeof body.note === 'string' ? body.note : '',
            nowMs,
          });
          return jsonResponse(200, { ok: true, order }, origin);
        }

        if (method === 'GET' && path === '/api/v1/courier/cash-summary') {
          const courier = await requireAuth(req, ['courier'], nowMs);
          const summary = await orders.getCourierCashSummary(courier);
          return jsonResponse(200, { ok: true, ...summary }, origin);
        }

        if (method === 'POST' && path === '/api/v1/courier/settlements') {
          const courier = await requireAuth(req, ['courier'], nowMs);
          const body = await parseJsonBody(req);
          const summary = await orders.settleCourierCash({
            courier,
            notes: typeof body.notes === 'string' ? body.notes : '',
            nowMs,
          });
          return jsonResponse(201, { ok: true, ...summary }, origin);
        }

        // 12. Media Upload, Magic-Byte Validation, Storage (R2 / D1) & Immutable Serving
        if (method === 'POST' && path === '/api/v1/media/validate-upload') {
          await requireAuth(req, ['owner', 'branch_staff'], nowMs);
          const contentType = req.headers.get('Content-Type') ?? '';
          const buffer = await req.arrayBuffer();
          const check = validateImageUpload(contentType, new Uint8Array(buffer));
          if (!check.ok) {
            return jsonResponse(check.statusCode, { ok: false, error: check.reasonAr }, origin);
          }
          return jsonResponse(
            200,
            {
              ok: true,
              detectedMime: check.detectedMime,
              sizeBytes: buffer.byteLength,
            },
            origin,
          );
        }

        if (method === 'POST' && path === '/api/v1/media/upload') {
          const actor = await requireAuth(req, ['owner', 'branch_staff'], nowMs);
          const rl = await enforceRateLimit('media_upload', actor.id, 15, 60_000, origin, nowMs);
          if (rl) return rl;

          const contentType = req.headers.get('Content-Type') ?? '';
          const buffer = await req.arrayBuffer();
          const bytes = new Uint8Array(buffer);
          const check = validateImageUpload(contentType, bytes);
          if (!check.ok || !check.detectedMime) {
            return jsonResponse(check.statusCode, { ok: false, error: check.reasonAr }, origin);
          }

          const stored = await media.storeImage({
            bytes,
            mimeType: check.detectedMime,
            uploadedBy: actor.id,
            nowMs,
          });
          auditLog({ actorId: actor.id, actorRole: actor.role, action: 'media_upload', targetType: 'media', targetId: stored.id, meta: { sizeBytes: stored.sizeBytes } });
          return jsonResponse(
            201,
            {
              ok: true,
              assetId: stored.id,
              imageUrl: `${url.origin}${stored.urlPath}`,
              relativePath: stored.urlPath,
              detectedMime: check.detectedMime,
              sizeBytes: stored.sizeBytes,
            },
            origin,
          );
        }

        const mediaGetMatch = path.match(/^\/api\/v1\/media\/([^/]+)$/);
        if (method === 'GET' && mediaGetMatch) {
          const assetId = mediaGetMatch[1];
          const inm = req.headers.get('If-None-Match');
          const etag = `"${assetId}"`;
          if (inm === etag) {
            return new Response(null, {
              status: 304,
              headers: {
                ETag: etag,
                'Cache-Control': 'public, max-age=31536000, immutable',
                ...(origin ? { 'Access-Control-Allow-Origin': origin, Vary: 'Origin' } : {}),
              },
            });
          }
          const loaded = await media.loadImage(assetId);
          if (!loaded) {
            return jsonResponse(404, { ok: false, error: 'الصورة غير موجودة' }, origin);
          }
          return new Response(loaded.bytes, {
            status: 200,
            headers: {
              'Content-Type': loaded.mimeType,
              'Content-Length': String(loaded.sizeBytes),
              ETag: etag,
              'Cache-Control': 'public, max-age=31536000, immutable',
              'X-Content-Type-Options': 'nosniff',
              ...(origin ? { 'Access-Control-Allow-Origin': origin, Vary: 'Origin' } : {}),
            },
          });
        }

        return jsonResponse(404, { ok: false, error: 'نقطة النهاية غير موجودة' }, origin);
      } catch (err) {
        let status = 500;
        let message = 'حدث خطأ داخلي في الخادم';
        let code = 'INTERNAL_ERROR';
        let details: Record<string, unknown> = {};

        if (err instanceof AuthValidationError) {
          status = err.statusCode;
          message = err.message;
          code = err.errorCode;
        } else if (err instanceof PricingValidationError) {
          status = 400;
          message = err.message;
          code = 'PRICING_ERROR';
        } else if (err instanceof BranchRoutingError) {
          status = 422;
          message = err.message;
          code = 'ROUTING_ERROR';
        } else if (err instanceof OrderTransitionError) {
          status = err.statusCode;
          message = err.message;
          code = err.errorCode;
          details = err.details ?? {};
        } else if (
          err instanceof Error &&
          typeof (err as { statusCode?: unknown }).statusCode === 'number'
        ) {
          status = (err as { statusCode: number }).statusCode;
          message = err.message;
          const maybeCode = (err as { errorCode?: unknown }).errorCode;
          code = typeof maybeCode === 'string' && maybeCode ? maybeCode : 'REQUEST_REJECTED';
          const maybeDetails = (err as { details?: unknown }).details;
          if (maybeDetails && typeof maybeDetails === 'object' && !Array.isArray(maybeDetails)) {
            details = maybeDetails as Record<string, unknown>;
          }
        } else if (err instanceof Error && err.message) {
          status = 400;
          message = err.message.slice(0, 300);
          code = 'BAD_REQUEST';
        }

        console.log(
          JSON.stringify({
            level: status >= 500 ? 'error' : 'warn',
            requestId,
            method,
            path,
            status,
            code,
            durationMs: Date.now() - startMs,
          }),
        );

        return jsonResponse(
          status,
          { ok: false, code, error: message, requestId, ...details },
          origin,
        );
      }
    },
  };
}
