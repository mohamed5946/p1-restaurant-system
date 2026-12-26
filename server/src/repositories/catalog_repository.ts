import type { IDatabaseAdapter } from '../contracts/database.ts';
import type {
  BranchRecord,
  CategoryView,
  MenuItemView,
  MenuOptionGroup,
  UserRole,
  VoucherView,
} from '../domain/types.ts';

export class CatalogRepository {
  private readonly db: IDatabaseAdapter;

  constructor(db: IDatabaseAdapter) {
    this.db = db;
  }

  async listBranches(): Promise<BranchRecord[]> {
    const rows = await this.db.queryAll<Record<string, unknown>>(
      `SELECT b.*,
              (SELECT COUNT(1) FROM orders o
               WHERE o.branch_id = b.id
                 AND o.status IN ('pending_acceptance', 'preparing', 'ready')) AS active_orders_count
       FROM branches b
       ORDER BY b.created_at ASC, b.id ASC`,
    );

    return rows.map((r) => ({
      id: String(r.id),
      nameAr: String(r.name_ar),
      nameEn: String(r.name_en),
      addressAr: String(r.address_ar),
      lat: Number(r.lat),
      lng: Number(r.lng),
      deliveryRadiusKm: Number(r.delivery_radius_km),
      zones: JSON.parse(String(r.zones_json || '[]')) as string[],
      isOpen: Number(r.is_open) === 1,
      maxActiveOrders: Number(r.max_active_orders),
      activeOrdersCount: Number(r.active_orders_count ?? 0),
      prepBaseMinutes: Number(r.prep_base_minutes),
      deliveryFeePiasters: Number(r.delivery_fee_piasters),
      printerIp: String(r.printer_ip ?? ''),
      printerPort: Number(r.printer_port ?? 9100),
    }));
  }

  async getBranchById(branchId: string): Promise<BranchRecord | null> {
    const branches = await this.listBranches();
    return branches.find((b) => b.id === branchId) ?? null;
  }

  async updateBranchSettings(params: {
    readonly branchId: string;
    readonly isOpen?: boolean;
    readonly maxActiveOrders?: number;
    readonly printerIp?: string;
    readonly printerPort?: number;
  }): Promise<BranchRecord> {
    const existing = await this.getBranchById(params.branchId);
    if (!existing) throw new Error('الفرع غير موجود');

    const nextOpen = params.isOpen !== undefined ? (params.isOpen ? 1 : 0) : existing.isOpen ? 1 : 0;
    const nextCap =
      params.maxActiveOrders !== undefined
        ? Math.max(1, Math.min(500, Math.floor(params.maxActiveOrders)))
        : existing.maxActiveOrders;
    const nextIp = params.printerIp !== undefined ? params.printerIp.trim() : existing.printerIp;
    const nextPort =
      params.printerPort !== undefined
        ? Math.max(1, Math.min(65535, Math.floor(params.printerPort)))
        : existing.printerPort;

    await this.db.execute(
      `UPDATE branches
       SET is_open = ?, max_active_orders = ?, printer_ip = ?, printer_port = ?
       WHERE id = ?`,
      [nextOpen, nextCap, nextIp, nextPort, params.branchId],
    );

    const updated = await this.getBranchById(params.branchId);
    if (!updated) throw new Error('فشل تحديث الفرع');
    return updated;
  }

