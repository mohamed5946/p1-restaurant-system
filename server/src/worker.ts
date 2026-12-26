import { D1DatabaseAdapter, type D1DatabaseLike } from './adapters/d1_adapter.ts';
import { createApp } from './app.ts';

export interface WorkerEnv {
  readonly DB: D1DatabaseLike;
  readonly JWT_SECRET?: string;
  readonly SEED_PASSCODE_PREFIX?: string;
  readonly ALLOWED_ORIGIN?: string;
  readonly SLA_ACCEPT_SECONDS?: string;
  readonly AUTO_TRANSFER_SECONDS?: string;
  readonly DEMO_OTP_HINT?: string;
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
      slaAcceptSeconds: Number(env.SLA_ACCEPT_SECONDS ?? '180') || 180,
      autoTransferSeconds: Number(env.AUTO_TRANSFER_SECONDS ?? '300') || 300,
      demoOtpHint: (env.DEMO_OTP_HINT ?? 'true') === 'true',
      allowedOrigin: env.ALLOWED_ORIGIN ?? '*',
      seedPasscodePrefix: env.SEED_PASSCODE_PREFIX ?? 'Golden',
    });

    return app.handle(request);
  },
};
