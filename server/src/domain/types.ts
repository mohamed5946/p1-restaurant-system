export type UserRole = 'customer' | 'branch_staff' | 'courier' | 'owner';

export type OrderStatus =
  | 'pending_acceptance'
  | 'preparing'
  | 'ready'
  | 'out_for_delivery'
  | 'delivered'
  | 'cancelled'
  | 'returning_to_branch'
  | 'returned_to_branch';

export interface AuthTokenClaims {
  readonly sub: string;
  readonly role: UserRole;
  readonly phone: string;
  readonly name: string;
  readonly branchId: string | null;
  readonly exp: number;
}

export interface UserRecord {
  readonly id: string;
  readonly name: string;
  readonly phone: string;
  readonly role: UserRole;
  readonly branchId: string | null;
  readonly isOnline: boolean;
  readonly lat: number | null;
  readonly lng: number | null;
  readonly verifiedIdentity: boolean;
  readonly verifiedUntil: number;
  readonly createdAt: number;
}

export interface BranchRecord {
  readonly id: string;
  readonly nameAr: string;
  readonly nameEn: string;
  readonly addressAr: string;
  readonly lat: number;
  readonly lng: number;
  readonly deliveryRadiusKm: number;
  readonly zones: readonly string[];
  readonly isOpen: boolean;
  readonly maxActiveOrders: number;
  readonly activeOrdersCount: number;
  readonly prepBaseMinutes: number;
  readonly deliveryFeePiasters: number;
  readonly printerIp: string;
  readonly printerPort: number;
}

export interface MenuOptionChoice {
  readonly id: string;
  readonly nameAr: string;
  readonly nameEn?: string;
  readonly deltaPiasters: number;
  readonly sortOrder?: number;
  readonly isAvailable?: boolean;
}

export interface MenuOptionGroup {
  readonly id: string;
  readonly titleAr: string;
  readonly titleEn?: string;
  readonly isRadio: boolean;
  readonly isRequired: boolean;
  readonly minSelect: number;
  readonly maxSelect: number;
  readonly sortOrder: number;
  readonly badgeAr: string;
  readonly choices: readonly MenuOptionChoice[];
}

export interface MenuItemView {
  readonly id: string;
  readonly categoryId: string;
  readonly nameAr: string;
  readonly nameEn: string;
  readonly descriptionAr: string;
  readonly descriptionEn: string;
  readonly ingredientsAr: string;
  readonly basePricePiasters: number;
  readonly effectivePricePiasters: number;
  readonly pendingPricePiasters: number | null;
  readonly priceStatus: 'none' | 'pending' | 'approved' | 'rejected';
  readonly isActive: boolean;
  readonly isAvailable: boolean;
  readonly calories: number;
  readonly prepMinutes: number;
  readonly rating: number;
  readonly reviewsLabel: string;
  readonly imageUrl: string;
  readonly forYou: boolean;
  readonly branchOnlyId: string | null;
  readonly sortOrder: number;
  readonly options: readonly MenuOptionGroup[];
}

export interface CategoryView {
  readonly id: string;
  readonly nameAr: string;
  readonly nameEn: string;
  readonly iconKey: string;
  readonly tintHex: string;
  readonly sortOrder: number;
}

export interface VoucherView {
  readonly code: string;
  readonly badgeAr: string;
  readonly titleAr: string;
  readonly subtitleAr: string;
  readonly discountType: 'percent' | 'free_delivery' | 'fixed_piasters';
  readonly discountValue: number;
  readonly minSubtotalPiasters: number;
  readonly maxDiscountPiasters: number;
}

export interface RequestedOrderItem {
  readonly itemId: string;
  readonly qty: number;
  readonly selectedOptions: readonly string[];
  readonly itemNote?: string;
}

export interface PricedOrderLine {
  readonly itemId: string;
  readonly nameAr: string;
  readonly imageUrlSnapshot: string;
  readonly itemNote: string;
  readonly modsSummaryAr: string;
  readonly optionsSnapshotJson: string;
  readonly unitPricePiasters: number;
  readonly qty: number;
  readonly lineTotalPiasters: number;
}

export interface PricingBreakdown {
  readonly lines: readonly PricedOrderLine[];
  readonly subtotalPiasters: number;
  readonly discountPiasters: number;
  readonly deliveryFeePiasters: number;
  readonly totalPiasters: number;
  readonly appliedVoucherCode: string | null;
}

export interface BranchRoutingCandidate {
  readonly branch: BranchRecord;
  readonly distanceKm: number;
  readonly etaMinutes: number;
  readonly eligible: boolean;
  readonly ineligibilityReasonAr: string | null;
}

export interface BranchRoutingDecision {
  readonly selectedBranch: BranchRecord;
  readonly distanceKm: number;
  readonly etaMinutes: number;
  readonly routedAutomatically: boolean;
  readonly routingReasonAr: string;
  readonly candidates: readonly BranchRoutingCandidate[];
}