  async createBranch(params: {
    readonly nameAr: string;
    readonly nameEn: string;
    readonly addressAr: string;
    readonly lat: number;
    readonly lng: number;
    readonly deliveryRadiusKm: number;
    readonly zones: readonly string[];
    readonly deliveryFeePiasters: number;
    readonly maxActiveOrders?: number;
  }): Promise<BranchRecord> {
    const id = `br_${crypto.randomUUID().slice(0, 8)}`;
    await this.db.execute(
      `INSERT INTO branches (
         id, name_ar, name_en, address_ar, lat, lng, delivery_radius_km,
         zones_json, is_open, max_active_orders, prep_base_minutes, delivery_fee_piasters,
         printer_ip, printer_port, created_at
       ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, 1, ?, 15, ?, '', 9100, ?)`,
      [
        id,
        params.nameAr.trim(),
        params.nameEn.trim() || params.nameAr.trim(),
        params.addressAr.trim(),
        params.lat,
        params.lng,
        params.deliveryRadiusKm,
        JSON.stringify(params.zones),
        params.maxActiveOrders ?? 25,
        Math.max(0, Math.floor(params.deliveryFeePiasters)),
        Date.now(),
      ],
    );
    const created = await this.getBranchById(id);
    if (!created) throw new Error('فشل إنشاء الفرع الجديد');
    return created;
  }

  async listCategories(): Promise<CategoryView[]> {
    const rows = await this.db.queryAll<Record<string, unknown>>(
      'SELECT * FROM categories ORDER BY sort_order ASC, id ASC',
    );
    return rows.map((r) => ({
      id: String(r.id),
      nameAr: String(r.name_ar),
      nameEn: String(r.name_en),
      iconKey: String(r.icon_key),
      tintHex: String(r.tint_hex),
      sortOrder: Number(r.sort_order),
    }));
  }

  async listMenuForBranch(
    branchId: string,
    includeUnavailable: boolean = false,
  ): Promise<MenuItemView[]> {
    const rows = await this.db.queryAll<Record<string, unknown>>(
      `SELECT m.*,
              o.is_available AS ov_is_available,
              o.override_price_piasters AS ov_price,
              o.pending_price_piasters AS ov_pending_price,
              o.price_status AS ov_price_status
       FROM menu_items m
       LEFT JOIN branch_item_overrides o
         ON o.item_id = m.id AND o.branch_id = ?
       WHERE m.is_active = 1
         AND (m.branch_only_id IS NULL OR m.branch_only_id = ?)
       ORDER BY m.for_you DESC, m.id ASC`,
      [branchId, branchId],
    );

    const mapped: MenuItemView[] = rows.map((r) => {
      const isAvailable =
        r.ov_is_available === null || r.ov_is_available === undefined
          ? true
          : Number(r.ov_is_available) === 1;
      const basePrice = Number(r.base_price_piasters);
      const priceStatus = (r.ov_price_status as MenuItemView['priceStatus']) ?? 'none';
      const approvedOverride =
        priceStatus === 'approved' && r.ov_price !== null && r.ov_price !== undefined
          ? Number(r.ov_price)
          : null;
      const effectivePrice = approvedOverride ?? basePrice;

      return {
        id: String(r.id),
        categoryId: String(r.category_id),
        nameAr: String(r.name_ar),
        nameEn: String(r.name_en),
        descriptionAr: String(r.description_ar),
        descriptionEn: String(r.description_en),
        basePricePiasters: basePrice,
        effectivePricePiasters: effectivePrice,
        pendingPricePiasters:
          r.ov_pending_price !== null && r.ov_pending_price !== undefined
            ? Number(r.ov_pending_price)
            : null,
        priceStatus,
        isAvailable,
        calories: Number(r.calories),
        prepMinutes: Number(r.prep_minutes),
        rating: Number(r.rating),
        reviewsLabel: String(r.reviews_label),
        imageUrl: String(r.image_url),
        forYou: Number(r.for_you) === 1,
        branchOnlyId: r.branch_only_id ? String(r.branch_only_id) : null,
        options: JSON.parse(String(r.options_json || '[]')) as MenuOptionGroup[],
      };
    });

    return includeUnavailable ? mapped : mapped.filter((i) => i.isAvailable);
  }

  async getMenusByBranchMap(
    branches: readonly BranchRecord[],
  ): Promise<Map<string, Map<string, MenuItemView>>> {
    const out = new Map<string, Map<string, MenuItemView>>();
    for (const b of branches) {
      const items = await this.listMenuForBranch(b.id, true);
      const itemMap = new Map<string, MenuItemView>();
      for (const item of items) {
        itemMap.set(item.id, item);
      }
      out.set(b.id, itemMap);
    }
    return out;
  }

