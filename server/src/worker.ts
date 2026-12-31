import { D1DatabaseAdapter, type D1DatabaseLike } from './adapters/d1_adapter.ts';
import type { R2BucketLike } from './adapters/media_storage_adapters.ts';
import { createApp } from './app.ts';

export interface WorkerEnv {
  readonly DB: D1DatabaseLike;
  readonly MEDIA_BUCKET?: R2BucketLike;
  readonly JWT_SECRET?: string;
  readonly OWNER_BOOTSTRAP_SECRET?: string;
  readonly ALLOWED_ORIGIN?: string;
  readonly SLA_ACCEPT_SECONDS?: string;
  readonly AUTO_TRANSFER_SECONDS?: string;
  readonly DEMO_OTP_HINT?: string;
  readonly ALLOW_DEMO_SEED?: string;
  readonly ENFORCE_SENSITIVE_OTP?: string;
  readonly FCM_PROJECT_ID?: string;
  readonly FCM_ACCESS_TOKEN?: string;
}

export default {
  async fetch(request: Request, env: WorkerEnv): Promise<Response> {
    if (!env.JWT_SECRET || env.JWT_SECRET.trim().length < 24) {
      return new Response(
        JSON.stringify({
          ok: false,
          code: 'SERVER_MISCONFIGURED',
          error:
            'Missing or short JWT_SECRET secret in Cloudflare Worker bindings. Set it via: npx wrangler secret put JWT_SECRET',
        }),
        {
          status: 503,
          headers: {
            'Content-Type': 'application/json; charset=utf-8',
            'Access-Control-Allow-Origin': env.ALLOWED_ORIGIN ?? '*',
          },
        },
      );
    }

    const db = new D1DatabaseAdapter(env.DB);
    const app = createApp(db, {
      jwtSecret: env.JWT_SECRET,
      ownerBootstrapSecret: env.OWNER_BOOTSTRAP_SECRET,
      slaAcceptSeconds: Number(env.SLA_ACCEPT_SECONDS ?? '180') || 180,
      autoTransferSeconds: Number(env.AUTO_TRANSFER_SECONDS ?? '300') || 300,
      // Production defaults: NEVER expose OTP codes and NEVER seed demo accounts!
      demoOtpHint: env.DEMO_OTP_HINT === 'true',
      allowDemoSeed: env.ALLOW_DEMO_SEED === 'true',
      enforceSensitiveOtp: env.ENFORCE_SENSITIVE_OTP !== 'false',
      allowedOrigin: env.ALLOWED_ORIGIN ?? '*',
      mediaBucket: env.MEDIA_BUCKET,
      fcmConfig:
        env.FCM_PROJECT_ID && env.FCM_ACCESS_TOKEN
          ? {
              projectId: env.FCM_PROJECT_ID,
              bearerAccessToken: env.FCM_ACCESS_TOKEN,
            }
          : undefined,
    });

    return app.handle(request);
  },
};
