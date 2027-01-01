import type { IDatabaseAdapter, SqlValue } from '../contracts/database.ts';
import type { UserRecord, UserRole } from '../domain/types.ts';
import {
  constantTimeEqual,
  generateNumericCode,
  generateRandomSalt,
  hashPassword,
  hashSimpleCode,
  verifyPassword,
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
  verified_until?: number;
  created_at: number;
}

const SENSITIVE_OTP_WINDOW_MS = 30 * 60 * 1000; // 30 minutes per verified OTP session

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
    verifiedUntil: Number(row.verified_until ?? 0),
    createdAt: Number(row.created_at),
  };
}

export class AuthValidationError extends Error {
  readonly statusCode: number;
  readonly errorCode: string;
  constructor(message: string, statusCode: number = 400, errorCode: string = 'AUTH_ERROR') {
    super(message);
    this.name = 'AuthValidationError';
    this.statusCode = statusCode;
    this.errorCode = errorCode;
  }
}

export function isValidEgyptianPhone(phone: string): boolean {
  return /^01[0125]\d{8}$/.test(phone.trim());
}

/** A validated, password-hashed registration ready to insert (see prepareRegistration). */
export interface PreparedRegistration {
  readonly id: string;
  /** Positional values for registrationInsertStatement; never log these. */
  readonly values: readonly SqlValue[];
}

const USER_PUBLIC_COLUMNS =
  'id, name, phone, role, branch_id, is_online, lat, lng, verified_identity, verified_until, created_at';

export class UserRepository {
  private readonly db: IDatabaseAdapter;
  private readonly passwordIterations?: number;

  constructor(db: IDatabaseAdapter, options: { readonly passwordIterations?: number } = {}) {
    this.db = db;
    this.passwordIterations = options.passwordIterations;
  }

  private hashNewPassword(salt: string, password: string): Promise<string> {
    return hashPassword(salt, password, this.passwordIterations);
  }

  async findById(id: string): Promise<UserRecord | null> {
    const row = await this.db.queryFirst<RawUserRow>(
      `SELECT ${USER_PUBLIC_COLUMNS} FROM users WHERE id = ?`,
      [id],
    );
    return row ? mapUser(row) : null;
  }

  async findByPhone(phone: string): Promise<UserRecord | null> {
    const row = await this.db.queryFirst<RawUserRow>(
      `SELECT ${USER_PUBLIC_COLUMNS} FROM users WHERE phone = ?`,
      [phone.trim()],
    );
    return row ? mapUser(row) : null;
  }

  async hasAnyOwner(): Promise<boolean> {
    const row = await this.db.queryFirst<{ id: string }>(
      "SELECT id FROM users WHERE role = 'owner' LIMIT 1",
    );
    return row !== null;
  }

  assertSensitiveActionVerified(user: UserRecord, nowMs: number = Date.now()): void {
    if (!user.verifiedIdentity || user.verifiedUntil < nowMs) {
      throw new AuthValidationError(
        'هذه العملية الحساسة تتطلب توثيق الهوية بكود الأمان (6 أرقام) أولًا',
        403,
        'OTP_VERIFICATION_REQUIRED',
      );
    }
  }

  /**
   * Validate + hash a self-registration WITHOUT inserting, so callers that
   * must consume a one-time credential in the same batch (courier
   * registration code) can fail on bad input before burning the credential.
   */
  /**
   * Format + duplicate checks only (no password hashing), so credential
   * checks that run before account creation stay cheap for wrong guesses.
   */
  async validateRegistration(params: {
    readonly name: string;
    readonly phone: string;
    readonly password: string;
    readonly role: 'customer' | 'courier';
  }): Promise<{ name: string; phone: string }> {
    const name = params.name.trim();
    const phone = params.phone.trim();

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
    return { name, phone };
  }

  async prepareRegistration(params: {
    readonly name: string;
    readonly phone: string;
    readonly password: string;
    readonly role: 'customer' | 'courier';
    readonly branchId?: string | null;
    readonly nowMs?: number;
  }): Promise<PreparedRegistration> {
    const { name, phone } = await this.validateRegistration(params);
    const nowMs = params.nowMs ?? Date.now();

    const id = `usr_${crypto.randomUUID()}`;
    const salt = generateRandomSalt();
    const hash = await this.hashNewPassword(salt, params.password);
    return {
      id,
      values: [
        id,
        name,
        phone,
        params.role,
        params.branchId ?? null,
        salt,
        hash,
        nowMs,
      ],
    };
  }

