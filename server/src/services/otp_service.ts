import type { IDatabaseAdapter } from '../contracts/database.ts';
import { constantTimeEqual, generateNumericCode, hashSimpleCode } from '../security/crypto.ts';
import type { FetchFn } from './fcm_service.ts';

/**
 * OTP delivery adapters + reverse-WhatsApp challenge.
 *
 * Outbound channel is chosen by env (Worker secrets/vars, never source):
 *   OTP_CHANNEL = none | whatsapp | sms        (default: none)
 *   WhatsApp Cloud API: WHATSAPP_ACCESS_TOKEN, WHATSAPP_PHONE_NUMBER_ID,
 *                       WHATSAPP_TEMPLATE_NAME (default "qadora_otp"),
 *                       WHATSAPP_TEMPLATE_LANGUAGE (default "ar")
 *   Generic SMS HTTP:   SMS_PROVIDER_URL, SMS_PROVIDER_API_KEY, SMS_SENDER_ID
 *                       POSTs JSON {to, sender, message} with Bearer auth —
 *                       adapt the provider account to this shape or extend here.
 * Reverse WhatsApp (no outbound cost): OTP_REVERSE_WHATSAPP_NUMBER is the
 * restaurant number the user messages FROM their own phone. The server shows
 * a short code; an operator/webhook confirms receipt via the confirm endpoint
 * (guarded by OTP_REVERSE_WEBHOOK_SECRET) or the user is verified once the
 * inbound message is recorded. No real send happens in this codebase path
 * beyond the configured provider call above.
 */

export type OtpChannel = 'none' | 'whatsapp' | 'sms' | 'reverse_whatsapp' | 'demo';

export interface OtpDeliveryResult {
  readonly channel: OtpChannel;
  /** sent = provider accepted; not_configured = no provider; failed = provider error. */
  readonly status: 'sent' | 'not_configured' | 'failed';
}

export interface OtpConfig {
  readonly channel?: string;
  readonly whatsappAccessToken?: string;
  readonly whatsappPhoneNumberId?: string;
  readonly whatsappTemplateName?: string;
  readonly whatsappTemplateLanguage?: string;
  readonly smsProviderUrl?: string;
  readonly smsProviderApiKey?: string;
  readonly smsSenderId?: string;
  readonly reverseWhatsappNumber?: string;
  readonly reverseWebhookSecret?: string;
}

export interface OtpDeliveryAdapter {
  readonly channel: OtpChannel;
  send(phone: string, code: string, purpose: string): Promise<OtpDeliveryResult>;
}

class NoopOtpAdapter implements OtpDeliveryAdapter {
  readonly channel = 'none' as const;
  async send(): Promise<OtpDeliveryResult> {
    return { channel: 'none', status: 'not_configured' };
  }
}

class WhatsAppCloudOtpAdapter implements OtpDeliveryAdapter {
  readonly channel = 'whatsapp' as const;
  private readonly config: OtpConfig;
  private readonly fetchFn: FetchFn;
  constructor(config: OtpConfig, fetchFn: FetchFn) {
    this.config = config;
    this.fetchFn = fetchFn;
  }
  async send(phone: string, code: string): Promise<OtpDeliveryResult> {
    if (!this.config.whatsappAccessToken || !this.config.whatsappPhoneNumberId) {
      return { channel: 'whatsapp', status: 'not_configured' };
    }
    // Egyptian local 01xxxxxxxxx -> international 201xxxxxxxxx
    const to = phone.startsWith('0') ? `20${phone.slice(1)}` : phone.replace(/^\+/, '');
    try {
      const res = await this.fetchFn(
        `https://graph.facebook.com/v21.0/${this.config.whatsappPhoneNumberId}/messages`,
        {
          method: 'POST',
          headers: {
            Authorization: `Bearer ${this.config.whatsappAccessToken}`,
            'Content-Type': 'application/json',
          },
          body: JSON.stringify({
            messaging_product: 'whatsapp',
            to,
            type: 'template',
            template: {
              name: this.config.whatsappTemplateName ?? 'qadora_otp',
              language: { code: this.config.whatsappTemplateLanguage ?? 'ar' },
              components: [
                { type: 'body', parameters: [{ type: 'text', text: code }] },
                {
                  type: 'button',
                  sub_type: 'url',
                  index: '0',
                  parameters: [{ type: 'text', text: code }],
                },
              ],
            },
          }),
        },
      );
      return { channel: 'whatsapp', status: res.ok ? 'sent' : 'failed' };
    } catch {
      return { channel: 'whatsapp', status: 'failed' };
    }
  }
}

