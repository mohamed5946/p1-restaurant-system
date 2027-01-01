import { D1DatabaseAdapter, type D1DatabaseLike } from './adapters/d1_adapter.ts';
import type { R2BucketLike } from './adapters/media_storage_adapters.ts';
import { createApp } from './app.ts';
import { hubStub, type RealtimeHubNamespaceLike } from './services/realtime_hub.ts';

export { RealtimeHub } from './services/realtime_hub.ts';

export interface WorkerEnv {
  readonly DB: D1DatabaseLike;
  readonly MEDIA_BUCKET?: R2BucketLike;
  readonly REALTIME_HUB?: RealtimeHubNamespaceLike;
  readonly JWT_SECRET?: string;
  readonly OWNER_BOOTSTRAP_SECRET?: string;
  /** Comma-separated browser origins. Native apps need no CORS entry. */
  readonly ALLOWED_ORIGINS?: string;
  /** Legacy single-origin var; ALLOWED_ORIGINS wins when both are set. */
  readonly ALLOWED_ORIGIN?: string;
  readonly ENVIRONMENT?: string;
  readonly TRIAL_MODE?: string;
  readonly SLA_ACCEPT_SECONDS?: string;
  readonly AUTO_TRANSFER_SECONDS?: string;
  readonly DEMO_OTP_HINT?: string;
  readonly ALLOW_DEMO_SEED?: string;
  readonly ENFORCE_SENSITIVE_OTP?: string;
  readonly PASSWORD_PBKDF2_ITERATIONS?: string;
  readonly DELIVERY_GEOFENCE_RADIUS_METERS?: string;
  readonly LOCATION_EDIT_EXTRA_FEE_PER_KM_PIASTERS?: string;
  // FCM (secrets): service-account JSON preferred; static token is legacy.
  readonly FCM_PROJECT_ID?: string;
  readonly FCM_SERVICE_ACCOUNT_JSON?: string;
  readonly FCM_SERVICE_ACCOUNT_EMAIL?: string;
  readonly FCM_SERVICE_ACCOUNT_PRIVATE_KEY?: string;
  readonly FCM_ACCESS_TOKEN?: string;
  // OTP delivery (secrets/vars)
  readonly OTP_CHANNEL?: string;
  readonly WHATSAPP_ACCESS_TOKEN?: string;
  readonly WHATSAPP_PHONE_NUMBER_ID?: string;
  readonly WHATSAPP_TEMPLATE_NAME?: string;
  readonly WHATSAPP_TEMPLATE_LANGUAGE?: string;
  readonly WHATSAPP_APP_SECRET?: string;
  readonly SMS_PROVIDER_URL?: string;
  readonly SMS_PROVIDER_API_KEY?: string;
  readonly SMS_SENDER_ID?: string;
  readonly OTP_REVERSE_WHATSAPP_NUMBER?: string;
  readonly OTP_REVERSE_WEBHOOK_SECRET?: string;
}

interface ExecutionContextLike {
  waitUntil(promise: Promise<unknown>): void;
}

