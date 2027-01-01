import type { IDatabaseAdapter } from '../contracts/database.ts';
import type {
  BranchRecord,
  CategoryView,
  MenuItemView,
  MenuOptionChoice,
  MenuOptionGroup,
  UserRole,
  VoucherView,
} from '../domain/types.ts';

function sanitizeOptionGroupsInput(rawGroups: unknown): MenuOptionGroup[] {
  if (!Array.isArray(rawGroups)) return [];

  const groups: MenuOptionGroup[] = [];
  for (let gIdx = 0; gIdx < rawGroups.length; gIdx++) {
    const raw = rawGroups[gIdx];
    if (!raw || typeof raw !== 'object') continue;
    const obj = raw as Record<string, unknown>;
    const titleAr = String(obj.titleAr ?? '').trim();
    if (titleAr.length === 0) continue;

    const rawChoices = Array.isArray(obj.choices) ? obj.choices : [];
    const choices: MenuOptionChoice[] = [];
    for (let cIdx = 0; cIdx < rawChoices.length; cIdx++) {
      const chRaw = rawChoices[cIdx];
      if (!chRaw || typeof chRaw !== 'object') continue;
      const ch = chRaw as Record<string, unknown>;
      const nameAr = String(ch.nameAr ?? '').trim();
      if (nameAr.length === 0) continue;

      const delta = Math.max(0, Math.floor(Number(ch.deltaPiasters ?? 0) || 0));
      const id =
        String(ch.id ?? '').trim() ||
        `ch_${gIdx + 1}_${cIdx + 1}_${crypto.randomUUID().slice(0, 6)}`;
      choices.push({
        id,
        nameAr,
        ...(typeof ch.nameEn === 'string' && ch.nameEn.trim().length > 0
          ? { nameEn: ch.nameEn.trim() }
          : {}),
        deltaPiasters: delta,
        sortOrder: typeof ch.sortOrder === 'number' ? Math.floor(ch.sortOrder) : cIdx,
        isAvailable: ch.isAvailable !== false,
      });
    }

    if (choices.length === 0) continue;
    choices.sort((a, b) => (a.sortOrder ?? 0) - (b.sortOrder ?? 0));

    const isRequired = Boolean(obj.isRequired);
    const rawMin =
      typeof obj.minSelect === 'number' && Number.isFinite(obj.minSelect)
        ? Math.max(0, Math.floor(obj.minSelect))
        : isRequired
          ? 1
          : 0;
    const minSelect = isRequired ? Math.max(1, Math.min(rawMin, choices.length)) : Math.min(rawMin, choices.length);

    const isRadioExplicit = typeof obj.isRadio === 'boolean' ? obj.isRadio : undefined;
    const rawMax =
      typeof obj.maxSelect === 'number' && Number.isFinite(obj.maxSelect) && obj.maxSelect > 0
        ? Math.floor(obj.maxSelect)
        : isRadioExplicit === true
          ? 1
          : choices.length;
    const maxSelect = Math.max(minSelect || 1, Math.min(rawMax, choices.length));
    const isRadio = maxSelect === 1 && (isRadioExplicit ?? isRequired);

    const defaultBadge = isRequired
      ? maxSelect === 1
        ? 'إجباري · اختر 1'
        : minSelect === maxSelect
          ? `إجباري · اختر ${minSelect}`
          : `إجباري · ${minSelect} إلى ${maxSelect}`
      : maxSelect < choices.length
        ? `اختياري · حتى ${maxSelect}`
        : 'اختياري';

    const groupId =
      String(obj.id ?? '').trim() || `grp_${gIdx + 1}_${crypto.randomUUID().slice(0, 6)}`;

    groups.push({
      id: groupId,
      titleAr,
      ...(typeof obj.titleEn === 'string' && obj.titleEn.trim().length > 0
        ? { titleEn: obj.titleEn.trim() }
        : {}),
      isRadio,
      isRequired: isRequired || minSelect > 0,
      minSelect,
      maxSelect,
      sortOrder: typeof obj.sortOrder === 'number' ? Math.floor(obj.sortOrder) : gIdx,
      badgeAr: String(obj.badgeAr ?? '').trim() || defaultBadge,
      choices,
    });
  }

  groups.sort((a, b) => a.sortOrder - b.sortOrder);
  return groups;
}