  async updateBranchItemControl(params: {
    readonly branchId: string;
    readonly itemId: string;
    readonly actorId: string;
    readonly actorRole: UserRole;
    readonly isAvailable?: boolean;
    readonly requestOverridePricePiasters?: number | null;
  }): Promise<MenuItemView> {
    const items = await this.listMenuForBranch(params.branchId, true);
    const current = items.find((i) => i.id === params.itemId);
    if (!current) {
      throw new Error('الصنف غير موجود في هذا الفرع');
    }

    const nextAvailable =
      params.isAvailable !== undefined ? (params.isAvailable ? 1 : 0) : current.isAvailable ? 1 : 0;

    let overridePrice: number | null =
      current.priceStatus === 'approved' ? current.effectivePricePiasters : null;
    let pendingPrice: number | null = current.pendingPricePiasters;
    let priceStatus: MenuItemView['priceStatus'] = current.priceStatus;
    let requestedBy: string | null = null;
    let approvedBy: string | null = null;

    if (params.requestOverridePricePiasters !== undefined) {
      if (params.requestOverridePricePiasters === null) {
        overridePrice = null;
        pendingPrice = null;
        priceStatus = 'none';
      } else {
        const candidate = Math.floor(params.requestOverridePricePiasters);
        if (candidate <= 0) throw new Error('السعر المقترح يجب أن يكون أكبر من صفر');
        if (params.actorRole === 'owner') {
          // Owner approval is immediate
          overridePrice = candidate;
          pendingPrice = null;
          priceStatus = 'approved';
          approvedBy = params.actorId;
        } else {
          // Branch staff cannot self-approve price overrides — must wait for Owner!
          pendingPrice = candidate;
          priceStatus = 'pending';
          requestedBy = params.actorId;
        }
      }
    }

    await this.db.execute(
      `INSERT INTO branch_item_overrides (
         branch_id, item_id, is_available, override_price_piasters, pending_price_piasters,
         price_status, requested_by, approved_by, updated_at
       ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
       ON CONFLICT(branch_id, item_id) DO UPDATE SET
         is_available = excluded.is_available,
         override_price_piasters = excluded.override_price_piasters,
         pending_price_piasters = excluded.pending_price_piasters,
         price_status = excluded.price_status,
         requested_by = COALESCE(excluded.requested_by, branch_item_overrides.requested_by),
         approved_by = COALESCE(excluded.approved_by, branch_item_overrides.approved_by),
         updated_at = excluded.updated_at`,
      [
        params.branchId,
        params.itemId,
        nextAvailable,
        overridePrice,
        pendingPrice,
        priceStatus,
        requestedBy,
        approvedBy,
        Date.now(),
      ],
    );

    const refreshed = await this.listMenuForBranch(params.branchId, true);
    const updated = refreshed.find((i) => i.id === params.itemId);
    if (!updated) throw new Error('فشل تحديث الصنف');
    return updated;
  }

  async decidePriceOverride(params: {
    readonly branchId: string;
    readonly itemId: string;
    readonly ownerId: string;
    readonly approve: boolean;
  }): Promise<MenuItemView> {
    const row = await this.db.queryFirst<Record<string, unknown>>(
      'SELECT * FROM branch_item_overrides WHERE branch_id = ? AND item_id = ?',
      [params.branchId, params.itemId],
    );
    if (!row || row.pending_price_piasters === null || row.pending_price_piasters === undefined) {
      throw new Error('لا يوجد طلب تعديل سعر معلق لهذا الصنف');
    }

    if (params.approve) {
      await this.db.execute(
        `UPDATE branch_item_overrides
         SET override_price_piasters = pending_price_piasters,
             pending_price_piasters = NULL,
             price_status = 'approved',
             approved_by = ?,
             updated_at = ?
         WHERE branch_id = ? AND item_id = ?`,
        [params.ownerId, Date.now(), params.branchId, params.itemId],
      );
    } else {
      await this.db.execute(
        `UPDATE branch_item_overrides
         SET pending_price_piasters = NULL,
             price_status = 'rejected',
             approved_by = ?,
             updated_at = ?
         WHERE branch_id = ? AND item_id = ?`,
        [params.ownerId, Date.now(), params.branchId, params.itemId],
      );
    }

    const refreshed = await this.listMenuForBranch(params.branchId, true);
    const updated = refreshed.find((i) => i.id === params.itemId);
    if (!updated) throw new Error('فشل تحديث حالة السعر');
    return updated;
  }

