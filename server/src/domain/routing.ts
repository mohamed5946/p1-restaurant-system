import type {
  BranchRecord,
  BranchRoutingCandidate,
  BranchRoutingDecision,
  MenuItemView,
} from './types.ts';

export class BranchRoutingError extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'BranchRoutingError';
  }
}

export function haversineDistanceKm(
  lat1: number,
  lng1: number,
  lat2: number,
  lng2: number,
): number {
  const toRad = (deg: number) => (deg * Math.PI) / 180;
  const earthRadiusKm = 6371;
  const dLat = toRad(lat2 - lat1);
  const dLng = toRad(lng2 - lng1);
  const a =
    Math.sin(dLat / 2) * Math.sin(dLat / 2) +
    Math.cos(toRad(lat1)) * Math.cos(toRad(lat2)) * Math.sin(dLng / 2) * Math.sin(dLng / 2);
  const c = 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
  return Math.round(earthRadiusKm * c * 100) / 100;
}

function normalizeArabic(text: string): string {
  return text
    .trim()
    .toLowerCase()
    .replace(/[أإآ]/g, 'ا')
    .replace(/ة/g, 'ه')
    .replace(/ى/g, 'ي')
    .replace(/\s+/g, ' ');
}

export interface RoutingInput {
  readonly branches: readonly BranchRecord[];
  readonly menusByBranchId: ReadonlyMap<string, ReadonlyMap<string, MenuItemView>>;
  readonly lat?: number | null;
  readonly lng?: number | null;
  readonly area?: string | null;
  readonly street?: string | null;
  readonly manualBranchId?: string | null;
  readonly requiredItemIds?: readonly string[];
}

/**
 * Deterministic Server-Authoritative Branch Routing Service.
 * Evaluates distance/zone, open state, active order load, and item availability.
 * Automatically falls back to the next eligible branch when the closest branch is closed/full/unavailable.
 */