export class CatalogRepository {
  private readonly db: IDatabaseAdapter;

  constructor(db: IDatabaseAdapter) {
    this.db = db;
  }

  private mapBranchRow(r: Record<string, unknown>): BranchRecord {
    return {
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
    };
  }

  private static readonly BRANCH_COLUMNS = `b.id, b.name_ar, b.name_en, b.address_ar, b.lat, b.lng,
              b.delivery_radius_km, b.zones_json, b.is_open, b.max_active_orders,
              b.prep_base_minutes, b.delivery_fee_piasters, b.printer_ip, b.printer_port,
              (SELECT COUNT(1) FROM orders o
               WHERE o.branch_id = b.id
                 AND o.status IN ('pending_acceptance', 'preparing', 'ready')) AS active_orders_count`;

  async listBranches(): Promise<BranchRecord[]> {
    const rows = await this.db.queryAll<Record<string, unknown>>(
      `SELECT ${CatalogRepository.BRANCH_COLUMNS}
       FROM branches b
       ORDER BY b.created_at ASC, b.id ASC`,
    );
    return rows.map((r) => this.mapBranchRow(r));
  }

  async getBranchById(branchId: string): Promise<BranchRecord | null> {
    const row = await this.db.queryFirst<Record<string, unknown>>(
      `SELECT ${CatalogRepository.BRANCH_COLUMNS} FROM branches b WHERE b.id = ?`,
      [branchId],
    );
    return row ? this.mapBranchRow(row) : null;
  }

