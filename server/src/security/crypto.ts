import type { AuthTokenClaims } from '../domain/types.ts';

const encoder = new TextEncoder();

function toHex(bytes: Uint8Array): string {
  let out = '';
  for (let i = 0; i < bytes.length; i++) {
    out += bytes[i].toString(16).padStart(2, '0');
  }
  return out;
}

function toBase64Url(bytes: Uint8Array): string {
  let binary = '';
  for (let i = 0; i < bytes.length; i++) {
    binary += String.fromCharCode(bytes[i]);
  }
  return btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/g, '');
}

function fromBase64Url(input: string): Uint8Array {
  const padded = input.replace(/-/g, '+').replace(/_/g, '/') + '==='.slice((input.length + 3) % 4);
  const binary = atob(padded);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) {
    bytes[i] = binary.charCodeAt(i);
  }
  return bytes;
}

/**
 * Constant-time string comparison using Web Crypto SHA-256 digests so length
 * and byte differences do not leak timing side-channels.
 */
export async function constantTimeEqual(a: string, b: string): Promise<boolean> {
  const [da, db] = await Promise.all([
    crypto.subtle.digest('SHA-256', encoder.encode(a)),
    crypto.subtle.digest('SHA-256', encoder.encode(b)),
  ]);
  const ua = new Uint8Array(da);
  const ub = new Uint8Array(db);
  let diff = a.length ^ b.length;
  for (let i = 0; i < ua.length; i++) {
    diff |= ua[i] ^ ub[i];
  }
  return diff === 0;
}

export function generateRandomSalt(): string {
  const bytes = new Uint8Array(16);
  crypto.getRandomValues(bytes);
  return toHex(bytes);
}

export function generateNumericCode(digits: number): string {
  const values = new Uint32Array(digits);
  crypto.getRandomValues(values);
  let out = '';
  for (let i = 0; i < digits; i++) {
    out += String(values[i] % 10);
  }
  return out;
}

/**
 * Password hashing: PBKDF2-HMAC-SHA256, versioned storage format
 * `pbkdf2-sha256$<iterations>$<salt>$<hex>`. Legacy rows hold a bare hex
 * digest at 60,000 iterations with the salt in its own column; they still
 * verify and are transparently rehashed on next successful login.
 * Default 210,000 iterations (~55ms native locally); override via
 * PASSWORD_PBKDF2_ITERATIONS after measuring Worker CPU on the real plan.
 */
export const PASSWORD_PBKDF2_ITERATIONS = 210_000;
export const LEGACY_PBKDF2_ITERATIONS = 60_000;

async function pbkdf2Hex(salt: string, password: string, iterations: number): Promise<string> {
  const keyMaterial = await crypto.subtle.importKey(
    'raw',
    encoder.encode(password),
    { name: 'PBKDF2' },
    false,
    ['deriveBits'],
  );
  const bits = await crypto.subtle.deriveBits(
    {
      name: 'PBKDF2',
      salt: encoder.encode(`p1::${salt}`),
      iterations,
      hash: 'SHA-256',
    },
    keyMaterial,
    256,
  );
  return toHex(new Uint8Array(bits));
}

export async function hashPassword(
  salt: string,
  password: string,
  iterations: number = PASSWORD_PBKDF2_ITERATIONS,
): Promise<string> {
  const hex = await pbkdf2Hex(salt, password, iterations);
  return `pbkdf2-sha256$${iterations}$${salt}$${hex}`;
}

export interface PasswordVerifyResult {
  readonly valid: boolean;
  /** True when the stored hash is legacy/low-iteration and should be upgraded. */
  readonly needsRehash: boolean;
}

export async function verifyPassword(params: {
  readonly password: string;
  readonly storedSalt: string;
  readonly storedHash: string;
  readonly targetIterations?: number;
}): Promise<PasswordVerifyResult> {
  const target = params.targetIterations ?? PASSWORD_PBKDF2_ITERATIONS;
  const parts = params.storedHash.split('$');
  if (parts.length === 4 && parts[0] === 'pbkdf2-sha256') {
    const iterations = Number(parts[1]) || LEGACY_PBKDF2_ITERATIONS;
    const candidate = await pbkdf2Hex(parts[2], params.password, iterations);
    const valid = await constantTimeEqual(candidate, parts[3]);
    return { valid, needsRehash: valid && iterations < target };
  }
  // Legacy bare-hex format at 60,000 iterations.
  const candidate = await pbkdf2Hex(
    params.storedSalt,
    params.password,
    LEGACY_PBKDF2_ITERATIONS,
  );
  const valid = await constantTimeEqual(candidate, params.storedHash);
  return { valid, needsRehash: valid };
}

