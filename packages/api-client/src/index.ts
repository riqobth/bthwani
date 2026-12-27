import {shoppingGroupOperations} from './operations/shopping-groups';
export type {ShoppingGroupHubItem,ShoppingGroupReadyRequest,ShoppingGroupCandidate,ShoppingGroup,ShoppingGroupItem,ShoppingGroupDelivery,ShoppingGroupDeliveryDetails,ShoppingLegacyGroup,
 CreateShoppingGroupInput,ShoppingGroupActionInput,ShoppingGroupItemActionInput,ShoppingGroupCustodyInput,ShoppingGroupConfirmInput,
 ShoppingLegacyResolveInput,ShoppingGroupMutation,ShoppingGroupConfirmation} from './operations/shopping-groups';
import {shoppingOperations} from "./operations/shopping";
export type {ShoppingRequest,ShoppingQuote,CreateShoppingRequestInput,IssueShoppingQuoteInput,AcceptShoppingQuoteInput,ShoppingRequestMutation,
 ShoppingPurchaseRecord,ShoppingPurchaseIntentInput,ShoppingPurchaseOutcomeInput,ShoppingDestinationInput,ShoppingDestination,AttachShoppingDestinationInput,
 ShoppingHubRequest,ShoppingHubReceiptInput,ShoppingSite,ShoppingSiteCreate,ShoppingSiteUpdate} from "./operations/shopping";