  async listPendingPriceOverrides(): Promise<Array<Record<string, unknown>>> {
    return this.db.queryAll<Record<string, unknown>>(
      `SELECT o.branch_id, b.name_ar AS branch_name_ar,
              o.item_id, m.name_ar AS item_name_ar,
              m.base_price_piasters, o.pending_price_piasters,
              o.requested_by, o.updated_at
       FROM branch_item_overrides o
       JOIN branches b ON b.id = o.branch_id
       JOIN menu_items m ON m.id = o.item_id
       WHERE o.price_status = 'pending'
       ORDER BY o.updated_at DESC`,
    );
  }

  async createMenuItem(params: {
    readonly categoryId: string;
    readonly nameAr: string;
    readonly nameEn?: string;
    readonly descriptionAr: string;
    readonly basePricePiasters: number;
    readonly calories?: number;
    readonly prepMinutes?: number;
    readonly imageUrl?: string;
    readonly branchOnlyId?: string | null;
  }): Promise<string> {
    const id = `item_${crypto.randomUUID().slice(0, 8)}`;
    await this.db.execute(
      `INSERT INTO menu_items (
         id, category_id, name_ar, name_en, description_ar, description_en,
         base_price_piasters, calories, prep_minutes, rating, reviews_label,
         image_url, for_you, branch_only_id, options_json, is_active
       ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 4.8, 'جديد', ?, 1, ?, '[]', 1)`,
      [
        id,
        params.categoryId,
        params.nameAr.trim(),
        (params.nameEn ?? params.nameAr).trim(),
        params.descriptionAr.trim(),
        params.descriptionAr.trim(),
        Math.floor(params.basePricePiasters),
        params.calories ?? 420,
        params.prepMinutes ?? 12,
        params.imageUrl?.trim() ||
          'https://images.unsplash.com/photo-1568901346375-23c9450c58cd?w=600&q=80',
        params.branchOnlyId ?? null,
      ],
    );
    return id;
  }

  async listActiveVouchers(): Promise<VoucherView[]> {
    const rows = await this.db.queryAll<Record<string, unknown>>(
      'SELECT * FROM vouchers WHERE is_active = 1 ORDER BY min_subtotal_piasters ASC',
    );
    return rows.map((r) => ({
      code: String(r.code),
      badgeAr: String(r.badge_ar),
      titleAr: String(r.title_ar),
      subtitleAr: String(r.subtitle_ar),
      discountType: r.discount_type as VoucherView['discountType'],
      discountValue: Number(r.discount_value),
      minSubtotalPiasters: Number(r.min_subtotal_piasters),
      maxDiscountPiasters: Number(r.max_discount_piasters),
    }));
  }

  async findVoucher(code: string): Promise<VoucherView | null> {
    const clean = code.trim().toUpperCase();
    const list = await this.listActiveVouchers();
    return list.find((v) => v.code === clean) ?? null;
  }

  async isVoucherRedeemedByCustomer(customerId: string, code: string): Promise<boolean> {
    const row = await this.db.queryFirst<{ order_id: string }>(
      'SELECT order_id FROM voucher_redemptions WHERE customer_id = ? AND voucher_code = ?',
      [customerId, code.trim().toUpperCase()],
    );
    return row !== null;
  }
}