export async function hashSimpleCode(scope: string, code: string): Promise<string> {
  const digest = await crypto.subtle.digest('SHA-256', encoder.encode(`${scope}::${code}`));
  return toHex(new Uint8Array(digest));
}

export async function signAuthToken(claims: AuthTokenClaims, secret: string): Promise<string> {
  const headerJson = JSON.stringify({ alg: 'HS256', typ: 'JWT' });
  const payloadJson = JSON.stringify(claims);
  const headerB64 = toBase64Url(encoder.encode(headerJson));
  const payloadB64 = toBase64Url(encoder.encode(payloadJson));
  const signingInput = `${headerB64}.${payloadB64}`;

  const key = await crypto.subtle.importKey(
    'raw',
    encoder.encode(secret),
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['sign'],
  );
  const sig = await crypto.subtle.sign('HMAC', key, encoder.encode(signingInput));
  return `${signingInput}.${toBase64Url(new Uint8Array(sig))}`;
}

export async function verifyAuthToken(
  token: string,
  secret: string,
  nowMs: number = Date.now(),
): Promise<AuthTokenClaims | null> {
  const parts = token.split('.');
  if (parts.length !== 3) return null;
  const [headerB64, payloadB64, sigB64] = parts;
  const signingInput = `${headerB64}.${payloadB64}`;

  const key = await crypto.subtle.importKey(
    'raw',
    encoder.encode(secret),
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['sign'],
  );
  const expectedSig = await crypto.subtle.sign('HMAC', key, encoder.encode(signingInput));
  const expectedB64 = toBase64Url(new Uint8Array(expectedSig));

  const validSig = await constantTimeEqual(sigB64, expectedB64);
  if (!validSig) return null;

  try {
    const decoded = new TextDecoder().decode(fromBase64Url(payloadB64));
    const parsed = JSON.parse(decoded) as AuthTokenClaims;
    if (typeof parsed.exp !== 'number' || parsed.exp < nowMs) {
      return null;
    }
    return parsed;
  } catch {
    return null;
  }
}

export interface ImageValidationResult {
  readonly ok: boolean;
  readonly detectedMime?: 'image/jpeg' | 'image/png' | 'image/webp';
  readonly reasonAr?: string;
  readonly statusCode: number;
}

const MAX_IMAGE_BYTES = 2 * 1024 * 1024; // 2 MB strict cap

export function validateImageUpload(
  declaredContentType: string,
  bytes: Uint8Array,
): ImageValidationResult {
  if (bytes.byteLength === 0) {
    return { ok: false, statusCode: 400, reasonAr: 'ملف الصورة فارغ' };
  }
  if (bytes.byteLength > MAX_IMAGE_BYTES) {
    return {
      ok: false,
      statusCode: 413,
      reasonAr: 'حجم الصورة يتجاوز الحد الأقصى المسموح (2 ميجابايت)',
    };
  }
  const cleanMime = declaredContentType.split(';')[0].trim().toLowerCase();
  const isJpegMagic = bytes.length >= 3 && bytes[0] === 0xff && bytes[1] === 0xd8 && bytes[2] === 0xff;
  const isPngMagic =
    bytes.length >= 8 &&
    bytes[0] === 0x89 &&
    bytes[1] === 0x50 &&
    bytes[2] === 0x4e &&
    bytes[3] === 0x47;
  const isWebpMagic =
    bytes.length >= 12 &&
    bytes[0] === 0x52 &&
    bytes[1] === 0x49 &&
    bytes[2] === 0x46 &&
    bytes[3] === 0x46 &&
    bytes[8] === 0x57 &&
    bytes[9] === 0x45 &&
    bytes[10] === 0x42 &&
    bytes[11] === 0x50;

  let detected: 'image/jpeg' | 'image/png' | 'image/webp' | null = null;
  if (isJpegMagic) detected = 'image/jpeg';
  else if (isPngMagic) detected = 'image/png';
  else if (isWebpMagic) detected = 'image/webp';

  if (!detected) {
    return {
      ok: false,
      statusCode: 415,
      reasonAr: 'نوع الملف غير مسموح — يقبل فقط صور JPEG أو PNG أو WebP حقيقية',
    };
  }
  if (cleanMime && cleanMime !== 'application/octet-stream' && cleanMime !== detected) {
    return {
      ok: false,
      statusCode: 415,
      reasonAr: 'امتداد الصورة المعلن لا يطابق البصمة الحقيقية للملف',
    };
  }
  return { ok: true, detectedMime: detected, statusCode: 200 };
}