import {measuredStockOperations} from './operations/measured-stock';
import {measuredPurchaseOperations} from './operations/measured-purchases';
export {validMeasuredPurchaseCommand,parseMeasuredPurchasePage,parseMeasuredPurchaseResponse} from './operations/measured-purchases';
export type {MeasuredPurchaseCommand,MeasuredPurchasePage,MeasuredPurchaseResponse,MeasuredPurchaseView} from './operations/measured-purchases';
export {validMeasuredStockCommand,parseMeasuredStockView,parseMeasuredStockResponse} from './operations/measured-stock';
export type {MeasuredStockCommand,MeasuredStockCommandResponse,MeasuredStockView} from './operations/measured-stock';
export {measuredPriceMinor} from './measurement-price';
export {measurementBase,measurementInput,type MeasureUnit} from './measurement-input';
export {
 measurementUnit,validMeasurementKind,validOfferRevision,validBaseAmount,reviewedMeasurement,
 type MeasurementKind,type MeasuredBaseUnit,type MeasuredQuantity,type VariableOffer,type OwnerVariableOffer,
 type CreateVariableOfferInput,type UpdateVariableOfferInput,
} from './measured-quantity';
export {validVariableOfferInput} from './operations/variable-offers';
import {variableOfferOperations} from './operations/variable-offers';
export {validStockLotCountInput} from './validation/stock-lot-count';
import { inventoryOperations } from "./operations/inventory";
export { validBundleAssemblyInput } from "./validation/inventory-bundles";
export { validPurchaseBatchInput, validPurchaseLotInput } from "./validation/inventory-purchases";
export { validStockLotAdjustment } from "./validation/inventory-lots";
import { createClientContext } from "./client-context";
import type { Session } from "./contracts";
import { bundleRecipeOperations } from "./operations/bundle-recipes";
export { validBundleRecipeInput, validBundlePublicationCommand } from "./operations/bundle-recipes";
import { catalogOperations } from "./operations/catalog";
import {categoryIconOperations} from "./operations/category-icons";
import { discoveryCategoryOperations } from "./operations/discovery-categories";
import { productCategoryOperations } from "./operations/product-categories";
import { sharedCatalogueOperations } from "./operations/shared-catalogue";
export { validSharedCatalogueOffer } from "./operations/shared-catalogue";
import { checkoutOperations } from "./operations/checkout";
import { contentOperations } from "./operations/content";
import { discoveryOperations } from "./operations/discovery";
import { favoriteOperations } from "./operations/favorites";
import {offerFavoriteOperations} from './operations/offer-favorites';
export type {FavoriteOffer,FavoriteOfferSummary,FavoriteOfferPage} from './operations/offer-favorites';
import { financeOperations } from "./operations/finance";
import { partialInspectedWalletRefundOperations } from "./operations/partial-inspected-wallet-refund";
import { inspectedWalletRefundOperations } from "./operations/inspected-wallet-refund";
import { captainPayoutOperations } from "./operations/captain-payouts";
import { captainEarningsOperations } from "./operations/captain-earnings";
export type {CaptainPayPolicy,CaptainPayPolicyInput,CaptainPendingEarning,CaptainEarningReceipt,OperatorCaptainEarningReceipt,CaptainEarnings,CaptainLegacyPayCandidate,CaptainLegacyPayInput,CaptainLegacyPayResolution} from "./operations/captain-earnings";
import { fleetComplianceOperations, fleetOperations } from "./operations/fleet";
import { vehicleRegistryOperations } from "./operations/vehicle-registry";
export type {RegisteredVehicle,VehicleRegistrySelection,CaptainVehicleRegistryPage,OperatorVehicleRegistryPage,VehicleIdentityAuthority,RegisterVehicleInput,UpdateRegisteredVehicleInput,SelectRegisteredVehicleInput,ReviewRegisteredVehicleInput} from "./operations/vehicle-registry";
import { vehicleAssignmentOperations } from "./operations/vehicle-assignment";
export type {VehicleAssignmentContext,VehicleAssignmentActivation,ActivateVehicleAssignmentInput,AssignmentDocumentType,AssignmentDocument,AssignmentDocumentPage,SubmitAssignmentDocumentInput,ReviewAssignmentDocumentInput,RegisteredVehicleHold,RegisteredVehicleHoldPage,PlaceRegisteredVehicleHoldInput,ReleaseRegisteredVehicleHoldInput,ReconcileLegacyVehicleHoldInput,LegacyVehicleHoldBinding,VehicleServicePolicyService,VehicleAssignmentDocumentRule,VehicleServicePolicyRules,VehicleServicePolicy,PublishVehicleServicePolicyInput} from "./operations/vehicle-assignment";
import { merchantCaptainSelectionOperations } from "./operations/merchant-captain-selection";
import { catalogImageOperations } from "./operations/catalog-images";
export { validCatalogBase64 } from "./operations/catalog-images";
import { gtinOperations } from "./operations/gtin";
export { normalizeGTIN } from "./operations/gtin";
import { deliveryArrivalOperations } from "./operations/delivery-arrival";
export type {DeliveryArrival,DeliveryArrivalActor} from "./operations/delivery-arrival";
import { liveLocationOperations } from "./operations/live-location";
import { logisticsOperations } from "./operations/logistics";
import { parcelPolicyOperations } from "./operations/parcel-policy";
export type {ParcelPolicy,PublishParcelPolicyInput,ParcelReturnReason} from "./operations/parcel-policy";
export {parcelReturnAllowed} from "./operations/parcel-policy";
import { fulfillmentOperations } from "./operations/fulfillment";
import { accountRecoveryOperations } from "./operations/account-recovery";
export type { RecoveryFlow, RecoverySettings } from "./operations/account-recovery";
import {orderQualificationOperations} from "./operations/order-qualification";
export type {OrderQualification} from "./operations/order-qualification";
import { identityOperations, identitySessionOperations } from "./operations/identity";
export type { AccountSession, AccountSessionPage } from "./operations/identity";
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
import { storeMediaOperations } from "./operations/store-media";
export type {StoreMediaState,StoreMediaRevision,StoreMediaChange,PublicStoreMedia,StoreMediaKind} from "./operations/store-media";
export { validStoreAppearance,defaultStoreAppearance } from "./operations/store-appearance";
export type { StoreAppearance,StoreAppearanceState,StoreAppearanceChange } from "./operations/store-appearance";
export type * from "./contracts";
export {isStoreDiscoveryPoint,validStoreDiscoveryLocationInput} from "./validation/store-discovery-location";
export type { PushRole } from "./operations/push-devices";
export type {CustomerStoreReview,OperatorStoreReview,PublicStoreReview} from "./operations/store-reviews";
export type { OrderAudio, OrderDocument, OrderMessage, OrderMessagePage,OrderMessageNotification,OrderMessageNotifications,OrderMessageHistory,OrderMessageHistoryItem } from "./operations/messages";
export { validOrderMessageBody, validOrderDocument } from "./operations/messages";
export { ServiceError } from "./service-error";
export {rememberRecoveryFlow,consumeRecoveryFlow} from "./recovery-binding";
export { parseHandoffProofInput } from "./validation/fulfillment";
export { nativeSessionFromToken } from "./validation/identity";
export { normalizeDecimalDigits, parseIntegerInput, trimTrailingZeros } from "./validation/integer-input";
export { validDraftText } from "./validation/primitives";
export {validCustomerOrderSearch} from "./validation/customer-order-search";
export { validStockTransferInput,validStockCountInput,validStockReceiptInput,validCountReason } from "./validation/stock";
export {
isValidScheduleClosureDates,
isValidServiceAreaIds,
isValidWeeklyHours,
validStoreAvailabilityInput,matchesStoreAvailabilityInput,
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
    ...storeMediaOperations(context),
    ...applicationAppearanceOperations(context),
    ...catalogOperations(context),
    ...inventoryOperations(context),
    ...bundleRecipeOperations(context),
    ...sharedCatalogueOperations(context),
    ...categoryIconOperations(context),
    ...productCategoryOperations(context),
    ...discoveryCategoryOperations(context),
    ...ordersOperations(context),
    ...promotionsOperations(context),
    ...marketingOperations(context),
    ...messageOperations(context),
    ...mobilityOperations(context),
    ...pushDeviceOperations(context),
    ...liveLocationOperations(context),
    ...deliveryArrivalOperations(context),
    ...logisticsOperations(context),
    ...parcelPolicyOperations(context),
    ...shoppingOperations(context),
    ...shoppingGroupOperations(context),
    ...gtinOperations(context),
    ...catalogImageOperations(context),
    ...supportOperations(context),
    ...storeReviewOperations(context),
    ...storeStaffOperations(context),
    ...checkoutOperations(context),
    ...variableOfferOperations(context),
    ...measuredStockOperations(context),
    ...measuredPurchaseOperations(context),
    ...contentOperations(context),
    ...discoveryOperations(context),
    ...favoriteOperations(context),
    ...offerFavoriteOperations(context),
    ...financeOperations(context),
    ...captainEarningsOperations(context),
    ...captainPayoutOperations(context),
    ...inspectedWalletRefundOperations(context),
    ...partialInspectedWalletRefundOperations(context),
    ...fleetOperations(context),
    ...vehicleRegistryOperations(context),
    ...vehicleAssignmentOperations(context),
    ...fleetComplianceOperations(context),
    ...merchantCaptainSelectionOperations(context),
    ...identityOperations(context),
    ...orderQualificationOperations(context),
    ...accountRecoveryOperations(context),
    ...identitySessionOperations(context),
    ...fulfillmentOperations(context),
  };
}

