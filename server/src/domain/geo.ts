/**
 * Geographic validation + distance helpers shared by branch pins, customer
 * delivery pins, active-order location edits and delivery geofencing.
 *
 * Rules (fail closed, never silently store a bad pin):
 * - lat must be a finite number in [-90, 90], lng in [-180, 180].
 * - (0, 0) is rejected: it is the "unset" sentinel, not a real pin in Egypt.
 * - A pin is either fully present (lat+lng) or fully absent.
 */

export class LocationValidationError extends Error {
  readonly statusCode: number;
  readonly errorCode: string;
  readonly details?: Record<string, unknown>;
  constructor(
    message: string,
    statusCode: number = 400,
    errorCode: string = 'LOCATION_INVALID',
    details?: Record<string, unknown>,
  ) {
    super(message);
    this.name = 'LocationValidationError';
    this.statusCode = statusCode;
    this.errorCode = errorCode;
    this.details = details;
  }
}

export interface GeoPin {
  readonly lat: number;
  readonly lng: number;
}

export function isValidPin(lat: unknown, lng: unknown): lat is number {
  return (
    typeof lat === 'number' &&
    typeof lng === 'number' &&
    Number.isFinite(lat) &&
    Number.isFinite(lng) &&
    lat >= -90 &&
    lat <= 90 &&
    lng >= -180 &&
    lng <= 180 &&
    !(lat === 0 && lng === 0)
  );
}

/**
 * Validate a required pin (branch location, location-edit target, courier
 * GPS at delivery). Throws LocationValidationError with a clear Arabic
 * message; returns the pin unchanged (exact coordinates are preserved).
 */
export function requireValidPin(
  lat: unknown,
  lng: unknown,
  labelAr: string = 'الموقع',
): GeoPin {
  if (lat === undefined || lat === null || lng === undefined || lng === null) {
    throw new LocationValidationError(
      `${labelAr}: يجب تحديد نقطة الموقع على الخريطة (خط العرض وخط الطول)`,
      400,
      'LOCATION_REQUIRED',
    );
  }
  if (!isValidPin(lat, lng)) {
    throw new LocationValidationError(
      `${labelAr}: إحداثيات غير صالحة — خط العرض بين -90 و 90 وخط الطول بين -180 و 180`,
      400,
      'LOCATION_INVALID',
    );
  }
  return { lat: lat as number, lng: lng as number };
}

/**
 * Validate an optional pin (order creation may be address-only). Both
 * coordinates or neither; a half pin or out-of-range value is rejected
 * instead of being silently stored/ignored.
 */
export function optionalValidPin(
  lat: unknown,
  lng: unknown,
  labelAr: string = 'موقع التوصيل',
): GeoPin | null {
  const hasLat = lat !== undefined && lat !== null;
  const hasLng = lng !== undefined && lng !== null;
  if (!hasLat && !hasLng) return null;
  if (hasLat !== hasLng) {
    throw new LocationValidationError(
      `${labelAr}: يجب إرسال خط العرض وخط الطول معًا أو عدم إرسالهما`,
      400,
      'LOCATION_INVALID',
    );
  }
  return requireValidPin(lat, lng, labelAr);
}

/** Precise haversine distance in metres (no rounding to 10m steps). */
export function haversineDistanceMeters(
  lat1: number,
  lng1: number,
  lat2: number,
  lng2: number,
): number {
  const toRad = (deg: number) => (deg * Math.PI) / 180;
  const earthRadiusMeters = 6_371_000;
  const dLat = toRad(lat2 - lat1);
  const dLng = toRad(lng2 - lng1);
  const a =
    Math.sin(dLat / 2) * Math.sin(dLat / 2) +
    Math.cos(toRad(lat1)) * Math.cos(toRad(lat2)) * Math.sin(dLng / 2) * Math.sin(dLng / 2);
  const c = 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
  return earthRadiusMeters * c;
}

export type DeliveryPinSource = 'gps' | 'manual';

export function normalizePinSource(value: unknown): DeliveryPinSource {
  return value === 'manual' ? 'manual' : 'gps';
}

/** GPS accuracy in metres: optional, finite, 0..10000 when present. */
export function optionalAccuracyMeters(value: unknown): number | null {
  if (value === undefined || value === null) return null;
  if (typeof value !== 'number' || !Number.isFinite(value) || value < 0 || value > 10_000) {
    throw new LocationValidationError(
      'دقة الموقع (accuracyMeters) يجب أن تكون رقمًا بين 0 و 10000 متر',
      400,
      'LOCATION_INVALID',
    );
  }
  return value;
}
