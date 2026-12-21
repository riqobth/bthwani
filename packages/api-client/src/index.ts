import { shipmentExpiryOperations } from "./operations/shipment-expiry";
import { bundleAssemblyOperations } from "./operations/bundle-assembly";
export { validBundleAssemblyInput } from "./operations/bundle-assembly";
import { createClientContext } from "./client-context";
import type { Session } from "./contracts";
import { purchaseLotOperations } from "./operations/purchase-lots";
import { stockLotOperations } from "./operations/stock-lots";
import { bundleAvailabilityOperations } from "./operations/bundle-availability";
import { bundleRecipeOperations } from "./operations/bundle-recipes";
export { validBundleRecipeInput, validBundlePublicationCommand } from "./operations/bundle-recipes";
export { validStockLotAdjustment } from "./operations/stock-lots";
export { validPurchaseLotInput } from "./operations/purchase-lots";
import { purchaseBatchOperations } from "./operations/purchase-batches";
export { validPurchaseBatchInput } from "./operations/purchase-batches";
import { catalogOperations } from "./operations/catalog";
import { sharedCatalogueOperations } from "./operations/shared-catalogue";
export { validSharedCatalogueOffer } from "./operations/shared-catalogue";
import { checkoutOperations } from "./operations/checkout";
import { contentOperations } from "./operations/content";
import { discoveryOperations } from "./operations/discovery";
import { favoriteOperations } from "./operations/favorites";
import { financeOperations } from "./operations/finance";
import { fleetOperations } from "./operations/fleet";
import { captainMaintenanceReminderOperations } from "./operations/captain-maintenance-reminder";
import { vehicleFuelOperations } from "./operations/vehicle-fuel";
import { vehicleInspectionOperations } from "./operations/vehicle-inspections";
import { vehicleSafetyHoldOperations } from "./operations/vehicle-safety-holds";
import { merchantCaptainSelectionOperations } from "./operations/merchant-captain-selection";
import { catalogImageOperations } from "./operations/catalog-images";
export { validCatalogBase64 } from "./operations/catalog-images";
import { gtinOperations } from "./operations/gtin";
export { normalizeGTIN } from "./operations/gtin";
import { liveLocationOperations } from "./operations/live-location";
import { logisticsOperations } from "./operations/logistics";
import { fulfillmentOperations } from "./operations/fulfillment";
import { identitySessionOperations } from "./operations/identity-sessions";
export type {AccountSession,AccountSessionPage} from "./operations/identity-sessions";
import { identityOperations } from "./operations/identity";
import { pushDeviceOperations } from "./operations/push-devices";
import { messageOperations } from "./operations/messages";
import { mobilityOperations } from "./operations/mobility";
import { ordersOperations } from "./operations/orders";
import { promotionsOperations } from "./operations/promotions";
import { marketingOperations } from "./operations/marketing";
import { storeReviewOperations } from "./operations/store-reviews";
import { storeStaffOperations } from "./operations/store-staff";
import { supportOperations } from "./operations/support";
import { storesOperations } from "./operations/stores";
import { applicationAppearanceOperations } from "./operations/application-appearance";
export type {AppearanceApp,ApplicationAppearance,ApplicationAppearanceState,PersonalAppearance,StoreDefaultsState,StoreDefaultsChange} from "./operations/application-appearance";
import { storeAppearanceOperations } from "./operations/store-appearance";
export { validStoreAppearance,defaultStoreAppearance } from "./operations/store-appearance";
export type { StoreAppearance,StoreAppearanceState,StoreAppearanceChange } from "./operations/store-appearance";
export type * from "./contracts";
export type { PushRole } from "./operations/push-devices";
export type {CustomerStoreReview,OperatorStoreReview,PublicStoreReview} from "./operations/store-reviews";
export type { OrderAudio, OrderDocument, OrderMessage, OrderMessagePage,OrderMessageNotification,OrderMessageNotifications,OrderMessageHistory,OrderMessageHistoryItem } from "./operations/messages";
export { validOrderMessageBody, validOrderDocument } from "./operations/messages";
export { ServiceError } from "./service-error";
export { parseHandoffProofInput } from "./validation/fulfillment";
export { nativeSessionFromToken } from "./validation/identity";
export { normalizeDecimalDigits, parseIntegerInput } from "./validation/integer-input";
export { validDraftText } from "./validation/primitives";
export { validStockTransferInput,validStockCountInput,validStockReceiptInput } from "./validation/stock";
export {
isValidScheduleClosureDates,
isValidServiceAreaIds,
isValidWeeklyHours,
MAX_STORE_SERVICE_AREAS
} from "./validation/stores";
export function productClient(
  apiUrl: string,
  identityUrl: string,
  mode: Session["mode"],
) {
  const context = createClientContext(apiUrl, identityUrl, mode);
  return {
    context: (s: Session) => context.contexts.get(s),
    ...storesOperations(context),
    ...storeAppearanceOperations(context),
    ...applicationAppearanceOperations(context),
    ...catalogOperations(context),
    ...purchaseBatchOperations(context),
    ...purchaseLotOperations(context),
    ...stockLotOperations(context),
    ...shipmentExpiryOperations(context),
    ...bundleAvailabilityOperations(context),
    ...bundleRecipeOperations(context),
    ...bundleAssemblyOperations(context),
    ...sharedCatalogueOperations(context),
    ...ordersOperations(context),
    ...promotionsOperations(context),
    ...marketingOperations(context),
    ...messageOperations(context),
    ...mobilityOperations(context),
    ...pushDeviceOperations(context),
    ...liveLocationOperations(context),
    ...logisticsOperations(context),
    ...gtinOperations(context),
    ...catalogImageOperations(context),
    ...supportOperations(context),
    ...storeReviewOperations(context),
    ...storeStaffOperations(context),
    ...checkoutOperations(context),
    ...contentOperations(context),
    ...discoveryOperations(context),
    ...favoriteOperations(context),
    ...financeOperations(context),
    ...fleetOperations(context),
    ...vehicleInspectionOperations(context),
    ...vehicleSafetyHoldOperations(context),
    ...merchantCaptainSelectionOperations(context),
    ...vehicleFuelOperations(context),
    ...captainMaintenanceReminderOperations(context),
    ...identityOperations(context),
    ...identitySessionOperations(context),
    ...fulfillmentOperations(context),
  };
}

export type { SupportCase, SupportMessage, SupportCaseList, SupportCasePage, SupportNote, SupportNotePage, SupportEscalation, SupportNotification, SupportNotificationPage, SupportNotificationHistoryItem, SupportNotificationHistoryPage } from "./operations/support";
export type {OperatorOrderMonitorRow,OperatorOrderMonitorPage,OperatorOrderMonitorFilters} from "./operations/orders";

export type {FavoriteStore,FavoriteStoreSummary,FavoriteStorePage} from "./operations/favorites";
export { deliveryCodePayload, scannedDeliveryCode } from './validation/delivery-code';

export { formatMoney,parseMoneyInput,moneyInputText } from "./money-display";

export { isNonNilUuid } from './validation/primitives';
export {validPurchaseOrderInput} from './validation/stock';
export {validStockShipmentInput} from './validation/stock';
export {validSupplierInput} from './validation/stock';
export {parcelQuoteExpired,parcelQuoteTimeLabel,parcelQuoteTimeInput,parcelQuoteTimeInstant} from './parcel-quote-time';
export {validRejectionInput} from './operations/catalog';