export type { SupportCase, SupportMessage, SupportCaseList, SupportCasePage, SupportNote, SupportNotePage, SupportEscalation, SupportNotification, SupportNotificationPage, SupportNotificationHistoryItem, SupportNotificationHistoryPage } from "./operations/support";
export type {OperatorOrderMonitorRow,OperatorOrderMonitorPage,OperatorOrderMonitorFilters} from "./operations/orders";

export type {FavoriteStore,FavoriteStoreSummary,FavoriteStorePage} from "./operations/favorites";
export { deliveryCodePayload, scannedDeliveryCode } from './validation/delivery-code';

export { formatMoney,formatComparisonPrice,parseMoneyInput,moneyInputText } from "./money-display";

export { isNonNilUuid } from './validation/primitives';
export {validPurchaseOrderInput} from './validation/stock';
export {validStockShipmentInput} from './validation/stock';
export {validSupplierInput} from './validation/stock';
export {parcelQuoteExpired,parcelQuoteTimeLabel,parcelQuoteTimeInput,parcelQuoteTimeInstant} from './parcel-quote-time';
export {formatParcelWeight,parseParcelWeightInput} from './parcel-measurement';
export {parseCoordinatePairInput} from './coordinate-input';
export {validRejectionInput} from './validation/inventory-purchases';

export type { SyntheticCaptainPayoutReceipt } from "./operations/captain-payouts";

export type { InspectedWalletRefundPreview, InspectedWalletRefundReceipt, InspectedWalletRefundInput, InspectedWalletRefundReadback, InspectedWalletRefund } from "./operations/inspected-wallet-refund";

export type { PartialInspectedWalletRefundPreview, PartialInspectedWalletRefundReceipt, PartialInspectedWalletRefundInput, PartialInspectedWalletRefundReadback, PartialInspectedWalletRefund } from "./operations/partial-inspected-wallet-refund";

export {storeSections,sameStoreAppearance,moveStoreSection,defaultStoreSections,type StoreSection} from './store-appearance-value';

export {canonicalGtin} from "./validation/gtin";
export type {ShoppingFinanceEvidence,ShoppingFinanceEvidencePage} from './validation/shopping-finance';
export {productCategoryIcons,isProductCategoryIcon,isBuiltinProductCategoryIcon,categoryIconDigest,productCategoryTree,categoryIsWithin} from './product-category-tree';
export {discoveryCategoryIcons,discoveryVerticalIcons,isDiscoveryCategoryIcon,isBuiltinDiscoveryCategoryIcon} from './discovery-category-icons';
export type {ProductCategoryIcon,PublicProductCategory} from './contracts';

export type {DiscoveryCategory,DiscoveryCategoryCreate,DiscoveryCategoryUpdate,DiscoveryDestination,StoreCategoryAssignment} from './contracts';
export type {ProductCategoryRequest,ProductCategoryRequestCreate,ProductCategoryRequestDecision} from './contracts';

export type {BuiltinProductCategoryIcon,BuiltinDiscoveryCategoryIcon,CategoryIconAsset,CategoryIconUpload} from './contracts';

export {storeFulfillment,availableHandover} from './store-fulfillment';

export {deliveryStudyRequest,type DeliveryStudyPlan,type DeliveryStudySubscription} from "./delivery-study";

export type ProductClient = ReturnType<typeof productClient>;