function buildApp(env: WorkerEnv, ctx?: ExecutionContextLike) {
  const db = new D1DatabaseAdapter(env.DB);
  const allowedOrigins = (env.ALLOWED_ORIGINS ?? env.ALLOWED_ORIGIN ?? '')
    .split(',')
    .map((o) => o.trim())
    .filter(Boolean);
  const iterations = Number(env.PASSWORD_PBKDF2_ITERATIONS ?? '');
  return createApp(db, {
    jwtSecret: env.JWT_SECRET ?? '',
    ownerBootstrapSecret: env.OWNER_BOOTSTRAP_SECRET,
    // Branch approval window: 10 minutes. AUTO_TRANSFER_SECONDS is the grace
    // AFTER that deadline before auto-transfer (default 300s => transfer at
    // ~15 minutes), so transfer can never fire inside the approval window.
    slaAcceptSeconds: Number(env.SLA_ACCEPT_SECONDS ?? '600') || 600,
    autoTransferSeconds: Number(env.AUTO_TRANSFER_SECONDS ?? '300') || 300,
    // Fail closed: unset ENVIRONMENT means production in the Worker, which
    // hard-disables demo OTP hint and demo seed regardless of other vars.
    environment: env.ENVIRONMENT ?? 'production',
    trialMode: env.TRIAL_MODE === 'true',
    demoOtpHint: env.DEMO_OTP_HINT === 'true',
    allowDemoSeed: env.ALLOW_DEMO_SEED === 'true',
    enforceSensitiveOtp: env.ENFORCE_SENSITIVE_OTP !== 'false',
    allowedOrigins,
    mediaBucket: env.MEDIA_BUCKET,
    realtimeHubStub: env.REALTIME_HUB ? hubStub(env.REALTIME_HUB) : undefined,
    waitUntil: ctx ? (promise) => ctx.waitUntil(promise) : undefined,
    passwordPbkdf2Iterations:
      Number.isFinite(iterations) && iterations >= 60_000 ? iterations : undefined,
    deliveryGeofenceRadiusMeters: Number(env.DELIVERY_GEOFENCE_RADIUS_METERS ?? '') || undefined,
    locationEditExtraFeePerKmPiasters:
      Number(env.LOCATION_EDIT_EXTRA_FEE_PER_KM_PIASTERS ?? '') || undefined,
    fcmConfig: {
      projectId: env.FCM_PROJECT_ID,
      serviceAccountJson: env.FCM_SERVICE_ACCOUNT_JSON,
      serviceAccountEmail: env.FCM_SERVICE_ACCOUNT_EMAIL,
      serviceAccountPrivateKey: env.FCM_SERVICE_ACCOUNT_PRIVATE_KEY,
      bearerAccessToken: env.FCM_ACCESS_TOKEN,
    },
    otpConfig: {
      channel: env.OTP_CHANNEL,
      whatsappAccessToken: env.WHATSAPP_ACCESS_TOKEN,
      whatsappPhoneNumberId: env.WHATSAPP_PHONE_NUMBER_ID,
      whatsappTemplateName: env.WHATSAPP_TEMPLATE_NAME,
      whatsappTemplateLanguage: env.WHATSAPP_TEMPLATE_LANGUAGE,
      whatsappAppSecret: env.WHATSAPP_APP_SECRET,
      smsProviderUrl: env.SMS_PROVIDER_URL,
      smsProviderApiKey: env.SMS_PROVIDER_API_KEY,
      smsSenderId: env.SMS_SENDER_ID,
      reverseWhatsappNumber: env.OTP_REVERSE_WHATSAPP_NUMBER,
      reverseWebhookSecret: env.OTP_REVERSE_WEBHOOK_SECRET,
    },
  });
}

export default {
  /** Cron (every minute): approval-window expiry + auto-transfer sweep. */
  async scheduled(
    _event: unknown,
    env: WorkerEnv,
    ctx?: ExecutionContextLike,
  ): Promise<void> {
    if (!env.JWT_SECRET || env.JWT_SECRET.trim().length < 24) return;
    await buildApp(env, ctx).sweepOverdueOrders(Date.now());
  },

  async fetch(
    request: Request,
    env: WorkerEnv,
    ctx?: ExecutionContextLike,
  ): Promise<Response> {
    if (!env.JWT_SECRET || env.JWT_SECRET.trim().length < 24) {
      return new Response(
        JSON.stringify({
          ok: false,
          code: 'SERVER_MISCONFIGURED',
          error: 'Server authentication is not configured.',
        }),
        {
          status: 503,
          headers: { 'Content-Type': 'application/json; charset=utf-8' },
        },
      );
    }

    const app = buildApp(env, ctx);
    return app.handle(request);
  },
};
