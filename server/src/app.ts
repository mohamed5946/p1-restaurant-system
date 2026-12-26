import { ensureDemoAccountsSeeded } from './bootstrap.ts';
import type { IDatabaseAdapter } from './contracts/database.ts';
import { BranchRoutingError, BranchRoutingService } from './domain/routing.ts';
import { PricingValidationError } from './domain/pricing.ts';
import { OrderTransitionError } from './domain/state_machine.ts';
import type { RequestedOrderItem, UserRecord, UserRole } from './domain/types.ts';
import { CatalogRepository } from './repositories/catalog_repository.ts';
import { OrderRepository } from './repositories/order_repository.ts';
import { AuthValidationError, UserRepository } from './repositories/user_repository.ts';
import { signAuthToken, validateImageUpload, verifyAuthToken } from './security/crypto.ts';
import { SlidingWindowRateLimiter } from './security/rate_limiter.ts';

export interface AppConfig {
  readonly jwtSecret: string;
  readonly slaAcceptSeconds: number;
  readonly autoTransferSeconds: number;
  readonly demoOtpHint: boolean;
  readonly allowedOrigin: string;
  readonly seedPasscodePrefix?: string;
}

const CORS_HEADERS: Readonly<Record<string, string>> = {
  'Access-Control-Allow-Methods': 'GET, POST, PATCH, DELETE, OPTIONS',
  'Access-Control-Allow-Headers': 'Content-Type, Authorization, Idempotency-Key, X-Client-App',
  'Access-Control-Max-Age': '86400',
};

function jsonResponse(
  status: number,
  payload: Record<string, unknown>,
  originHeader: string,
  extraHeaders: Readonly<Record<string, string>> = {},
): Response {
  return new Response(JSON.stringify(payload), {
    status,
    headers: {
      'Content-Type': 'application/json; charset=utf-8',
      'Cache-Control': 'no-store',
      'X-Content-Type-Options': 'nosniff',
      'Access-Control-Allow-Origin': originHeader,
      ...CORS_HEADERS,
      ...extraHeaders,
    },
  });
}

