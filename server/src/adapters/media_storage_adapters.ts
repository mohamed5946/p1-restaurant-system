import type { IDatabaseAdapter } from '../contracts/database.ts';

export interface R2ObjectBodyLike {
  arrayBuffer(): Promise<ArrayBuffer>;
  readonly httpMetadata?: { readonly contentType?: string };
}

export interface R2BucketLike {
  put(
    key: string,
    value: Uint8Array | ArrayBuffer,
    options?: { readonly httpMetadata?: { readonly contentType?: string } },
  ): Promise<unknown>;
  get(key: string): Promise<R2ObjectBodyLike | null>;
}

export interface StoredMediaObject {
  readonly id: string;
  readonly mimeType: string;
  readonly sizeBytes: number;
  readonly bytes: Uint8Array;
}

export interface IMediaStorageAdapter {
  storeImage(params: {
    readonly bytes: Uint8Array;
    readonly mimeType: 'image/jpeg' | 'image/png' | 'image/webp';
    readonly uploadedBy: string;
    readonly nowMs?: number;
  }): Promise<{ readonly id: string; readonly urlPath: string; readonly sizeBytes: number }>;

  loadImage(id: string): Promise<StoredMediaObject | null>;
}

function bytesToBase64(bytes: Uint8Array): string {
  let binary = '';
  const chunkSize = 0x8000;
  for (let i = 0; i < bytes.length; i += chunkSize) {
    const sub = bytes.subarray(i, i + chunkSize);
    binary += String.fromCharCode(...sub);
  }
  return btoa(binary);
}

function base64ToBytes(b64: string): Uint8Array {
  const binary = atob(b64);
  const out = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) {
    out[i] = binary.charCodeAt(i);
  }
  return out;
}

function extForMime(mime: 'image/jpeg' | 'image/png' | 'image/webp'): string {
  if (mime === 'image/webp') return 'webp';
  if (mime === 'image/png') return 'png';
  return 'jpg';
}

/**
 * Hybrid SOLID Media Storage Adapter:
 * - Uses Cloudflare R2 (`MEDIA_BUCKET`) automatically when bound in Worker env.
 * - Falls back seamlessly to D1/SQLite `media_assets` table when R2 is not bound yet
 *   so product images store and render end-to-end without requiring paid external setup.
 */
export class HybridMediaStorageAdapter implements IMediaStorageAdapter {
  private readonly db: IDatabaseAdapter;
  private readonly r2?: R2BucketLike;

  constructor(db: IDatabaseAdapter, r2?: R2BucketLike) {
    this.db = db;
    this.r2 = r2;
  }

  async storeImage(params: {
    readonly bytes: Uint8Array;
    readonly mimeType: 'image/jpeg' | 'image/png' | 'image/webp';
    readonly uploadedBy: string;
    readonly nowMs?: number;
  }): Promise<{ readonly id: string; readonly urlPath: string; readonly sizeBytes: number }> {
    const nowMs = params.nowMs ?? Date.now();
    const ext = extForMime(params.mimeType);
    const id = `med_${crypto.randomUUID().replace(/-/g, '').slice(0, 16)}.${ext}`;

    if (this.r2) {
      const r2Key = `products/${id}`;
      await this.r2.put(r2Key, params.bytes, {
        httpMetadata: { contentType: params.mimeType },
      });
      await this.db.execute(
        `INSERT INTO media_assets (
           id, mime_type, size_bytes, storage_backend, r2_key, data_base64, uploaded_by, created_at
         ) VALUES (?, ?, ?, 'r2', ?, NULL, ?, ?)`,
        [id, params.mimeType, params.bytes.byteLength, r2Key, params.uploadedBy, nowMs],
      );
    } else {
      const b64 = bytesToBase64(params.bytes);
      await this.db.execute(
        `INSERT INTO media_assets (
           id, mime_type, size_bytes, storage_backend, r2_key, data_base64, uploaded_by, created_at
         ) VALUES (?, ?, ?, 'sql', NULL, ?, ?, ?)`,
        [id, params.mimeType, params.bytes.byteLength, b64, params.uploadedBy, nowMs],
      );
    }

    return {
      id,
      urlPath: `/api/v1/media/${id}`,
      sizeBytes: params.bytes.byteLength,
    };
  }

  async loadImage(id: string): Promise<StoredMediaObject | null> {
    const cleanId = id.trim();
    if (!/^med_[a-zA-Z0-9._-]+$/.test(cleanId)) {
      return null;
    }

    const row = await this.db.queryFirst<{
      id: string;
      mime_type: string;
      size_bytes: number;
      storage_backend: string;
      r2_key: string | null;
      data_base64: string | null;
    }>('SELECT * FROM media_assets WHERE id = ?', [cleanId]);

    if (!row) return null;

    if (row.storage_backend === 'r2' && row.r2_key && this.r2) {
      const obj = await this.r2.get(row.r2_key);
      if (!obj) return null;
      const buf = await obj.arrayBuffer();
      return {
        id: row.id,
        mimeType: obj.httpMetadata?.contentType ?? row.mime_type,
        sizeBytes: buf.byteLength,
        bytes: new Uint8Array(buf),
      };
    }

    if (row.data_base64) {
      const bytes = base64ToBytes(row.data_base64);
      return {
        id: row.id,
        mimeType: row.mime_type,
        sizeBytes: bytes.byteLength,
        bytes,
      };
    }

    return null;
  }
}