  /**
   * INSERT statement for a prepared registration. With `guardExists`, the
   * row is inserted only when the guard subquery matches at execution time
   * inside the same batch — this is what makes courier-code consume+rotate
   * + account creation atomic (a race loser inserts nothing).
   */
  registrationInsertStatement(
    prepared: PreparedRegistration,
    guardExists?: { readonly sql: string; readonly params: readonly SqlValue[] },
  ): { sql: string; params: SqlValue[] } {
    const columns =
      'id, name, phone, role, branch_id, password_salt, password_hash, is_online, lat, lng, verified_identity, verified_until, created_at';
    if (!guardExists) {
      return {
        sql: `INSERT INTO users (${columns}) VALUES (?, ?, ?, ?, ?, ?, ?, 1, NULL, NULL, 0, 0, ?)`,
        params: [...prepared.values],
      };
    }
    return {
      sql: `INSERT INTO users (${columns})
            SELECT ?, ?, ?, ?, ?, ?, ?, 1, NULL, NULL, 0, 0, ?
            WHERE EXISTS (${guardExists.sql})`,
      params: [...prepared.values, ...guardExists.params],
    };
  }

  async register(params: {
    readonly name: string;
    readonly phone: string;
    readonly password: string;
    readonly role: 'customer' | 'courier';
    readonly branchId?: string | null;
    readonly nowMs?: number;
  }): Promise<UserRecord> {
    const prepared = await this.prepareRegistration(params);
    const stmt = this.registrationInsertStatement(prepared);
    await this.db.execute(stmt.sql, stmt.params);

    const created = await this.findById(prepared.id);
    if (!created) throw new Error('فشل إنشاء الحساب');
    return created;
  }

  async bootstrapFirstOwner(params: {
    readonly name: string;
    readonly phone: string;
    readonly password: string;
    readonly providedSecret: string;
    readonly configuredBootstrapSecret?: string;
    readonly nowMs?: number;
  }): Promise<UserRecord> {
    if (await this.hasAnyOwner()) {
      throw new AuthValidationError('يوجد حساب مالك مسجل بالفعل في النظام', 409);
    }
    const expected = (params.configuredBootstrapSecret ?? '').trim();
    if (expected.length < 12) {
      throw new AuthValidationError(
        'لم يتم تفعيل مفتاح تهيئة المالك الأول على السيرفر (OWNER_BOOTSTRAP_SECRET)',
        403,
      );
    }
    const matches = await constantTimeEqual(params.providedSecret.trim(), expected);
    if (!matches) {
      throw new AuthValidationError('مفتاح تهيئة المالك غير صحيح', 403);
    }

    const name = params.name.trim();
    const phone = params.phone.trim();
    const nowMs = params.nowMs ?? Date.now();
    if (name.length < 3) {
      throw new AuthValidationError('الاسم الكامل للمالك مطلوب');
    }
    if (!isValidEgyptianPhone(phone)) {
      throw new AuthValidationError('رقم موبايل المالك يجب أن يكون مصريًا صحيحًا');
    }
    if (params.password.length < 8) {
      throw new AuthValidationError('كلمة مرور المالك يجب ألا تقل عن 8 أحرف');
    }

    const id = `usr_owner_${crypto.randomUUID().slice(0, 8)}`;
    const salt = generateRandomSalt();
    const hash = await this.hashNewPassword(salt, params.password);

    await this.db.execute(
      `INSERT INTO users (
         id, name, phone, role, branch_id, password_salt, password_hash,
         is_online, lat, lng, verified_identity, verified_until, created_at
       ) VALUES (?, ?, ?, 'owner', NULL, ?, ?, 1, NULL, NULL, 1, ?, ?)`,
      [id, name, phone, salt, hash, nowMs + SENSITIVE_OTP_WINDOW_MS, nowMs],
    );

    const created = await this.findById(id);
    if (!created) throw new Error('فشل إنشاء حساب المالك');
    return created;
  }