async function parseJsonBody(req: Request): Promise<Record<string, unknown>> {
  const text = await req.text();
  if (!text || text.trim().length === 0) return {};
  if (text.length > 256 * 1024) {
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

export function createApp(db: IDatabaseAdapter, config: AppConfig) {
  const users = new UserRepository(db);
  const catalog = new CatalogRepository(db);
  const orders = new OrderRepository(db, catalog);
  const routing = new BranchRoutingService();
  const rateLimiter = new SlidingWindowRateLimiter(db);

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
      throw new AuthValidationError(
        `غير مصرح لدور (${user.role}) بتنفيذ هذا الإجراء`,
        403,
      );
    }
    return user;
  }

  async function enforceRateLimit(
    scope: string,
    subject: string,
    maxRequests: number,
    windowMs: number,
    origin: string,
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

  return {
    async handle(req: Request, nowMs: number = Date.now()): Promise<Response> {
      const startMs = Date.now();
      const requestId = crypto.randomUUID();
      const url = new URL(req.url);
      const path = url.pathname.replace(/\/+$/, '') || '/';
      const method = req.method.toUpperCase();
      const origin = config.allowedOrigin || '*';

      if (method === 'OPTIONS') {
        return new Response(null, {
          status: 204,
          headers: {
            'Access-Control-Allow-Origin': origin,
            ...CORS_HEADERS,
          },
        });
      }

      // Block accidental sensitive file probes
      if (path.includes('/.') || path.endsWith('.env') || path.endsWith('.sql')) {
        return jsonResponse(404, { ok: false, error: 'المسار غير موجود' }, origin);
      }

      try {
        await ensureDemoAccountsSeeded(db, config.seedPasscodePrefix);

        // 1. Health check
        if (method === 'GET' && (path === '/' || path === '/api/v1/health')) {
          const branches = await catalog.listBranches();
          return jsonResponse(
            200,
            {
              ok: true,
              service: 'p1-restaurant-api',
              requestId,
              serverTimeMs: nowMs,
              branchesCount: branches.length,
            },
            origin,
          );
        }

        // 2. Auth: Register (Customer or Courier)
        if (method === 'POST' && path === '/api/v1/auth/register') {
          const rl = await enforceRateLimit('auth_register', getClientIp(req), 10, 60_000, origin, nowMs);
          if (rl) return rl;

          const body = await parseJsonBody(req);
          const role = String(body.role ?? 'customer');
          if (role !== 'customer' && role !== 'courier') {
            throw new AuthValidationError('التسجيل متاح للعميل أو الدليفري فقط', 403);
          }
          const user = await users.register({
            name: String(body.name ?? ''),
            phone: String(body.phone ?? ''),
            password: String(body.password ?? ''),
            role,
            nowMs,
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
          return jsonResponse(201, { ok: true, token, user }, origin);
        }

        // 3. Auth: Login
        if (method === 'POST' && path === '/api/v1/auth/login') {
          const rl = await enforceRateLimit('auth_login', getClientIp(req), 12, 60_000, origin, nowMs);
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
          return jsonResponse(200, { ok: true, token, user }, origin);
        }

        // 4. Auth: Current Session
        if (method === 'GET' && path === '/api/v1/auth/me') {
          const user = await requireAuth(req, undefined, nowMs);
          return jsonResponse(200, { ok: true, user }, origin);
        }

        // 5. Auth: 6-Digit Identity OTP Request & Verify
        if (method === 'POST' && path === '/api/v1/auth/otp/request') {
          const rl = await enforceRateLimit('otp_req', getClientIp(req), 6, 60_000, origin, nowMs);
          if (rl) return rl;

          const body = await parseJsonBody(req);
          const challenge = await users.createOtpChallenge({
            phone: String(body.phone ?? ''),
            purpose: String(body.purpose ?? 'identity_verify'),
            nowMs,
          });
          return jsonResponse(
            200,
            {
              ok: true,
              sent: true,
              expiresAt: challenge.expiresAt,
              ...(config.demoOtpHint ? { demoCode: challenge.code } : {}),
            },
            origin,
          );
        }

        if (method === 'POST' && path === '/api/v1/auth/otp/verify') {
          const rl = await enforceRateLimit('otp_verify', getClientIp(req), 12, 60_000, origin, nowMs);
          if (rl) return rl;

          const body = await parseJsonBody(req);
          const result = await users.verifyOtpChallenge({
            phone: String(body.phone ?? ''),
            purpose: String(body.purpose ?? 'identity_verify'),
            code: String(body.code ?? ''),
            nowMs,
          });
          return jsonResponse(result.verified ? 200 : result.lockedUntil > nowMs ? 423 : 400, {
            ok: result.verified,
            ...result,
          }, origin);
        }

        // 6. Public/Customer: Branches & Server-Authoritative Branch Routing + Menu
        if (method === 'GET' && path === '/api/v1/branches') {
          const branches = await catalog.listBranches();
          return jsonResponse(200, { ok: true, branches }, origin);
        }

        if (method === 'POST' && path === '/api/v1/routing/resolve') {
          const body = await parseJsonBody(req);
          const branches = await catalog.listBranches();
          const menusByBranch = await catalog.getMenusByBranchMap(branches);
          const reqItems = Array.isArray(body.items)
            ? body.items.map((x) => String((x as Record<string, unknown>).itemId ?? ''))
            : [];

          const decision = routing.resolve({
            branches,
            menusByBranchId: menusByBranch,
            lat: typeof body.lat === 'number' ? body.lat : null,
            lng: typeof body.lng === 'number' ? body.lng : null,
            area: typeof body.area === 'string' ? body.area : null,
            street: typeof body.street === 'string' ? body.street : null,
            manualBranchId: typeof body.manualBranchId === 'string' ? body.manualBranchId : null,
            requiredItemIds: reqItems.filter((id) => id.length > 0),
          });

          const [categories, items, vouchers] = await Promise.all([
            catalog.listCategories(),
            catalog.listMenuForBranch(decision.selectedBranch.id, false),
            catalog.listActiveVouchers(),
          ]);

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
          const branchId = url.searchParams.get('branchId') ?? 'br_nasr';
          const includeAll = url.searchParams.get('includeUnavailable') === '1';
          const [branch, categories, items, vouchers] = await Promise.all([
            catalog.getBranchById(branchId),
            catalog.listCategories(),
            catalog.listMenuForBranch(branchId, includeAll),
            catalog.listActiveVouchers(),
          ]);
          if (!branch) {
            return jsonResponse(404, { ok: false, error: 'الفرع غير موجود' }, origin);
          }
          return jsonResponse(200, { ok: true, branch, categories, items, vouchers }, origin);
        }

        // 7. Orders: Create (Customer only + Idempotency + Deterministic Piaster Math)
        if (method === 'POST' && path === '/api/v1/orders') {
          const customer = await requireAuth(req, ['customer'], nowMs);
          const rl = await enforceRateLimit('create_order', customer.id, 15, 60_000, origin, nowMs);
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
            };
          });

          const created = await orders.createOrder({
            customer,
            idempotencyKey,
            lat: typeof body.lat === 'number' ? body.lat : null,
            lng: typeof body.lng === 'number' ? body.lng : null,
            label: String(body.label ?? 'عنواني'),
            area: String(body.area ?? ''),
            street: String(body.street ?? ''),
            manualBranchId: typeof body.manualBranchId === 'string' ? body.manualBranchId : null,
            voucherCode: typeof body.voucherCode === 'string' ? body.voucherCode : null,
            customerNote: typeof body.customerNote === 'string' ? body.customerNote : '',
            items,
            slaAcceptSeconds: config.slaAcceptSeconds,
            nowMs,
          });

          return jsonResponse(
            created.deduplicated ? 200 : 201,
            { ok: true, ...created },
            origin,
          );
        }

        // 8. Orders: List & Overdue Escalation Sweep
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

        // Single Order Detail
        const orderDetailMatch = path.match(/^\/api\/v1\/orders\/([^/]+)$/);
        if (method === 'GET' && orderDetailMatch) {
          const viewer = await requireAuth(req, undefined, nowMs);
          const order = await orders.getOrderDetail(orderDetailMatch[1], viewer, nowMs);
          return jsonResponse(200, { ok: true, order }, origin);
        }

        // Branch Accept Order -> Preparing + Automatic Receipt Payload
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

        // Branch Mark Order Ready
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

        // Branch / Owner Transfer Order to Another Branch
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

        // 9. Notifications (Customer / All Users)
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

        // 10. Branch & Owner Controls (Open/Close, Capacity, Printer IP, Menu Availability, Price Overrides)
        const branchStatusMatch = path.match(/^\/api\/v1\/branches\/([^/]+)\/status$/);
        if (method === 'PATCH' && branchStatusMatch) {
          const actor = await requireAuth(req, ['branch_staff', 'owner'], nowMs);
          const targetBranchId = branchStatusMatch[1];
          if (
            actor.role === 'branch_staff' &&
            actor.branchId &&
            actor.branchId !== targetBranchId
          ) {
            throw new AuthValidationError('لا يمكنك تعديل إعدادات فرع آخر', 403);
          }
          const body = await parseJsonBody(req);
          const branch = await catalog.updateBranchSettings({
            branchId: targetBranchId,
            isOpen: typeof body.isOpen === 'boolean' ? body.isOpen : undefined,
            maxActiveOrders:
              typeof body.maxActiveOrders === 'number' ? body.maxActiveOrders : undefined,
            printerIp: typeof body.printerIp === 'string' ? body.printerIp : undefined,
            printerPort: typeof body.printerPort === 'number' ? body.printerPort : undefined,
          });
          return jsonResponse(200, { ok: true, branch }, origin);
        }

        if (method === 'POST' && path === '/api/v1/branches') {
          await requireAuth(req, ['owner'], nowMs);
          const body = await parseJsonBody(req);
          const branch = await catalog.createBranch({
            nameAr: String(body.nameAr ?? ''),
            nameEn: String(body.nameEn ?? body.nameAr ?? ''),
            addressAr: String(body.addressAr ?? ''),
            lat: Number(body.lat ?? 30.05),
            lng: Number(body.lng ?? 31.33),
            deliveryRadiusKm: Number(body.deliveryRadiusKm ?? 8.5),
            zones: Array.isArray(body.zones) ? body.zones.map(String) : [],
            deliveryFeePiasters: Number(body.deliveryFeePiasters ?? 2500),
            maxActiveOrders:
              typeof body.maxActiveOrders === 'number' ? body.maxActiveOrders : 25,
          });
          return jsonResponse(201, { ok: true, branch }, origin);
        }

        const branchItemMatch = path.match(/^\/api\/v1\/branches\/([^/]+)\/items\/([^/]+)$/);
        if (method === 'PATCH' && branchItemMatch) {
          const actor = await requireAuth(req, ['branch_staff', 'owner'], nowMs);
          const [, branchId, itemId] = branchItemMatch;
          if (actor.role === 'branch_staff' && actor.branchId && actor.branchId !== branchId) {
            throw new AuthValidationError('لا يمكنك تعديل منيو فرع آخر', 403);
          }
          const body = await parseJsonBody(req);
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
          const body = await parseJsonBody(req);
          const item = await catalog.decidePriceOverride({
            branchId: priceDecisionMatch[1],
            itemId: priceDecisionMatch[2],
            ownerId: owner.id,
            approve: Boolean(body.approve),
          });
          return jsonResponse(200, { ok: true, item }, origin);
        }

        if (method === 'POST' && path === '/api/v1/admin/menu-items') {
          await requireAuth(req, ['owner'], nowMs);
          const body = await parseJsonBody(req);
          const itemId = await catalog.createMenuItem({
            categoryId: String(body.categoryId ?? 'burger'),
            nameAr: String(body.nameAr ?? ''),
            nameEn: typeof body.nameEn === 'string' ? body.nameEn : undefined,
            descriptionAr: String(body.descriptionAr ?? ''),
            basePricePiasters: Number(body.basePricePiasters ?? 10000),
            calories: typeof body.calories === 'number' ? body.calories : 420,
            prepMinutes: typeof body.prepMinutes === 'number' ? body.prepMinutes : 12,
            imageUrl: typeof body.imageUrl === 'string' ? body.imageUrl : undefined,
            branchOnlyId:
              typeof body.branchOnlyId === 'string' && body.branchOnlyId.length > 0
                ? body.branchOnlyId
                : null,
          });
          return jsonResponse(201, { ok: true, itemId }, origin);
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
          const updated = await users.updateCourierPresence({
            courierId: courier.id,
            isOnline: typeof body.isOnline === 'boolean' ? body.isOnline : courier.isOnline,
            lat: typeof body.lat === 'number' ? body.lat : null,
            lng: typeof body.lng === 'number' ? body.lng : null,
          });
          return jsonResponse(200, { ok: true, user: updated }, origin);
        }

        if (method === 'GET' && path === '/api/v1/courier/ready-orders') {
          const courier = await requireAuth(req, ['courier'], nowMs);
          const latParam = url.searchParams.get('lat');
          const lngParam = url.searchParams.get('lng');
          const readyOrders = await orders.listReadyOrdersForCourier({
            courier,
            lat: latParam ? Number(latParam) : null,
            lng: lngParam ? Number(lngParam) : null,
          });
          return jsonResponse(200, { ok: true, orders: readyOrders }, origin);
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
          const order = await orders.courierDeliverOrder({
            orderId: deliverMatch[1],
            courier,
            confirmationPin: String(body.pin ?? ''),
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

        // 12. Media Upload Security Validator (Type + Magic Bytes + 2MB Cap)
        if (method === 'POST' && path === '/api/v1/media/validate-upload') {
          await requireAuth(req, ['owner', 'branch_staff'], nowMs);
          const contentType = req.headers.get('Content-Type') ?? '';
          const buffer = await req.arrayBuffer();
          const check = validateImageUpload(contentType, new Uint8Array(buffer));
          if (!check.ok) {
            return jsonResponse(
              check.statusCode,
              { ok: false, error: check.reasonAr },
              origin,
            );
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

        return jsonResponse(404, { ok: false, error: 'نقطة النهاية غير موجودة' }, origin);
      } catch (err) {
        let status = 500;
        let message = 'حدث خطأ داخلي في الخادم';
        let code = 'INTERNAL_ERROR';

        if (err instanceof AuthValidationError) {
          status = err.statusCode;
          message = err.message;
          code = 'AUTH_ERROR';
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
          code = 'ORDER_STATE_ERROR';
        } else if (err instanceof Error && err.message) {
          status = 400;
          message = err.message;
          code = 'BAD_REQUEST';
        }

        // Structured JSON observability log — NEVER logs tokens, passwords, or secrets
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

        return jsonResponse(status, { ok: false, code, error: message, requestId }, origin);
      }
    },
  };
}