/**
 * Courier registration codes (4 digits, per branch): the plaintext must be
 * displayable to authorised restaurant staff, so it is stored AES-GCM
 * encrypted, plus an HMAC hash for constant-time comparison. Both keys are
 * derived from the server JWT secret via HKDF with distinct info labels, so
 * no new secret has to be provisioned. Rotating the JWT secret invalidates
 * stored ciphertexts; the service detects the decrypt failure and rotates
 * the code instead of failing the request.
 */
const COURIER_CODE_HKDF_SALT = 'qadora-courier-registration-code-v1';

async function deriveCourierCodeKey(
  secret: string,
  info: string,
  algorithm: AesKeyGenParams | HmacKeyGenParams,
  usages: KeyUsage[],
): Promise<CryptoKey> {
  const material = await crypto.subtle.importKey('raw', encoder.encode(secret), 'HKDF', false, [
    'deriveKey',
  ]);
  return crypto.subtle.deriveKey(
    {
      name: 'HKDF',
      hash: 'SHA-256',
      salt: encoder.encode(COURIER_CODE_HKDF_SALT),
      info: encoder.encode(info),
    },
    material,
    algorithm,
    false,
    usages,
  );
}

export async function hashCourierRegistrationCode(
  secret: string,
  branchId: string,
  code: string,
): Promise<string> {
  const key = await deriveCourierCodeKey(
    secret,
    'code-hash',
    { name: 'HMAC', hash: 'SHA-256' },
    ['sign'],
  );
  const sig = await crypto.subtle.sign('HMAC', key, encoder.encode(`${branchId}::${code}`));
  return toHex(new Uint8Array(sig));
}

/** Returns `v1.<iv base64url>.<ciphertext base64url>`. */
export async function encryptCourierRegistrationCode(
  secret: string,
  branchId: string,
  code: string,
): Promise<string> {
  const key = await deriveCourierCodeKey(secret, 'code-encryption', { name: 'AES-GCM', length: 256 }, [
    'encrypt',
  ]);
  const iv = new Uint8Array(12);
  crypto.getRandomValues(iv);
  const ciphertext = await crypto.subtle.encrypt(
    { name: 'AES-GCM', iv, additionalData: encoder.encode(branchId) },
    key,
    encoder.encode(code),
  );
  return `v1.${toBase64Url(iv)}.${toBase64Url(new Uint8Array(ciphertext))}`;
}

/** Returns null (never throws) when the ciphertext cannot be opened. */
export async function decryptCourierRegistrationCode(
  secret: string,
  branchId: string,
  stored: string,
): Promise<string | null> {
  try {
    const parts = stored.split('.');
    if (parts.length !== 3 || parts[0] !== 'v1') return null;
    const key = await deriveCourierCodeKey(
      secret,
      'code-encryption',
      { name: 'AES-GCM', length: 256 },
      ['decrypt'],
    );
    const plaintext = await crypto.subtle.decrypt(
      {
        name: 'AES-GCM',
        iv: fromBase64Url(parts[1]),
        additionalData: encoder.encode(branchId),
      },
      key,
      fromBase64Url(parts[2]),
    );
    const code = new TextDecoder().decode(plaintext);
    return /^\d{4}$/.test(code) ? code : null;
  } catch {
    return null;
  }
}