  async createStaffAccount(params: {
    readonly name: string;
    readonly phone: string;
    readonly password: string;
    readonly role: 'branch_staff' | 'owner';
    readonly branchId: string | null;
    readonly nowMs?: number;
  }): Promise<UserRecord> {
    const name = params.name.trim();
    const phone = params.phone.trim();
    const nowMs = params.nowMs ?? Date.now();

    if (name.length < 3) {
      throw new AuthValidationError('اسم الموظف يجب ألا يقل عن 3 أحرف');
    }
    if (!isValidEgyptianPhone(phone)) {
      throw new AuthValidationError('رقم الموبايل يجب أن يكون مصريًا صحيحًا');
    }
    if (params.password.length < 6) {
      throw new AuthValidationError('كلمة المرور يجب ألا تقل عن 6 أحرف');
    }
    if (params.role === 'branch_staff' && (!params.branchId || params.branchId.trim().length === 0)) {
      throw new AuthValidationError('يجب تحديد الفرع المسند لحساب موظف الفرع');
    }

    const existing = await this.findByPhone(phone);
    if (existing) {
      throw new AuthValidationError('رقم الموبايل مستخدم بالفعل لحساب آخر', 409);
    }

    const id = `usr_${crypto.randomUUID().slice(0, 12)}`;
    const salt = generateRandomSalt();
    const hash = await this.hashNewPassword(salt, params.password);

    await this.db.execute(
      `INSERT INTO users (
         id, name, phone, role, branch_id, password_salt, password_hash,
         is_online, lat, lng, verified_identity, verified_until, created_at
       ) VALUES (?, ?, ?, ?, ?, ?, ?, 1, NULL, NULL, 0, 0, ?)`,
      [
        id,
        name,
        phone,
        params.role,
        params.role === 'branch_staff' ? params.branchId : null,
        salt,
        hash,
        nowMs,
      ],
    );

    const created = await this.findById(id);
    if (!created) throw new Error('فشل إنشاء حساب التشغيل');
    return created;
  }

  async listStaffAccounts(): Promise<UserRecord[]> {
    const rows = await this.db.queryAll<RawUserRow>(
      `SELECT ${USER_PUBLIC_COLUMNS} FROM users WHERE role IN ('owner', 'branch_staff') ORDER BY created_at ASC`,
    );
    return rows.map(mapUser);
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
    readonly verifiedUntil?: number;
  }): Promise<void> {
    const existing = await this.db.queryFirst<{ id: string }>(
      'SELECT id FROM users WHERE phone = ?',
      [params.phone],
    );
    if (existing) return;
    const salt = generateRandomSalt();
    const hash = await this.hashNewPassword(salt, params.password);
    await this.db.execute(
      `INSERT INTO users (
         id, name, phone, role, branch_id, password_salt, password_hash,
         is_online, lat, lng, verified_identity, verified_until, created_at
       ) VALUES (?, ?, ?, ?, ?, ?, ?, 1, ?, ?, 1, ?, ?)`,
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
        params.verifiedUntil ?? 0,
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

    const verification = await verifyPassword({
      password: params.password,
      storedSalt: String(row.password_salt),
      storedHash: String(row.password_hash),
      targetIterations: this.passwordIterations,
    });
    if (!verification.valid) {
      throw new AuthValidationError('بيانات الدخول غير صحيحة', 401);
    }
    if (verification.needsRehash) {
      // Transparent upgrade of legacy/low-iteration hashes; never blocks login.
      try {
        const freshSalt = generateRandomSalt();
        const freshHash = await this.hashNewPassword(freshSalt, params.password);
        await this.db.execute(
          'UPDATE users SET password_salt = ?, password_hash = ? WHERE id = ?',
          [freshSalt, freshHash, String(row.id)],
        );
      } catch {
        // Login already proven; retry upgrade next time.
      }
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

    if (!isValidEgyptianPhone(phone)) {
      throw new AuthValidationError('رقم الموبايل غير صالح لإرسال كود التحقق');
    }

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
    readonly verifiedUntil: number;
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
        verifiedUntil: 0,
      };
    }

    if (Number(row.expires_at) < nowMs) {
      throw new AuthValidationError('انتهت صلاحية كود التحقق — اطلب كودًا جديدًا', 410);
    }

    const candidateHash = await hashSimpleCode(`${phone}:${purpose}`, code);
    const valid = await constantTimeEqual(candidateHash, String(row.code_hash));

    if (valid) {
      const verifiedUntil = nowMs + SENSITIVE_OTP_WINDOW_MS;
      await this.db.batch([
        {
          sql: 'DELETE FROM otp_challenges WHERE phone = ? AND purpose = ?',
          params: [phone, purpose],
        },
        {
          sql: 'UPDATE users SET verified_identity = 1, verified_until = ? WHERE phone = ?',
          params: [verifiedUntil, phone],
        },
      ]);
      return {
        verified: true,
        message: 'Identity verified',
        attemptsLeft: 4,
        lockedUntil: 0,
        verifiedUntil,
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
      verifiedUntil: 0,
    };
  }
}
