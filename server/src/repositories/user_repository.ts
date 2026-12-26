import type { IDatabaseAdapter } from '../contracts/database.ts';
import type { UserRecord, UserRole } from '../domain/types.ts';
import {
  constantTimeEqual,
  generateNumericCode,
  generateRandomSalt,
  hashPassword,
  hashSimpleCode,
} from '../security/crypto.ts';

interface RawUserRow extends Record<string, unknown> {
  id: string;
  name: string;
  phone: string;
  role: UserRole;
  branch_id: string | null;
  password_salt: string;
  password_hash: string;
  is_online: number;
  lat: number | null;
  lng: number | null;
  verified_identity: number;
  created_at: number;
}

function mapUser(row: RawUserRow): UserRecord {
  return {
    id: String(row.id),
    name: String(row.name),
    phone: String(row.phone),
    role: row.role,
    branchId: row.branch_id ? String(row.branch_id) : null,
    isOnline: Number(row.is_online) === 1,
    lat: row.lat !== null && row.lat !== undefined ? Number(row.lat) : null,
    lng: row.lng !== null && row.lng !== undefined ? Number(row.lng) : null,
    verifiedIdentity: Number(row.verified_identity) === 1,
    createdAt: Number(row.created_at),
  };
}

export class AuthValidationError extends Error {
  readonly statusCode: number;
  constructor(message: string, statusCode: number = 400) {
    super(message);
    this.name = 'AuthValidationError';
    this.statusCode = statusCode;
  }
}

export function isValidEgyptianPhone(phone: string): boolean {
  return /^01[0125]\d{8}$/.test(phone.trim());
}

export class UserRepository {
  private readonly db: IDatabaseAdapter;

  constructor(db: IDatabaseAdapter) {
    this.db = db;
  }

  async findById(id: string): Promise<UserRecord | null> {
    const row = await this.db.queryFirst<RawUserRow>('SELECT * FROM users WHERE id = ?', [id]);
    return row ? mapUser(row) : null;
  }

  async findByPhone(phone: string): Promise<UserRecord | null> {
    const row = await this.db.queryFirst<RawUserRow>('SELECT * FROM users WHERE phone = ?', [
      phone.trim(),
    ]);
    return row ? mapUser(row) : null;
  }

  async register(params: {
    readonly name: string;
    readonly phone: string;
    readonly password: string;
    readonly role: 'customer' | 'courier';
    readonly nowMs?: number;
  }): Promise<UserRecord> {
    const name = params.name.trim();
    const phone = params.phone.trim();
    const nowMs = params.nowMs ?? Date.now();

    if (name.length < 3 || name.length > 80) {
      throw new AuthValidationError('الاسم الكامل يجب أن يكون بين 3 و 80 حرفًا');
    }
    if (!isValidEgyptianPhone(phone)) {
      throw new AuthValidationError('رقم الموبايل يجب أن يكون مصريًا صحيحًا (11 رقم يبدأ بـ 01)');
    }
    if (params.password.length < 6 || params.password.length > 128) {
      throw new AuthValidationError('كلمة المرور يجب ألا تقل عن 6 أحرف');
    }
    if (params.role !== 'customer' && params.role !== 'courier') {
      throw new AuthValidationError('التسجيل الذاتي متاح للعميل أو الدليفري فقط', 403);
    }

    const existing = await this.findByPhone(phone);
    if (existing) {
      throw new AuthValidationError('رقم الموبايل مسجل بالفعل — سجّل الدخول', 409);
    }

    const id = `usr_${crypto.randomUUID()}`;
    const salt = generateRandomSalt();
    const hash = await hashPassword(salt, params.password);

    await this.db.execute(
      `INSERT INTO users (
         id, name, phone, role, branch_id, password_salt, password_hash,
         is_online, lat, lng, verified_identity, created_at
       ) VALUES (?, ?, ?, ?, NULL, ?, ?, 1, NULL, NULL, 0, ?)`,
      [id, name, phone, params.role, salt, hash, nowMs],
    );

    const created = await this.findById(id);
    if (!created) throw new Error('فشل إنشاء الحساب');
    return created;
  }

  async ensureSeedUser(params: {
    readonly id: string;
    readonly name: string;
    readonly phone: string;
    readonly password: string;
    readonly role: UserRole;
    readonly branchId: string | null;
    readonly lat?: number | null;
    readonly lng?: number | null;
  }): Promise<void> {
    const existing = await this.db.queryFirst<{ id: string }>(
      'SELECT id FROM users WHERE phone = ?',
      [params.phone],
    );
    if (existing) return;
    const salt = generateRandomSalt();
    const hash = await hashPassword(salt, params.password);
    await this.db.execute(
      `INSERT INTO users (
         id, name, phone, role, branch_id, password_salt, password_hash,
         is_online, lat, lng, verified_identity, created_at
       ) VALUES (?, ?, ?, ?, ?, ?, ?, 1, ?, ?, 1, ?)`,
      [
        params.id,
        params.name,
        params.phone,
        params.role,
        params.branchId,
        salt,
        hash,
        params.lat ?? null,
        params.lng ?? null,
        1766700000000,
      ],
    );
  }