export class BranchRoutingService {
  resolve(input: RoutingInput): BranchRoutingDecision {
    if (input.branches.length === 0) {
      throw new BranchRoutingError('لا توجد فروع مسجلة حاليًا في النظام');
    }

    const hasValidGps =
      typeof input.lat === 'number' &&
      typeof input.lng === 'number' &&
      Number.isFinite(input.lat) &&
      Number.isFinite(input.lng) &&
      Math.abs(input.lat) <= 90 &&
      Math.abs(input.lng) <= 180;

    const searchText = normalizeArabic(`${input.area ?? ''} ${input.street ?? ''}`);
    const requiredItems = input.requiredItemIds ?? [];

    const scored = input.branches.map((branch) => {
      let distanceKm = 3.2;
      let zoneMatched = false;

      if (hasValidGps) {
        distanceKm = haversineDistanceKm(input.lat!, input.lng!, branch.lat, branch.lng);
      } else if (searchText.length > 0) {
        for (const zone of branch.zones) {
          const nz = normalizeArabic(zone);
          if (nz.length > 0 && (searchText.includes(nz) || nz.includes(searchText))) {
            zoneMatched = true;
            distanceKm = 2.1;
            break;
          }
        }
        if (!zoneMatched) {
          distanceKm = 6.5;
        }
      }

      const loadPenaltyMinutes = Math.floor(branch.activeOrdersCount / 5) * 3;
      const travelMinutes = Math.max(6, Math.ceil(distanceKm * 2.8));
      const etaMinutes = branch.prepBaseMinutes + travelMinutes + loadPenaltyMinutes;

      let ineligibilityReasonAr: string | null = null;

      if (!branch.isOpen) {
        ineligibilityReasonAr = 'الفرع مغلق حاليًا';
      } else if (branch.activeOrdersCount >= branch.maxActiveOrders) {
        ineligibilityReasonAr = `الفرع وصل للحد الأقصى للطلبات النشطة (${branch.activeOrdersCount}/${branch.maxActiveOrders})`;
      } else if (hasValidGps && distanceKm > branch.deliveryRadiusKm) {
        ineligibilityReasonAr = `الموقع خارج نطاق توصيل الفرع (${distanceKm} كم > ${branch.deliveryRadiusKm} كم)`;
      } else if (!hasValidGps && searchText.length > 0 && !zoneMatched) {
        // Check if ANY branch matched the text zone; if another branch matched, mark non-matching as secondary, still eligible within city fallback unless all items checked
      }

      if (!ineligibilityReasonAr && requiredItems.length > 0) {
        const branchMenu = input.menusByBranchId.get(branch.id);
        for (const itemId of requiredItems) {
          const item = branchMenu?.get(itemId);
          if (!item || !item.isAvailable) {
            ineligibilityReasonAr = item
              ? `الصنف «${item.nameAr}» غير متاح حاليًا في هذا الفرع`
              : 'أحد الأصناف المطلوبة خاص بفرع آخر';
            break;
          }
        }
      }

      return {
        branch,
        distanceKm,
        etaMinutes,
        zoneMatched,
        eligible: ineligibilityReasonAr === null,
        ineligibilityReasonAr,
      };
    });

    // Sort closest first (or zone-matched first when GPS is not provided)
    scored.sort((a, b) => {
      if (!hasValidGps && a.zoneMatched !== b.zoneMatched) {
        return a.zoneMatched ? -1 : 1;
      }
      if (a.distanceKm !== b.distanceKm) {
        return a.distanceKm - b.distanceKm;
      }
      return a.etaMinutes - b.etaMinutes;
    });

    const candidates: BranchRoutingCandidate[] = scored.map((s) => ({
      branch: s.branch,
      distanceKm: s.distanceKm,
      etaMinutes: s.etaMinutes,
      eligible: s.eligible,
      ineligibilityReasonAr: s.ineligibilityReasonAr,
    }));

    // Case 1: Manual branch chosen by customer
    if (input.manualBranchId && input.manualBranchId.trim().length > 0) {
      const chosen = candidates.find((c) => c.branch.id === input.manualBranchId);
      if (!chosen) {
        throw new BranchRoutingError('الفرع المختار يدويًا غير موجود');
      }
      if (!chosen.eligible) {
        throw new BranchRoutingError(
          `لا يمكن الطلب من «${chosen.branch.nameAr}»: ${chosen.ineligibilityReasonAr}`,
        );
      }
      return {
        selectedBranch: chosen.branch,
        distanceKm: chosen.distanceKm,
        etaMinutes: chosen.etaMinutes,
        routedAutomatically: false,
        routingReasonAr: `اختيار يدوي من العميل لفرع «${chosen.branch.nameAr}»`,
        candidates,
      };
    }

    // Case 2: Automatic deterministic server routing
    const closest = scored[0];
    const firstEligible = scored.find((s) => s.eligible);

    if (!firstEligible) {
      const reasons = candidates
        .map((c) => `${c.branch.nameAr}: ${c.ineligibilityReasonAr ?? 'غير متاح'}`)
        .join(' | ');
      throw new BranchRoutingError(`لا يوجد فرع متاح لتنفيذ الطلب حاليًا (${reasons})`);
    }

    let routingReasonAr: string;
    if (firstEligible.branch.id === closest.branch.id) {
      if (hasValidGps) {
        routingReasonAr = `أقرب فرع مؤهل لإحداثيات العميل (${firstEligible.distanceKm} كم)`;
      } else if (firstEligible.zoneMatched) {
        routingReasonAr = `تطابق منطقة التوصيل مع نطاق «${firstEligible.branch.nameAr}»`;
      } else {
        routingReasonAr = `التوجيه الافتراضي لأقرب فرع متاح «${firstEligible.branch.nameAr}»`;
      }
    } else {
      routingReasonAr = `تم التحويل التلقائي إلى «${firstEligible.branch.nameAr}» لأن الفرع الأقرب «${closest.branch.nameAr}» غير مؤهل (${closest.ineligibilityReasonAr})`;
    }

    return {
      selectedBranch: firstEligible.branch,
      distanceKm: firstEligible.distanceKm,
      etaMinutes: firstEligible.etaMinutes,
      routedAutomatically: true,
      routingReasonAr,
      candidates,
    };
  }
}