class SmsHttpOtpAdapter implements OtpDeliveryAdapter {
  readonly channel = 'sms' as const;
  private readonly config: OtpConfig;
  private readonly fetchFn: FetchFn;
  constructor(config: OtpConfig, fetchFn: FetchFn) {
    this.config = config;
    this.fetchFn = fetchFn;
  }
  async send(phone: string, code: string): Promise<OtpDeliveryResult> {
    if (!this.config.smsProviderUrl || !this.config.smsProviderApiKey) {
      return { channel: 'sms', status: 'not_configured' };
    }
    try {
      const res = await this.fetchFn(this.config.smsProviderUrl, {
        method: 'POST',
        headers: {
          Authorization: `Bearer ${this.config.smsProviderApiKey}`,
          'Content-Type': 'application/json',
        },
        body: JSON.stringify({
          to: phone,
          sender: this.config.smsSenderId ?? 'Qadora',
          message: `كود تحقق قدورة: ${code} — صالح لمدة 5 دقائق. لا تشاركه مع أحد.`,
        }),
      });
      return { channel: 'sms', status: res.ok ? 'sent' : 'failed' };
    } catch {
      return { channel: 'sms', status: 'failed' };
    }
  }
}

export function createOtpAdapter(
  config: OtpConfig | undefined,
  fetchFn: FetchFn = (input, init) => fetch(input, init),
): OtpDeliveryAdapter {
  const channel = (config?.channel ?? 'none').trim().toLowerCase();
  if (channel === 'whatsapp') return new WhatsAppCloudOtpAdapter(config ?? {}, fetchFn);
  if (channel === 'sms') return new SmsHttpOtpAdapter(config ?? {}, fetchFn);
  return new NoopOtpAdapter();
}

/* ------------------------------------------------------------------ */
/* Reverse-WhatsApp challenge: user proves phone ownership by sending */
/* a shown code from their number to the restaurant number.           */
/* ------------------------------------------------------------------ */

const REVERSE_TTL_MS = 10 * 60 * 1000;
const REVERSE_MAX_ATTEMPTS = 5;
const REVERSE_LOCK_MS = 15 * 60 * 1000;
const SENSITIVE_WINDOW_MS = 30 * 60 * 1000;

export interface ReverseChallengeView {
  readonly challengeId: string;
  readonly code: string;
  readonly restaurantWhatsappNumber: string | null;
  /** wa.me deep link the app opens; null when no restaurant number configured. */
  readonly whatsappUrl: string | null;
  readonly expiresAt: number;
}

export class ReverseWhatsappOtpService {
  private readonly db: IDatabaseAdapter;
  private readonly config: OtpConfig;

  constructor(db: IDatabaseAdapter, config: OtpConfig) {
    this.db = db;
    this.config = config;
  }

  get configured(): boolean {
    return Boolean(this.config.reverseWhatsappNumber?.trim());
  }

  async start(params: {
    readonly phone: string;
    readonly purpose: string;
    readonly nowMs?: number;
  }): Promise<ReverseChallengeView> {
    const nowMs = params.nowMs ?? Date.now();
    const phone = params.phone.trim();
    const purpose = params.purpose.trim() || 'identity_verify';
    const existing = await this.db.queryFirst<{ locked_until: number }>(
      'SELECT locked_until FROM otp_reverse_challenges WHERE phone = ? AND purpose = ? ORDER BY created_at DESC LIMIT 1',
      [phone, purpose],
    );
    if (existing && Number(existing.locked_until) > nowMs) {
      throw Object.assign(new Error('تم قفل محاولات التحقق مؤقتًا — حاول لاحقًا'), {
        statusCode: 423,
      });
    }
    const code = `QD-${generateNumericCode(6)}`;
    const challengeId = `rvc_${crypto.randomUUID()}`;
    const expiresAt = nowMs + REVERSE_TTL_MS;
    const codeHash = await hashSimpleCode(`reverse:${phone}:${purpose}`, code);
    await this.db.execute(
      `INSERT INTO otp_reverse_challenges (
         id, phone, purpose, code_hash, status, attempts_left, locked_until, expires_at, created_at, confirmed_at
       ) VALUES (?, ?, ?, ?, 'pending', ?, 0, ?, ?, NULL)`,
      [challengeId, phone, purpose, codeHash, REVERSE_MAX_ATTEMPTS, expiresAt, nowMs],
    );
    const number = this.config.reverseWhatsappNumber?.trim() || null;
    const digits = number ? number.replace(/\D/g, '') : null;
    return {
      challengeId,
      code,
      restaurantWhatsappNumber: number,
      whatsappUrl: digits
        ? `https://wa.me/${digits}?text=${encodeURIComponent(code)}`
        : null,
      expiresAt,
    };
  }