  async authenticate(params: {
    readonly phone: string;
    readonly password: string;
    readonly expectedRoles?: readonly UserRole[];
  }): Promise<UserRecord> {
    const phone = params.phone.trim();
    const row = await this.db.queryFirst<RawUserRow>('SELECT * FROM users WHERE phone = ?', [
      phone,
    ]);
    if (!row) {
      throw new AuthValidationError('بيانات الدخول غير صحيحة', 401);
    }

    const candidateHash = await hashPassword(String(row.password_salt), params.password);
    const matches = await constantTimeEqual(candidateHash, String(row.password_hash));
    if (!matches) {
      throw new AuthValidationError('بيانات الدخول غير صحيحة', 401);
    }

    if (
      params.expectedRoles &&
      params.expectedRoles.length > 0 &&
      !params.expectedRoles.includes(row.role)
    ) {
      throw new AuthValidationError('هذا الحساب لا يملك صلاحية الدخول لهذا التطبيق', 403);
    }

    return mapUser(row);
  }

  async updateCourierPresence(params: {
    readonly courierId: string;
    readonly isOnline: boolean;
    readonly lat?: number | null;
    readonly lng?: number | null;
  }): Promise<UserRecord> {
    await this.db.execute(
      `UPDATE users
       SET is_online = ?,
           lat = COALESCE(?, lat),
           lng = COALESCE(?, lng)
       WHERE id = ? AND role = 'courier'`,
      [params.isOnline ? 1 : 0, params.lat ?? null, params.lng ?? null, params.courierId],
    );
    const updated = await this.findById(params.courierId);
    if (!updated) throw new AuthValidationError('حساب الدليفري غير موجود', 404);
    return updated;
  }

  async createOtpChallenge(params: {
    readonly phone: string;
    readonly purpose: string;
    readonly nowMs?: number;
  }): Promise<{ readonly code: string; readonly expiresAt: number }> {
    const phone = params.phone.trim();
    const purpose = params.purpose.trim() || 'identity_verify';
    const nowMs = params.nowMs ?? Date.now();

    const existing = await this.db.queryFirst<{ locked_until: number }>(
      'SELECT locked_until FROM otp_challenges WHERE phone = ? AND purpose = ?',
      [phone, purpose],
    );
    if (existing && Number(existing.locked_until) > nowMs) {
      const waitSec = Math.ceil((Number(existing.locked_until) - nowMs) / 1000);
      throw new AuthValidationError(
        `تم قفل المحاولات مؤقتًا — حاول مرة أخرى بعد ${waitSec} ثانية`,
        423,
      );
    }

    const code = generateNumericCode(6);
    const codeHash = await hashSimpleCode(`${phone}:${purpose}`, code);
    const expiresAt = nowMs + 5 * 60 * 1000;

    await this.db.execute(
      `INSERT INTO otp_challenges (phone, purpose, code_hash, attempts_left, locked_until, expires_at)
       VALUES (?, ?, ?, 4, 0, ?)
       ON CONFLICT(phone, purpose) DO UPDATE SET
         code_hash = excluded.code_hash,
         attempts_left = 4,
         locked_until = 0,
         expires_at = excluded.expires_at`,
      [phone, purpose, codeHash, expiresAt],
    );

    return { code, expiresAt };
  }

  async verifyOtpChallenge(params: {
    readonly phone: string;
    readonly purpose: string;
    readonly code: string;
    readonly nowMs?: number;
  }): Promise<{
    readonly verified: boolean;
    readonly message: string;
    readonly attemptsLeft: number;
    readonly lockedUntil: number;
  }> {
    const phone = params.phone.trim();
    const purpose = params.purpose.trim() || 'identity_verify';
    const code = params.code.trim();
    const nowMs = params.nowMs ?? Date.now();

    if (!/^\d{6}$/.test(code)) {
      throw new AuthValidationError('كود التحقق يجب أن يتكون من 6 أرقام');
    }

    const row = await this.db.queryFirst<{
      code_hash: string;
      attempts_left: number;
      locked_until: number;
      expires_at: number;
    }>(
      'SELECT code_hash, attempts_left, locked_until, expires_at FROM otp_challenges WHERE phone = ? AND purpose = ?',
      [phone, purpose],
    );

    if (!row) {
      throw new AuthValidationError('لا يوجد كود تحقق نشط — اطلب كودًا جديدًا', 404);
    }

    const lockedUntil = Number(row.locked_until);
    if (lockedUntil > nowMs) {
      return {
        verified: false,
        message: 'الحساب مقفل مؤقتًا لتجاوز عدد المحاولات',
        attemptsLeft: 0,
        lockedUntil,
      };
    }

    if (Number(row.expires_at) < nowMs) {
      throw new AuthValidationError('انتهت صلاحية كود التحقق — اطلب كودًا جديدًا', 410);
    }

    const candidateHash = await hashSimpleCode(`${phone}:${purpose}`, code);
    const valid = await constantTimeEqual(candidateHash, String(row.code_hash));

    if (valid) {
      await this.db.batch([
        {
          sql: 'DELETE FROM otp_challenges WHERE phone = ? AND purpose = ?',
          params: [phone, purpose],
        },
        {
          sql: 'UPDATE users SET verified_identity = 1 WHERE phone = ?',
          params: [phone],
        },
      ]);
      return {
        verified: true,
        message: 'Identity verified',
        attemptsLeft: 4,
        lockedUntil: 0,
      };
    }

    const nextAttempts = Math.max(0, Number(row.attempts_left) - 1);
    const nextLock = nextAttempts === 0 ? nowMs + 60 * 1000 : 0;
    await this.db.execute(
      'UPDATE otp_challenges SET attempts_left = ?, locked_until = ? WHERE phone = ? AND purpose = ?',
      [nextAttempts, nextLock, phone, purpose],
    );

    return {
      verified: false,
      message:
        nextAttempts === 0
          ? 'كود غير صحيح — تم قفل المحاولات لمدة 60 ثانية'
          : `كود غير صحيح — متبقي ${nextAttempts} محاولات`,
      attemptsLeft: nextAttempts,
      lockedUntil: nextLock,
    };
  }
}