  async updateBranchSettings(params: {
    readonly branchId: string;
    readonly nameAr?: string;
    readonly nameEn?: string;
    readonly addressAr?: string;
    readonly lat?: number;
    readonly lng?: number;
    readonly deliveryRadiusKm?: number;
    readonly zones?: readonly string[];
    readonly deliveryFeePiasters?: number;
    readonly prepBaseMinutes?: number;
    readonly isOpen?: boolean;
    readonly maxActiveOrders?: number;
    readonly printerIp?: string;
    readonly printerPort?: number;
  }): Promise<BranchRecord> {
    const existing = await this.getBranchById(params.branchId);
    if (!existing) throw new Error('الفرع غير موجود');

    const nextNameAr = params.nameAr?.trim() || existing.nameAr;
    const nextNameEn = params.nameEn?.trim() || existing.nameEn;
    const nextAddressAr = params.addressAr?.trim() || existing.addressAr;
    const nextLat =
      typeof params.lat === 'number' && Number.isFinite(params.lat) ? params.lat : existing.lat;
    const nextLng =
      typeof params.lng === 'number' && Number.isFinite(params.lng) ? params.lng : existing.lng;
    const nextRadius =
      typeof params.deliveryRadiusKm === 'number' && params.deliveryRadiusKm > 0
        ? params.deliveryRadiusKm
        : existing.deliveryRadiusKm;
    const nextZones = params.zones ? JSON.stringify(params.zones) : JSON.stringify(existing.zones);
    const nextFee =
      typeof params.deliveryFeePiasters === 'number' && params.deliveryFeePiasters >= 0
        ? Math.floor(params.deliveryFeePiasters)
        : existing.deliveryFeePiasters;
    const nextPrep =
      typeof params.prepBaseMinutes === 'number' && params.prepBaseMinutes >= 1
        ? Math.floor(params.prepBaseMinutes)
        : existing.prepBaseMinutes;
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
       SET name_ar = ?, name_en = ?, address_ar = ?, lat = ?, lng = ?,
           delivery_radius_km = ?, zones_json = ?, delivery_fee_piasters = ?,
           prep_base_minutes = ?, is_open = ?, max_active_orders = ?,
           printer_ip = ?, printer_port = ?
       WHERE id = ?`,
      [
        nextNameAr,
        nextNameEn,
        nextAddressAr,
        nextLat,
        nextLng,
        nextRadius,
        nextZones,
        nextFee,
        nextPrep,
        nextOpen,
        nextCap,
        nextIp,
        nextPort,
        params.branchId,
      ],
    );

    const updated = await this.getBranchById(params.branchId);
    if (!updated) throw new Error('فشل تحديث الفرع');
    return updated;
  }

  async createBranch(params: {
    readonly id?: string;
    readonly nameAr: string;
    readonly nameEn?: string;
    readonly addressAr: string;
    readonly lat: number;
    readonly lng: number;
    readonly deliveryRadiusKm?: number;
    readonly zones: readonly string[];
    readonly deliveryFeePiasters: number;
    readonly prepBaseMinutes?: number;
    readonly maxActiveOrders?: number;
    readonly printerIp?: string;
    readonly printerPort?: number;
  }): Promise<BranchRecord> {
    if (params.nameAr.trim().length < 2) {
      throw new Error('اسم الفرع مطلوب');
    }
    if (params.addressAr.trim().length < 3) {
      throw new Error('عنوان الفرع التفصيلي مطلوب');
    }
    const id = params.id?.trim() || `br_${crypto.randomUUID().slice(0, 8)}`;
    await this.db.execute(
      `INSERT INTO branches (
         id, name_ar, name_en, address_ar, lat, lng, delivery_radius_km,
         zones_json, is_open, max_active_orders, prep_base_minutes, delivery_fee_piasters,
         printer_ip, printer_port, created_at
       ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, 1, ?, ?, ?, ?, ?, ?)`,
      [
        id,
        params.nameAr.trim(),
        (params.nameEn ?? params.nameAr).trim() || params.nameAr.trim(),
        params.addressAr.trim(),
        params.lat,
        params.lng,
        params.deliveryRadiusKm ?? 8.5,
        JSON.stringify(params.zones),
        params.maxActiveOrders ?? 25,
        params.prepBaseMinutes ?? 15,
        Math.max(0, Math.floor(params.deliveryFeePiasters)),
        (params.printerIp ?? '').trim(),
        params.printerPort ?? 9100,
        Date.now(),
      ],
    );
    const created = await this.getBranchById(id);
    if (!created) throw new Error('فشل إنشاء الفرع الجديد');
    return created;
  }

  async listCategories(): Promise<CategoryView[]> {
    const rows = await this.db.queryAll<Record<string, unknown>>(
      'SELECT id, name_ar, name_en, icon_key, tint_hex, sort_order FROM categories ORDER BY sort_order ASC, id ASC',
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

  async createCategory(params: {
    readonly id?: string;
    readonly nameAr: string;
    readonly nameEn?: string;
    readonly iconKey?: string;
    readonly tintHex?: string;
    readonly sortOrder?: number;
  }): Promise<CategoryView> {
    const nameAr = params.nameAr.trim();
    if (nameAr.length < 2) {
      throw new Error('اسم التصنيف مطلوب');
    }
    const existing = await this.listCategories();
    const id =
      params.id?.trim().toLowerCase().replace(/[^a-z0-9_-]/g, '') ||
      `cat_${crypto.randomUUID().slice(0, 8)}`;
    const nextSort =
      typeof params.sortOrder === 'number'
        ? Math.floor(params.sortOrder)
        : existing.length + 1;

    await this.db.execute(
      `INSERT INTO categories (id, name_ar, name_en, icon_key, tint_hex, sort_order)
       VALUES (?, ?, ?, ?, ?, ?)`,
      [
        id,
        nameAr,
        (params.nameEn ?? nameAr).trim() || nameAr,
        (params.iconKey ?? 'tagine').trim(),
        (params.tintHex ?? '#5E2299').trim(),
        nextSort,
      ],
    );

    const refreshed = await this.listCategories();
    const created = refreshed.find((c) => c.id === id);
    if (!created) throw new Error('فشل إنشاء التصنيف');
    return created;
  }

  private mapMenuItemRow(
    r: Record<string, unknown>,
    disabledChoicesSet: ReadonlySet<string>,
  ): MenuItemView {
    const isActive = Number(r.is_active ?? 1) === 1;
    const isAvailable =
      isActive &&
      (r.ov_is_available === null || r.ov_is_available === undefined
        ? true
        : Number(r.ov_is_available) === 1);
    const basePrice = Number(r.base_price_piasters);
    const priceStatus = (r.ov_price_status as MenuItemView['priceStatus']) ?? 'none';
    const approvedOverride =
      priceStatus === 'approved' && r.ov_price !== null && r.ov_price !== undefined
        ? Number(r.ov_price)
        : null;
    const effectivePrice = approvedOverride ?? basePrice;

    const rawOptions = JSON.parse(String(r.options_json || '[]')) as unknown;
    const normalizedGroups = sanitizeOptionGroupsInput(rawOptions).map((grp) => ({
      ...grp,
      choices: grp.choices.map((ch) => ({
        ...ch,
        isAvailable: ch.isAvailable !== false && !disabledChoicesSet.has(ch.id),
      })),
    }));

    return {
      id: String(r.id),
      categoryId: String(r.category_id),
      nameAr: String(r.name_ar),
      nameEn: String(r.name_en),
      descriptionAr: String(r.description_ar),
      descriptionEn: String(r.description_en),
      ingredientsAr: String(r.ingredients_ar ?? ''),
      basePricePiasters: basePrice,
      effectivePricePiasters: effectivePrice,
      pendingPricePiasters:
        r.ov_pending_price !== null && r.ov_pending_price !== undefined
          ? Number(r.ov_pending_price)
          : null,
      priceStatus,
      isActive,
      isAvailable,
      calories: Number(r.calories ?? 0),
      prepMinutes: Number(r.prep_minutes ?? 12),
      rating: Number(r.rating ?? 4.8),
      reviewsLabel: String(r.reviews_label ?? ''),
      imageUrl: String(r.image_url ?? ''),
      forYou: Number(r.for_you ?? 0) === 1,
      branchOnlyId: r.branch_only_id ? String(r.branch_only_id) : null,
      sortOrder: Number(r.sort_order ?? 0),
      options: normalizedGroups,
    };
  }

  async listMenuForBranch(
    branchId: string,
    includeUnavailable: boolean = false,
    includeUnpublished: boolean = false,
  ): Promise<MenuItemView[]> {
    const activeClause = includeUnpublished ? '1 = 1' : 'm.is_active = 1';
    const [rows, choiceOverrides] = await Promise.all([
      this.db.queryAll<Record<string, unknown>>(
        `SELECT m.*,
                o.is_available AS ov_is_available,
                o.override_price_piasters AS ov_price,
                o.pending_price_piasters AS ov_pending_price,
                o.price_status AS ov_price_status
         FROM menu_items m
         LEFT JOIN branch_item_overrides o
           ON o.item_id = m.id AND o.branch_id = ?
         WHERE ${activeClause}
           AND (m.branch_only_id IS NULL OR m.branch_only_id = ?)
         ORDER BY m.sort_order ASC, m.for_you DESC, m.id ASC`,
        [branchId, branchId],
      ),
      this.db.queryAll<{
        item_id: string;
        choice_id: string;
        is_available: number;
      }>(
        'SELECT item_id, choice_id, is_available FROM branch_choice_overrides WHERE branch_id = ? AND is_available = 0',
        [branchId],
      ),
    ]);

    const disabledByItem = new Map<string, Set<string>>();
    for (const ov of choiceOverrides) {
      if (Number(ov.is_available) === 0) {
        let set = disabledByItem.get(ov.item_id);
        if (!set) {
          set = new Set<string>();
          disabledByItem.set(ov.item_id, set);
        }
        set.add(ov.choice_id);
      }
    }

    const mapped = rows.map((r) =>
      this.mapMenuItemRow(r, disabledByItem.get(String(r.id)) ?? new Set<string>()),
    );

    return includeUnavailable ? mapped : mapped.filter((i) => i.isAvailable);
  }

  async listAllMenuItemsForAdmin(branchIdForOverrides?: string | null): Promise<MenuItemView[]> {
    if (branchIdForOverrides && branchIdForOverrides.trim().length > 0) {
      const [rows, choiceOverrides] = await Promise.all([
        this.db.queryAll<Record<string, unknown>>(
          `SELECT m.*,
                  o.is_available AS ov_is_available,
                  o.override_price_piasters AS ov_price,
                  o.pending_price_piasters AS ov_pending_price,
                  o.price_status AS ov_price_status
           FROM menu_items m
           LEFT JOIN branch_item_overrides o
             ON o.item_id = m.id AND o.branch_id = ?
           ORDER BY m.sort_order ASC, m.id ASC`,
          [branchIdForOverrides],
        ),
        this.db.queryAll<{
          item_id: string;
          choice_id: string;
          is_available: number;
        }>(
          'SELECT item_id, choice_id, is_available FROM branch_choice_overrides WHERE branch_id = ? AND is_available = 0',
          [branchIdForOverrides],
        ),
      ]);
      const disabledByItem = new Map<string, Set<string>>();
      for (const ov of choiceOverrides) {
        if (Number(ov.is_available) === 0) {
          const set = disabledByItem.get(ov.item_id) ?? new Set<string>();
          set.add(ov.choice_id);
          disabledByItem.set(ov.item_id, set);
        }
      }
      return rows.map((r) =>
        this.mapMenuItemRow(r, disabledByItem.get(String(r.id)) ?? new Set<string>()),
      );
    }

    const rows = await this.db.queryAll<Record<string, unknown>>(
      'SELECT * FROM menu_items ORDER BY sort_order ASC, id ASC',
    );
    return rows.map((r) => this.mapMenuItemRow(r, new Set<string>()));
  }

  async getMenuItemByIdForAdmin(itemId: string): Promise<MenuItemView | null> {
    const row = await this.db.queryFirst<Record<string, unknown>>(
      'SELECT * FROM menu_items WHERE id = ?',
      [itemId],
    );
    return row ? this.mapMenuItemRow(row, new Set<string>()) : null;
  }

  async getMenusByBranchMap(
    branches: readonly BranchRecord[],
  ): Promise<Map<string, Map<string, MenuItemView>>> {
    const perBranch = await Promise.all(
      branches.map(async (b) => ({
        branchId: b.id,
        items: await this.listMenuForBranch(b.id, true, false),
      })),
    );
    const out = new Map<string, Map<string, MenuItemView>>();
    for (const { branchId, items } of perBranch) {
      const itemMap = new Map<string, MenuItemView>();
      for (const item of items) itemMap.set(item.id, item);
      out.set(branchId, itemMap);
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
    const items = await this.listMenuForBranch(params.branchId, true, true);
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
          overridePrice = candidate;
          pendingPrice = null;
          priceStatus = 'approved';
          approvedBy = params.actorId;
        } else {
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

    const refreshed = await this.listMenuForBranch(params.branchId, true, true);
    const updated = refreshed.find((i) => i.id === params.itemId);
    if (!updated) throw new Error('فشل تحديث الصنف');
    return updated;
  }

  async updateBranchChoiceAvailability(params: {
    readonly branchId: string;
    readonly itemId: string;
    readonly choiceId: string;
    readonly isAvailable: boolean;
  }): Promise<MenuItemView> {
    const items = await this.listMenuForBranch(params.branchId, true, true);
    const current = items.find((i) => i.id === params.itemId);
    if (!current) {
      throw new Error('الصنف غير موجود في هذا الفرع');
    }
    const hasChoice = current.options.some((g) =>
      g.choices.some((c) => c.id === params.choiceId),
    );
    if (!hasChoice) {
      throw new Error('الإضافة المحددة غير موجودة داخل هذا الصنف');
    }

    await this.db.execute(
      `INSERT INTO branch_choice_overrides (branch_id, item_id, choice_id, is_available, updated_at)
       VALUES (?, ?, ?, ?, ?)
       ON CONFLICT(branch_id, item_id, choice_id) DO UPDATE SET
         is_available = excluded.is_available,
         updated_at = excluded.updated_at`,
      [
        params.branchId,
        params.itemId,
        params.choiceId,
        params.isAvailable ? 1 : 0,
        Date.now(),
      ],
    );

    const refreshed = await this.listMenuForBranch(params.branchId, true, true);
    const updated = refreshed.find((i) => i.id === params.itemId);
    if (!updated) throw new Error('فشل تحديث إتاحة الإضافة');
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

    const refreshed = await this.listMenuForBranch(params.branchId, true, true);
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
    readonly id?: string;
    readonly categoryId: string;
    readonly nameAr: string;
    readonly nameEn?: string;
    readonly descriptionAr: string;
    readonly descriptionEn?: string;
    readonly ingredientsAr?: string;
    readonly basePricePiasters: number;
    readonly calories?: number;
    readonly prepMinutes?: number;
    readonly rating?: number;
    readonly reviewsLabel?: string;
    readonly imageUrl?: string;
    readonly forYou?: boolean;
    readonly branchOnlyId?: string | null;
    readonly sortOrder?: number;
    readonly isActive?: boolean;
    readonly options?: unknown;
  }): Promise<MenuItemView> {
    const nameAr = params.nameAr.trim();
    if (nameAr.length < 2) {
      throw new Error('اسم المنتج بالعربي مطلوب');
    }
    if (!Number.isFinite(params.basePricePiasters) || Math.floor(params.basePricePiasters) <= 0) {
      throw new Error('السعر الأساسي للمنتج يجب أن يكون أكبر من صفر');
    }

    const cats = await this.listCategories();
    if (!cats.some((c) => c.id === params.categoryId)) {
      throw new Error('التصنيف المحدد غير موجود');
    }

    const id = params.id?.trim() || `item_${crypto.randomUUID().slice(0, 8)}`;
    const sanitizedOptions = sanitizeOptionGroupsInput(params.options);

    await this.db.execute(
      `INSERT INTO menu_items (
         id, category_id, name_ar, name_en, description_ar, description_en,
         ingredients_ar, base_price_piasters, calories, prep_minutes, rating, reviews_label,
         image_url, for_you, branch_only_id, sort_order, options_json, is_active
       ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      [
        id,
        params.categoryId,
        nameAr,
        (params.nameEn ?? nameAr).trim() || nameAr,
        params.descriptionAr.trim(),
        (params.descriptionEn ?? params.descriptionAr).trim(),
        (params.ingredientsAr ?? '').trim(),
        Math.floor(params.basePricePiasters),
        Math.max(0, Math.floor(params.calories ?? 0)),
        Math.max(1, Math.floor(params.prepMinutes ?? 12)),
        typeof params.rating === 'number' ? Math.max(0, Math.min(5, params.rating)) : 4.8,
        (params.reviewsLabel ?? 'جديد').trim(),
        (params.imageUrl ?? '').trim(),
        params.forYou !== false ? 1 : 0,
        params.branchOnlyId && params.branchOnlyId.trim().length > 0
          ? params.branchOnlyId.trim()
          : null,
        Math.floor(params.sortOrder ?? 0),
        JSON.stringify(sanitizedOptions),
        params.isActive !== false ? 1 : 0,
      ],
    );

    const created = await this.getMenuItemByIdForAdmin(id);
    if (!created) throw new Error('فشل إنشاء المنتج');
    return created;
  }