  /**
   * Record an inbound WhatsApp message (from provider webhook or operator
   * confirmation). Verifies only when sender phone + code match a pending,
   * unexpired challenge. Returns the verification window on success.
   */
  async confirmInbound(params: {
    readonly fromPhone: string;
    readonly messageText: string;
    readonly purpose?: string;
    readonly nowMs?: number;
  }): Promise<{ readonly verified: boolean; readonly verifiedUntil: number; readonly reason: string }> {
    const nowMs = params.nowMs ?? Date.now();
    const from = params.fromPhone.replace(/\D/g, '');
    // Accept 201xxxxxxxxx or 01xxxxxxxxx forms.
    const local = from.startsWith('20') && from.length === 12 ? `0${from.slice(2)}` : from;
    const match = params.messageText.toUpperCase().match(/QD-(\d{6})/);
    if (!match) return { verified: false, verifiedUntil: 0, reason: 'no_code_in_message' };
    const code = `QD-${match[1]}`;
    const purpose = (params.purpose ?? 'identity_verify').trim() || 'identity_verify';

    const row = await this.db.queryFirst<{
      id: string;
      code_hash: string;
      attempts_left: number;
      locked_until: number;
      expires_at: number;
      status: string;
    }>(
      `SELECT id, code_hash, attempts_left, locked_until, expires_at, status
       FROM otp_reverse_challenges
       WHERE phone = ? AND purpose = ? AND status = 'pending'
       ORDER BY created_at DESC LIMIT 1`,
      [local, purpose],
    );
    if (!row) return { verified: false, verifiedUntil: 0, reason: 'no_pending_challenge' };
    if (Number(row.locked_until) > nowMs) {
      return { verified: false, verifiedUntil: 0, reason: 'locked' };
    }
    if (Number(row.expires_at) < nowMs) {
      await this.db.execute(
        "UPDATE otp_reverse_challenges SET status = 'expired' WHERE id = ?",
        [row.id],
      );
      return { verified: false, verifiedUntil: 0, reason: 'expired' };
    }
    const candidateHash = await hashSimpleCode(`reverse:${local}:${purpose}`, code);
    const valid = await constantTimeEqual(candidateHash, String(row.code_hash));
    if (!valid) {
      const nextAttempts = Math.max(0, Number(row.attempts_left) - 1);
      const lock = nextAttempts === 0 ? nowMs + REVERSE_LOCK_MS : 0;
      await this.db.execute(
        'UPDATE otp_reverse_challenges SET attempts_left = ?, locked_until = ? WHERE id = ?',
        [nextAttempts, lock, row.id],
      );
      return { verified: false, verifiedUntil: 0, reason: 'code_mismatch' };
    }
    const verifiedUntil = nowMs + SENSITIVE_WINDOW_MS;
    await this.db.batch([
      {
        sql: "UPDATE otp_reverse_challenges SET status = 'confirmed', confirmed_at = ? WHERE id = ?",
        params: [nowMs, row.id],
      },
      {
        sql: 'UPDATE users SET verified_identity = 1, verified_until = ? WHERE phone = ?',
        params: [verifiedUntil, local],
      },
    ]);
    return { verified: true, verifiedUntil, reason: 'confirmed' };
  }

  async status(params: {
    readonly challengeId: string;
    readonly phone: string;
    readonly nowMs?: number;
  }): Promise<{ readonly status: string; readonly verifiedUntil: number }> {
    const nowMs = params.nowMs ?? Date.now();
    const row = await this.db.queryFirst<{ status: string; expires_at: number }>(
      'SELECT status, expires_at FROM otp_reverse_challenges WHERE id = ? AND phone = ?',
      [params.challengeId, params.phone.trim()],
    );
    if (!row) return { status: 'not_found', verifiedUntil: 0 };
    if (row.status === 'pending' && Number(row.expires_at) < nowMs) {
      return { status: 'expired', verifiedUntil: 0 };
    }
    let verifiedUntil = 0;
    if (row.status === 'confirmed') {
      const user = await this.db.queryFirst<{ verified_until: number }>(
        'SELECT verified_until FROM users WHERE phone = ?',
        [params.phone.trim()],
      );
      verifiedUntil = Number(user?.verified_until ?? 0);
    }
    return { status: String(row.status), verifiedUntil };
  }
}