  async updateMenuItem(params: {
    readonly itemId: string;
    readonly categoryId?: string;
    readonly nameAr?: string;
    readonly nameEn?: string;
    readonly descriptionAr?: string;
    readonly descriptionEn?: string;
    readonly ingredientsAr?: string;
    readonly basePricePiasters?: number;
    readonly calories?: number;
    readonly prepMinutes?: number;
    readonly rating?: number;
    readonly reviewsLabel?: string;
    readonly imageUrl?: string;
    readonly forYou?: boolean;
    readonly branchOnlyId?: string | null;
    readonly sortOrder?: number;
    readonly isActive?: boolean;
    readonly options?: unknown;
  }): Promise<MenuItemView> {
    const existing = await this.getMenuItemByIdForAdmin(params.itemId);
    if (!existing) {
      throw new Error('المنتج غير موجود');
    }

    const nextCategoryId = params.categoryId?.trim() || existing.categoryId;
    if (params.categoryId) {
      const cats = await this.listCategories();
      if (!cats.some((c) => c.id === nextCategoryId)) {
        throw new Error('التصنيف المحدد غير موجود');
      }
    }

    const nextNameAr = params.nameAr !== undefined ? params.nameAr.trim() : existing.nameAr;
    if (nextNameAr.length < 2) {
      throw new Error('اسم المنتج بالعربي مطلوب');
    }
    const nextBasePrice =
      params.basePricePiasters !== undefined
        ? Math.floor(params.basePricePiasters)
        : existing.basePricePiasters;
    if (nextBasePrice <= 0) {
      throw new Error('السعر الأساسي يجب أن يكون أكبر من صفر');
    }

    const nextOptions =
      params.options !== undefined
        ? sanitizeOptionGroupsInput(params.options)
        : existing.options;

    const nextBranchOnly =
      params.branchOnlyId !== undefined
        ? params.branchOnlyId && params.branchOnlyId.trim().length > 0
          ? params.branchOnlyId.trim()
          : null
        : existing.branchOnlyId;

    await this.db.execute(
      `UPDATE menu_items
       SET category_id = ?,
           name_ar = ?,
           name_en = ?,
           description_ar = ?,
           description_en = ?,
           ingredients_ar = ?,
           base_price_piasters = ?,
           calories = ?,
           prep_minutes = ?,
           rating = ?,
           reviews_label = ?,
           image_url = ?,
           for_you = ?,
           branch_only_id = ?,
           sort_order = ?,
           options_json = ?,
           is_active = ?
       WHERE id = ?`,
      [
        nextCategoryId,
        nextNameAr,
        params.nameEn !== undefined ? params.nameEn.trim() || nextNameAr : existing.nameEn,
        params.descriptionAr !== undefined
          ? params.descriptionAr.trim()
          : existing.descriptionAr,
        params.descriptionEn !== undefined
          ? params.descriptionEn.trim()
          : existing.descriptionEn,
        params.ingredientsAr !== undefined
          ? params.ingredientsAr.trim()
          : existing.ingredientsAr,
        nextBasePrice,
        params.calories !== undefined
          ? Math.max(0, Math.floor(params.calories))
          : existing.calories,
        params.prepMinutes !== undefined
          ? Math.max(1, Math.floor(params.prepMinutes))
          : existing.prepMinutes,
        params.rating !== undefined
          ? Math.max(0, Math.min(5, params.rating))
          : existing.rating,
        params.reviewsLabel !== undefined
          ? params.reviewsLabel.trim()
          : existing.reviewsLabel,
        params.imageUrl !== undefined ? params.imageUrl.trim() : existing.imageUrl,
        params.forYou !== undefined ? (params.forYou ? 1 : 0) : existing.forYou ? 1 : 0,
        nextBranchOnly,
        params.sortOrder !== undefined ? Math.floor(params.sortOrder) : existing.sortOrder,
        JSON.stringify(nextOptions),
        params.isActive !== undefined ? (params.isActive ? 1 : 0) : existing.isActive ? 1 : 0,
        params.itemId,
      ],
    );

    const updated = await this.getMenuItemByIdForAdmin(params.itemId);
    if (!updated) throw new Error('فشل تحديث المنتج');
    return updated;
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
