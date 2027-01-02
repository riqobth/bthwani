import {publicDiscountOperations} from './domains/promotions/public-discount';
export type {PublicDiscount,PublicDiscountQuote} from './domains/promotions/public-discount';
import {staffInvitationOperations} from './domains/identity/staff-invitations';
import {systemObservabilityOperations} from './domains/platform/system-observability';
export type {SystemWindow,SystemReport,SystemRow,SystemInterval,SystemRoute} from './domains/platform/system-observability';
export type {StaffRole,StaffInvitation,StaffPolicy,StaffWorkspace,StaffInviteInput,StaffRevokeInput,StaffClaimInput,StaffClaimPreview,StaffInviteResult,StaffPolicyInput} from './domains/identity/staff-invitations';
import {lotExpiryOperations} from './domains/inventory/lot-expiry';
export type {LotExpiryPreference,LotExpiryAlert,LotExpiryAlertPage} from './domains/inventory/lot-expiry';
import {deliveryTrackingOperations} from './domains/commerce/delivery-tracking';
export type {DeliveryTrackingState,ChangeDeliveryTracking,PublicDeliveryTracking} from './domains/commerce/delivery-tracking';
import {storeCustodyReturnOperations} from './domains/commerce/store-custody-return';
export type {StoreCustodyReturn,StoreCustodyReturnReceipt,StoreCustodyReturnCommand} from './domains/commerce/store-custody-return';
import {orderSafetyOperations} from './domains/commerce/order-safety';
export type {ParticipantOrderSafety,OperatorOrderSafety,OrderSafetyReceipt,OrderSafetyCommandInput,OrderSafetyEscalation,OrderSafetyQueue,OrderSafetyResolutionInput} from './domains/commerce/order-safety';
import {storeSuspensionOperations} from './domains/merchants/store-suspension';
import {storeOwnershipTransferOperations} from './domains/merchants/store-ownership-transfer';
export {validStoreOwnershipTransferInput,type StoreOwnershipTransferStatus,type StoreOwnershipTransferInput,type StoreOwnershipTransferReceipt} from './domains/merchants/store-ownership-transfer';
export {validSetStoreSuspensionInput,type StoreSuspension,type SetStoreSuspensionInput} from './domains/merchants/store-suspension';
import {preparationEstimateOperations} from './domains/merchants/preparation-estimate';
export {validSaveStorePreparationEstimate,type StorePreparationEstimate,type OrderStorePreparationEstimate,type SaveStorePreparationEstimateInput} from './domains/merchants/preparation-estimate';
import {businessContactOperations} from './domains/merchants/business-contact';
export {validSaveStoreBusinessContact,type StoreBusinessContact,type PublicStoreBusinessContact,type SaveStoreBusinessContactInput} from './domains/merchants/business-contact';
import {platformOfferOperations} from './domains/finance/platform-offer';
export type {PlatformOfferInput,PlatformOfferState,PlatformOfferVersion} from './domains/finance/platform-offer';
import {syntheticDeliveryFundingOperations} from './domains/finance/synthetic-delivery-funding';
export type {SyntheticDeliveryFundingState,SyntheticDeliveryFundingUpdate} from './domains/finance/synthetic-delivery-funding';
import {deliveryFundingOperations} from './domains/finance/delivery-funding';
export type {DeliveryFundingVersion,DeliveryFundingState,ProposeDeliveryFundingInput} from './domains/finance/delivery-funding';
export type {PublicDeliveryBaseFee} from "./domains/geography/geofences";
export {validSaveStoreDeliveryThresholdsInput,validPublishDeliveryThresholdPolicyInput} from "./domains/merchants/delivery-thresholds";
import {deliveryThresholdOperations} from "./domains/merchants/delivery-thresholds";
export type {DeliveryThresholdReview,PublicStoreDeliveryThresholds,DeliveryThresholdPolicy,PublishDeliveryThresholdPolicyInput,StoreDeliveryThresholds,SaveStoreDeliveryThresholdsInput} from "./domains/merchants/delivery-thresholds";
import {orderItemRemovalOperations} from "./domains/commerce/order-item-removal";
export type {OrderItemRemoval,ProposeOrderItemRemovalInput,DecideOrderItemRemovalInput} from "./domains/commerce/order-item-removal";
import {orderDeliveryRescheduleOperations} from "./domains/commerce/order-delivery-reschedule";
export type {OrderDeliveryReschedule,ProposeOrderDeliveryRescheduleInput,CoordinateOrderDeliveryRescheduleInput,DecideOrderDeliveryRescheduleInput} from "./domains/commerce/order-delivery-reschedule";
import {giftCreditOperations} from "./domains/finance/gift-credits";
export type {GiftCredit,GiftCreditPage,GiftCreditEvent,GiftCreditState,IssueGiftCreditInput,VerifyGiftCreditRecipientInput,RedeemGiftCreditInput,CancelGiftCreditInput} from "./domains/finance/gift-credits";
import {loyaltyReviewOperations} from "./domains/promotions/loyalty-reviews";
import {syntheticPrizeWheelOperations} from './domains/promotions/synthetic-prize-wheel';
import {loyaltyProgramOperations} from "./domains/promotions/loyalty-program";
export type {LoyaltyProgram,LoyaltyProgramUpdate} from "./domains/promotions/loyalty-program";
import {loyaltyOperations} from "./domains/promotions/loyalty";
export type {LoyaltyProgramScope,FundingParty,LoyaltyAccount,LoyaltyAccountPage,CampaignBudgetPool,CampaignBudgetReservation,CampaignBudgetResult,ReserveCampaignBudgetInput,ReleaseCampaignBudgetInput} from "./domains/promotions/loyalty";
import {externalDeliveryOperations} from "./domains/fulfillment/external-delivery";
export type {ExternalDelivery,QuoteExternalDeliveryInput,ConfirmExternalDeliveryInput,CancelExternalDeliveryInput} from "./domains/fulfillment/external-delivery";
import {storeSupportHistoryOperations} from './domains/identity/store-support-history';
export type {StoreSupportRead,StoreSupportHistory,StoreSupportRequestReceipt} from './domains/identity/store-support-history';
import {storeSupportOperations} from './domains/identity/store-support';
export {StoreSupportRequestError} from './domains/identity/store-support';
export type {StoreSupportGrant,StoreSupportAccessPage,StoreSupportProjection,GrantStoreSupportInput,RevokeStoreSupportInput} from './domains/identity/store-support';
import {supportTempAccessOperations} from "./domains/identity/support-temp-access";
export type {SupportTempAccessScopeKind,SupportTempAccessGrant,GrantSupportTempAccessInput,RevokeSupportTempAccessInput} from "./domains/identity/support-temp-access";
import {orderCancellationOperations} from "./domains/commerce/order-cancellation";
export type {CancellationPolicy,PublishCancellationPolicyInput,OrderCancellationPreview} from "./domains/commerce/order-cancellation";
import {orderAttentionOperations} from "./domains/commerce/order-attention";
export type {OrderAttentionStatus,OrderAttentionPolicy,PublishOrderAttentionPolicyInput,OrderAttentionNotification,OrderAttentionNotificationPage,OrderAttentionEscalation,OrderAttentionEscalationPage,OrderAttentionResolutionInput} from "./domains/commerce/order-attention";
export type {ReorderLocation,ReorderLocations,ReorderThresholdState,SetReorderThresholdInput,ReorderAlert,ReorderAlertPage} from './domains/inventory/reorder-alerts';
export type {AccountingPeriod,LockAccountingPeriodInput,PeriodAdjustment,PostPeriodAdjustmentInput} from './domains/finance/accounting-periods';
export {validLockAccountingPeriodInput,validPostPeriodAdjustmentInput} from './domains/finance/accounting-periods';
export type {StockShipmentDiscrepancy,StockShipmentDiscrepancyKind,StockShipmentDiscrepancyStatus,ReportStockShipmentDiscrepancyInput,ReviewStockShipmentDiscrepancyInput} from './domains/inventory/shipment-discrepancies';
export {validReportShipmentDiscrepancyInput,validReviewShipmentDiscrepancyInput} from './domains/inventory/shipment-discrepancies';
export {type CatalogOfferIdentity,parseCatalogOfferIdentity,sameCatalogOfferIdentity} from './domains/catalog/offer-identity';
export type {OwnerBarcodeLabel} from './domains/catalog/gtin';
import {offerPreparationNoteOperations} from './domains/catalog/offer-preparation-note';
export {validSaveOfferPreparationNoteInput,validPreparationNoteText,type OfferPreparationNote,type OfferPreparationNoteReceipt,type SaveOfferPreparationNoteInput,type PreparationNote} from './domains/catalog/offer-preparation-note';
import {offerAllergenOperations} from './domains/catalog/offer-allergens';
import {offerComplementOperations} from './domains/catalog/offer-complements';
export {validAllergenDeclaration,validAllergenVersion,validSaveOfferAllergensInput,type AllergenDeclaration,type OfferAllergenReceipt,type OfferAllergenState,type SaveOfferAllergensInput,type PublicOfferAllergenDetail} from './domains/catalog/offer-allergens';
import {productReportOperations} from './domains/catalog/product-reports';
export type {ProductReportSnapshot,ProductReportDecision,ProductReportReview,ProductReportEntry,ProductReportPage} from './domains/catalog/product-report-contract';
import {shoppingGroupOperations} from './domains/shopping/shopping-groups';
export type {ShoppingGroupHubItem,ShoppingGroupReadyRequest,ShoppingGroupCandidate,ShoppingGroup,ShoppingGroupItem,ShoppingGroupDelivery,ShoppingGroupDeliveryDetails,
 CreateShoppingGroupInput,ShoppingGroupActionInput,ShoppingGroupItemActionInput,ShoppingGroupCustodyInput,ShoppingGroupConfirmInput,
 ShoppingGroupMutation,ShoppingGroupConfirmation} from './domains/shopping/shopping-groups';
import {shoppingOperations} from "./domains/shopping/shopping";
export type {ShoppingRequest,ShoppingQuote,CreateShoppingRequestInput,IssueShoppingQuoteInput,AcceptShoppingQuoteInput,ShoppingRequestMutation,
 ShoppingPurchaseRecord,ShoppingPurchaseIntentInput,ShoppingPurchaseOutcomeInput,ShoppingDestinationInput,ShoppingDestination,AttachShoppingDestinationInput,
 ShoppingHubRequest,ShoppingHubReceiptInput,ShoppingSite,ShoppingSiteCreate,ShoppingSiteUpdate} from "./domains/shopping/shopping";
import {measuredStockOperations} from './domains/inventory/measured-stock';
import {measuredPurchaseOperations} from './domains/inventory/measured-purchases';
export {validMeasuredPurchaseCommand,parseMeasuredPurchasePage,parseMeasuredPurchaseResponse} from './domains/inventory/measured-purchases';
export type {MeasuredPurchaseCommand,MeasuredPurchasePage,MeasuredPurchaseResponse,MeasuredPurchaseView} from './domains/inventory/measured-purchases';
export {validMeasuredStockCommand,parseMeasuredStockView,parseMeasuredStockResponse} from './domains/inventory/measured-stock';
export type {MeasuredStockCommand,MeasuredStockCommandResponse,MeasuredStockView} from './domains/inventory/measured-stock';
export {measuredPriceMinor} from './domains/catalog/measurement-price';
export {measurementBase,measurementInput,type MeasureUnit} from './domains/catalog/measurement-input';
export {
 measurementUnit,validMeasurementKind,validOfferRevision,validBaseAmount,reviewedMeasurement,
 type MeasurementKind,type MeasuredBaseUnit,type MeasuredQuantity,type VariableOffer,type OwnerVariableOffer,
 type CreateVariableOfferInput,type UpdateVariableOfferInput,
} from './domains/catalog/measured-quantity';
export {validVariableOfferInput} from './domains/catalog/variable-offers';
import {variableOfferOperations} from './domains/catalog/variable-offers';
export {validStockLotCountInput} from './domains/inventory/stock-lot-count-validation';
import { inventoryOperations } from "./domains/inventory/inventory";
export { validBundleAssemblyInput } from "./domains/inventory/inventory-bundles-validation";
export { validPurchaseBatchInput, validPurchaseLotInput, validPurchaseCancellationInput } from "./domains/inventory/inventory-purchases-validation";
export { validStockLotAdjustment } from "./domains/inventory/inventory-lots-validation";
export { validUnsafeLotStop } from "./domains/inventory/inventory-lots-validation";
import { createClientContext } from "./client-context";
import type {Session} from './domains/identity/contracts';
import { bundleRecipeOperations } from "./domains/catalog/bundle-recipes";
export { validBundleRecipeInput, validBundlePublicationCommand } from "./domains/catalog/bundle-recipes";
import { catalogOperations } from "./domains/catalog/catalog";
import {categoryIconOperations} from "./domains/content/category-icons";
import { discoveryCategoryOperations } from "./domains/merchants/discovery-categories";
import { productCategoryOperations } from "./domains/catalog/product-categories";
import { catalogueOperations } from "./domains/catalog/catalogue-operations";
export { validCatalogueOffer } from "./domains/catalog/catalogue-operations";
import { checkoutOperations } from "./domains/commerce/checkout";
import { deliveryStudyOperations } from './domains/promotions/synthetic-delivery';
import { contentOperations } from "./domains/content/content";
import {storePageOperations} from "./domains/content/store-pages";
import {basketComparisonOperations} from './domains/commerce/basket-comparison';
import { discoveryOperations } from "./domains/discovery/discovery";
export type {DiscoveryOffer} from "./domains/discovery/discovery";
import { reservationOperations } from './domains/reservations/reservations';
export type * from './domains/reservations/contracts';
export type { ReservationOfferFilters, ReservationAvailabilityQuery } from './domains/reservations/reservations';
import { classifiedOperations } from './domains/classifieds/classifieds';
export type * from './domains/classifieds/contracts';
export type { ClassifiedListingFilters } from './domains/classifieds/classifieds';
import { workforceOperations } from './domains/workforce/workforce';
export type * from './domains/workforce/contracts';
export type { WorkforceEmployeeFilters } from './domains/workforce/workforce';
import { accountingOperations } from './domains/accounting/accounting';
export type * from './domains/accounting/contracts';
export type { AccountingQuery } from './domains/accounting/accounting';
import { favoriteOperations } from "./domains/discovery/favorites";
import {savedShoppingListOperations} from './domains/discovery/shopping-lists';
export type {ShoppingListItem,SavedShoppingList,ShoppingLists} from './domains/discovery/shopping-lists';
import {offerFavoriteOperations} from './domains/discovery/offer-favorites';
export type {FavoriteOffer,FavoriteOfferSummary,FavoriteOfferPage} from './domains/discovery/offer-favorites';
import { financeOperations } from "./domains/finance/finance";
import { partialInspectedWalletRefundOperations } from "./domains/finance/partial-inspected-wallet-refund";
import { inspectedWalletRefundOperations } from "./domains/finance/inspected-wallet-refund";
import { captainPayoutOperations } from "./domains/finance/captain-payouts";
import { captainEarningsOperations } from "./domains/finance/captain-earnings";
export type {CaptainPayPolicy,CaptainPayPolicyInput,CaptainPendingEarning,CaptainEarningReceipt,OperatorCaptainEarningReceipt,CaptainEarnings} from "./domains/finance/captain-earnings";
import { fleetComplianceOperations } from "./domains/fulfillment/fleet";
import { vehicleRegistryOperations } from "./domains/fulfillment/vehicle-registry";
export type {RegisteredVehicle,VehicleRegistrySelection,CaptainVehicleRegistryPage,OperatorVehicleRegistryPage,VehicleIdentityAuthority,RegisterVehicleInput,UpdateRegisteredVehicleInput,SelectRegisteredVehicleInput,ReviewRegisteredVehicleInput} from "./domains/fulfillment/vehicle-registry";
import { vehicleAssignmentOperations } from "./domains/fulfillment/vehicle-assignment";
export type {VehicleAssignmentContext,VehicleAssignmentActivation,ActivateVehicleAssignmentInput,AssignmentDocumentType,AssignmentDocument,AssignmentDocumentPage,SubmitAssignmentDocumentInput,ReviewAssignmentDocumentInput,RegisteredVehicleHold,RegisteredVehicleHoldPage,PlaceRegisteredVehicleHoldInput,ReleaseRegisteredVehicleHoldInput,VehicleServicePolicyService,VehicleAssignmentDocumentRule,VehicleServicePolicyRules,VehicleServicePolicy,PublishVehicleServicePolicyInput} from "./domains/fulfillment/vehicle-assignment";
import { merchantCaptainSelectionOperations } from "./domains/fulfillment/merchant-captain-selection";
import { catalogImageOperations } from "./domains/catalog/catalog-images";
export { validCatalogBase64 } from "./domains/catalog/catalog-images";
import { gtinOperations } from "./domains/catalog/gtin";
export { normalizeGTIN } from "./domains/catalog/gtin";
import { deliveryArrivalOperations } from "./domains/fulfillment/delivery-arrival";
export type {DeliveryArrival,DeliveryArrivalActor} from "./domains/fulfillment/delivery-arrival";
import { liveLocationOperations } from "./domains/fulfillment/live-location";
import { logisticsOperations } from "./domains/logistics/logistics";
import { parcelPolicyOperations } from "./domains/logistics/parcel-policy";
export type {ParcelPolicy,PublishParcelPolicyInput,ParcelReturnReason} from "./domains/logistics/parcel-policy";
export {parcelReturnAllowed} from "./domains/logistics/parcel-policy";
import { fulfillmentOperations } from "./domains/fulfillment/fulfillment";
import { accountRecoveryOperations } from "./domains/identity/account-recovery";
import { accountVerificationOperations } from "./domains/identity/account-verification";
export type { RecoveryFlow, RecoverySettings } from "./domains/identity/account-recovery";
import {orderQualificationOperations} from "./domains/commerce/order-qualification";
export type {OrderQualification} from "./domains/commerce/order-qualification";
import { identityOperations, identitySessionOperations } from "./domains/identity/identity";
export type { AccountSession, AccountSessionPage } from "./domains/identity/identity";
import {storeOfferMarketingOperations} from "./domains/notifications/store-offer-marketing";
export type {StoreOfferFollow,FollowedOfferStore,StoreOfferMessage,StoreOfferInboxPage} from "./domains/notifications/store-offer-marketing";
import {reorderNotificationOperations} from './domains/inventory/reorder-alerts';
import {basketReminderOperations} from './domains/notifications/basket-reminders';
export {canonicalBasketItems} from './domains/notifications/basket-reminders';
export type {BasketReminder,BasketReminderItem} from './domains/notifications/basket-reminders';
import {offerAlertOperations} from "./domains/notifications/offer-alerts";
export type {OfferAlert,OfferPriceAlert,CustomerNotificationPreferences} from "./domains/notifications/offer-alerts";
import { pushDeviceOperations } from "./domains/notifications/push-devices";
import { inquiryNotificationOperations } from "./domains/commerce/inquiry-notifications";
import { inquiryOperations } from "./domains/commerce/inquiries";
import { messageOperations } from "./domains/commerce/messages";
import { mobilityOperations } from "./domains/mobility/mobility";
import { ordersOperations } from "./domains/commerce/orders";
import { promotionsOperations } from "./domains/promotions/promotions";
import { marketingOperations } from "./domains/promotions/marketing";
import { storeReviewOperations } from "./domains/discovery/store-reviews";

import { supportOperations } from "./domains/support/support";
import {supportResponsibilityOperations} from "./domains/support/responsibility";
export type {SupportResponsibilityEvidence,SupportResponsibilityReview,SupportResponsibilityPage,SupportResponsibilityCommand,SupportResponsibilityQueue,ResponsibilityProposal} from "./domains/support/responsibility";
import { captainAppealOperations } from "./domains/support/captain-appeals";
export type { CaptainAppeal, CaptainAppealPage, CaptainAppealState, CaptainAppealTargetType, SubmitCaptainAppealRequest, ReviewCaptainAppealRequest } from "./domains/support/captain-appeals";
import { smartCollectionOperations } from "./domains/catalog/smart-collections";
export type { SmartCollectionKey, SmartCollectionDiscount, SmartCollectionItem, SmartCollectionResponse } from "./domains/catalog/smart-collections";
import { storesOperations } from "./domains/merchants/stores";
import { applicationAppearanceOperations } from "./domains/appearance/application-appearance";
export type {AppearanceApp,ApplicationAppearance,ApplicationAppearanceState,PersonalAppearance,StoreDefaultsState,StoreDefaultsChange} from "./domains/appearance/application-appearance";
import { storeAppearanceOperations } from "./domains/appearance/store-appearance";
import { storeMediaOperations } from "./domains/merchants/store-media";
export type {StoreMediaState,StoreMediaRevision,StoreMediaChange,PublicStoreMedia,StoreMediaKind} from "./domains/merchants/store-media";
export { validStoreAppearance,defaultStoreAppearance } from "./domains/appearance/store-appearance";
export type { StoreAppearance,StoreAppearanceState,StoreAppearanceChange } from "./domains/appearance/store-appearance";
export type * from './domains/catalog/contracts';
export type * from './domains/commerce/contracts';
export type * from './domains/content/contracts';
export type * from './domains/finance/contracts';
export type * from './domains/fulfillment/contracts';
export type * from './domains/geography/contracts';
export type * from './domains/identity/contracts';
export type * from './domains/inventory/contracts';
export type * from './domains/logistics/contracts';
export type * from './domains/merchants/contracts';
export type * from './domains/mobility/contracts';
export type * from './domains/promotions/contracts';
export type * from './read-models/platform-analytics';
export {isStoreDiscoveryPoint,validStoreDiscoveryLocationInput} from "./domains/merchants/store-discovery-location-validation";
export type { PushRole } from "./domains/notifications/push-devices";
export type {CustomerStoreReview,OperatorStoreReview,OperatorStoreReviewReport,PublicStoreReview,MerchantStoreReview} from "./domains/discovery/store-reviews";
export type { ConversationVisual, OrderAudio, OrderDocument, OrderMessage, OrderMessagePage,OrderMessageNotification,OrderMessageNotifications,OrderMessageHistory,OrderMessageHistoryItem } from "./domains/commerce/messages";
export { validConversationVisual, validOrderMessageBody, validOrderDocument } from "./domains/commerce/messages";
export { ServiceError, InsufficientWalletBalanceError, isDefiniteWriteRejection } from "./service-error";
export {rememberRecoveryFlow,consumeRecoveryFlow} from "./domains/identity/recovery-binding";
export { parseHandoffProofInput } from "./domains/fulfillment/fulfillment-validation";
export { nativeSessionFromToken } from "./domains/identity/identity-validation";
export { normalizeDecimalDigits, parseIntegerInput, trimTrailingZeros } from "./validation/integer-input";
export { validDraftText } from "./validation/primitives";
export {validCustomerOrderSearch} from "./domains/commerce/customer-order-search-validation";
export { validStockTransferInput,validStockCountInput,validStockReceiptInput,validCountReason } from "./domains/inventory/stock-validation";
export {
isValidScheduleClosureDates,
isValidServiceAreaIds,
isValidWeeklyHours,
validStoreAvailabilityInput,matchesStoreAvailabilityInput,
MAX_STORE_SERVICE_AREAS
} from "./domains/merchants/stores-validation";
export function productClient(
  apiUrl: string,
  identityUrl: string,
  mode: Session["mode"],
) {
  const context = createClientContext(apiUrl, identityUrl, mode);
  return {
    context: (s: Session) => context.contexts.get(s),
    ...storesOperations(context),
    ...deliveryThresholdOperations(context),
    ...businessContactOperations(context),
    ...preparationEstimateOperations(context),
    ...storeSuspensionOperations(context),
    ...storeOwnershipTransferOperations(context),
    ...storeAppearanceOperations(context),
    ...storeMediaOperations(context),
    ...applicationAppearanceOperations(context),
    ...catalogOperations(context),
    ...inventoryOperations(context),
    ...bundleRecipeOperations(context),
    ...catalogueOperations(context),
    ...productReportOperations(context),
    ...offerAllergenOperations(context),
    ...offerPreparationNoteOperations(context),
    ...offerComplementOperations(context),
    ...categoryIconOperations(context),
    ...productCategoryOperations(context),
    ...discoveryCategoryOperations(context),
    ...ordersOperations(context),
    ...promotionsOperations(context),
    ...publicDiscountOperations(context),
    ...marketingOperations(context),
    ...messageOperations(context),
    ...inquiryOperations(context),
    ...inquiryNotificationOperations(context),
    ...mobilityOperations(context),
    ...pushDeviceOperations(context),
    ...offerAlertOperations(context),
    ...basketReminderOperations(context),
    ...reorderNotificationOperations(context),
    ...lotExpiryOperations(context),
    ...storeOfferMarketingOperations(context),
    ...liveLocationOperations(context),
    ...deliveryTrackingOperations(context),
    ...deliveryArrivalOperations(context),
    ...logisticsOperations(context),
    ...parcelPolicyOperations(context),
    ...orderAttentionOperations(context),
    ...orderSafetyOperations(context),
    ...storeCustodyReturnOperations(context),
    ...orderCancellationOperations(context),
    ...orderItemRemovalOperations(context),
    ...orderDeliveryRescheduleOperations(context),
    ...giftCreditOperations(context),
    ...loyaltyOperations(context),
    ...loyaltyProgramOperations(context),
    ...syntheticPrizeWheelOperations(context),
    ...loyaltyReviewOperations(context),
    ...externalDeliveryOperations(context),
    ...supportTempAccessOperations(context),
    ...storeSupportOperations(context),
    ...storeSupportHistoryOperations(context),
    ...shoppingOperations(context),
    ...shoppingGroupOperations(context),
    ...gtinOperations(context),
    ...catalogImageOperations(context),
    ...supportOperations(context),
    ...supportResponsibilityOperations(context),
    ...captainAppealOperations(context),
    ...smartCollectionOperations(context),
    ...storeReviewOperations(context),
    ...staffInvitationOperations(context),
    ...systemObservabilityOperations(context),
    ...checkoutOperations(context),
    ...deliveryStudyOperations(context),
    ...variableOfferOperations(context),
    ...measuredStockOperations(context),
    ...measuredPurchaseOperations(context),
    ...contentOperations(context),
    ...storePageOperations(context),
    ...discoveryOperations(context),
    ...reservationOperations(context),
    ...classifiedOperations(context),
    ...workforceOperations(context),
    ...accountingOperations(context),
    ...basketComparisonOperations(context),
    ...favoriteOperations(context),
    ...offerFavoriteOperations(context),
    ...savedShoppingListOperations(context),
    ...financeOperations(context),
    ...syntheticDeliveryFundingOperations(context),
    ...deliveryFundingOperations(context),
    ...platformOfferOperations(context),
    ...captainEarningsOperations(context),
    ...captainPayoutOperations(context),
    ...inspectedWalletRefundOperations(context),
    ...partialInspectedWalletRefundOperations(context),
    ...vehicleRegistryOperations(context),
    ...vehicleAssignmentOperations(context),
    ...fleetComplianceOperations(context),
    ...merchantCaptainSelectionOperations(context),
    ...identityOperations(context),
    ...orderQualificationOperations(context),
    ...accountRecoveryOperations(context),
    ...accountVerificationOperations(context),
    ...identitySessionOperations(context),
    ...fulfillmentOperations(context),
  };
}

export type { SupportCase, SupportMessage, SupportCaseList, SupportCasePage, SupportNote, SupportNotePage, SupportEscalation, SupportNotification, SupportNotificationPage, SupportNotificationHistoryItem, SupportNotificationHistoryPage } from "./domains/support/support";
export type {OperatorOrderMonitorRow,OperatorOrderMonitorPage,OperatorOrderMonitorFilters} from "./domains/commerce/orders";

export type {FavoriteStore,FavoriteStoreSummary,FavoriteStorePage} from "./domains/discovery/favorites";
export { deliveryCodePayload, scannedDeliveryCode } from './domains/fulfillment/delivery-code-validation';

export { formatMoney,formatComparisonPrice,parseMoneyInput,moneyInputText } from "./domains/finance/money-display";
export type {CaptainTipKind,CaptainTipContext} from "./domains/finance/captain-tips";

export { isNonNilUuid } from './validation/primitives';
export {validPurchaseOrderInput} from './domains/inventory/stock-validation';
export {validStockShipmentInput} from './domains/inventory/stock-validation';
export {validSupplierInput} from './domains/inventory/stock-validation';
export {parcelQuoteExpired,parcelQuoteTimeLabel,parcelQuoteTimeInput,parcelQuoteTimeInstant} from './domains/logistics/parcel-quote-time';
export {formatParcelWeight,parseParcelWeightInput} from './domains/logistics/parcel-measurement';
export {parseCoordinatePairInput} from './domains/geography/coordinate-input';
export {validRejectionInput} from './domains/inventory/inventory-purchases-validation';

export type { SyntheticCaptainPayoutReceipt } from "./domains/finance/captain-payouts";

export type { InspectedWalletRefundPreview, InspectedWalletRefundReceipt, InspectedWalletRefundInput, InspectedWalletRefundReadback, InspectedWalletRefund } from "./domains/finance/inspected-wallet-refund";

export type { PartialInspectedWalletRefundPreview, PartialInspectedWalletRefundReceipt, PartialInspectedWalletRefundInput, PartialInspectedWalletRefundReadback, PartialInspectedWalletRefund } from "./domains/finance/partial-inspected-wallet-refund";

export {storeSections,sameStoreAppearance,moveStoreSection,toggleStoreSection,allowedStoreSections,storeSectionLabels,defaultStoreSections,type StoreSection} from './domains/appearance/store-appearance-value';

export {canonicalGtin} from "./domains/catalog/gtin-validation";
export type {ShoppingFinanceEvidence,ShoppingFinanceEvidencePage} from './domains/finance/shopping-finance-validation';
export {productCategoryIcons,isProductCategoryIcon,isBuiltinProductCategoryIcon,categoryIconDigest,productCategoryTree,categoryIsWithin} from './domains/catalog/product-category-tree';
export {discoveryCategoryIcons,discoveryVerticalIcons,isDiscoveryCategoryIcon,isBuiltinDiscoveryCategoryIcon} from './domains/merchants/discovery-category-icons';
export type {ProductCategoryIcon,PublicProductCategory} from './domains/catalog/contracts';

export type {DiscoveryCategory,DiscoveryCategoryCreate,DiscoveryCategoryUpdate,DiscoveryDestination,StoreCategoryAssignment,StoreReservationCategoryAssignment} from './domains/merchants/contracts';
export type {ProductCategoryRequest,ProductCategoryRequestCreate,ProductCategoryRequestDecision} from './domains/catalog/contracts';

export type {BuiltinProductCategoryIcon} from './domains/catalog/contracts';
export type {BuiltinDiscoveryCategoryIcon} from './domains/merchants/contracts';
export type {CategoryIconAsset,CategoryIconUpload} from './domains/content/contracts';

export {storeFulfillment,availableHandover} from './domains/fulfillment/store-fulfillment';

export type {DeliveryStudyPlan,DeliveryStudyOffer,DeliveryStudyStore,DeliveryStudySubscription,DeliveryStudyAction,
 DeliveryStudyScenario,DeliveryStudyScenarioResult} from './domains/promotions/synthetic-delivery';

export type ProductClient = ReturnType<typeof productClient>;

export {storePageKinds} from './domains/content/store-pages';
export type {StorePage,StorePageKind,StorePageChange,StorePolicyRevisions} from './domains/content/store-pages';

export {storePolicyRevisions} from './domains/content/store-pages';

export {
  validPeakAssignReason,
  parseOperatorPeakDispatchCandidates,
  parseOperatorPeakAssignResult,
} from './domains/fulfillment/peak-dispatch';
export type {
  OperatorPeakDispatchCandidate,
  OperatorPeakDispatchCandidates,
  OperatorPeakAssignInput,
  OperatorPeakAssignResult,
} from './domains/fulfillment/peak-dispatch';

export {
  validGeoPoint,
  validGeofenceInput,
  parseServiceAreaGeofence,
  parseDeliveryZoneResolution,
} from './domains/geography/geofences';
export type {
  GeoPoint,
  ServiceAreaGeofence,
  SetServiceAreaGeofenceInput,
  ResolvedDeliveryZone,
  DeliveryZoneResolution,
} from './domains/geography/geofences';

export {
  validReconciliationNote,
  parseProviderReconciliationDiscrepancy,
  parseProviderReconciliationRun,
} from './domains/finance/provider-reconciliation';
export type {
  ProviderReconciliationDiscrepancy,
  ProviderReconciliationRun,
  RunProviderReconciliationInput,
} from './domains/finance/provider-reconciliation';

export {
  validSubscriptionReason,
  parseSubscriptionInvoice,
  parseServiceSubscription,
} from './domains/finance/service-subscriptions';
export type {
  SubscriptionInvoice,
  ServiceSubscription,
  StoreSubscriptionBilling,
  CreateServiceSubscriptionInput,
} from './domains/finance/service-subscriptions';

export {
  parseSubscriptionFeatureEntitlement,
  evaluateSubscriptionFeatureUsage,
} from './domains/finance/subscription-features';
export type {
  SubscriptionFeatureKind,
  SubscriptionFeatureEntitlement,
  SubscriptionFeatureEvaluation,
} from './domains/finance/subscription-features';

export {
  validThresholdMinutes,
  parseCaptainFreshnessStatus,
  parseStaleCaptainEvaluation,
} from './domains/fulfillment/location-freshness';
export type {
  CaptainFreshnessStatus,
  StaleCaptainEvaluation,
} from './domains/fulfillment/location-freshness';

export { parseCaptainShift } from './domains/fulfillment/captain-shifts';
export type {
  CaptainShift,
  CaptainShiftAction,
  ScheduleCaptainShiftInput,
} from './domains/fulfillment/captain-shifts';

export {
  parseCaptainJoinContactAttempt,
  parseCaptainJoinReceipt,
  parseCaptainJoinRequest,
} from './domains/fulfillment/captain-join';
export type {
  CaptainJoinContactAttempt,
  CaptainJoinContactChannel,
  CaptainJoinContactOutcome,
  CaptainJoinDecision,
  CaptainJoinReceipt,
  CaptainJoinRequest,
  CaptainJoinStatus,
  CaptainJoinVehicleType,
  DecideCaptainJoinRequestInput,
  RecordCaptainJoinContactAttemptInput,
  SubmitCaptainJoinRequestInput,
} from './domains/fulfillment/captain-join';

export {
  parseDispatchRadiusCandidate,
  parseDispatchRadiusState,
} from './domains/fulfillment/dispatch-radius';
export type {
  DispatchRadiusCandidate,
  DispatchRadiusState,
  ExpandDispatchRadiusInput,
} from './domains/fulfillment/dispatch-radius';

export { parseRideFareEstimate } from './domains/mobility/fare-estimate';
export type {
  RideFareEstimate,
  EstimateRideFareInput,
} from './domains/mobility/fare-estimate';

export {
  parseDraftOrder,
} from './domains/commerce/draft-orders';
export type {
  DraftOrderItem,
  DraftOrder,
  CreateDraftOrderInput,
} from './domains/commerce/draft-orders';

export type {RideDestinationChange,RideDestinationCommand,RideDestinationPoint} from './domains/mobility/ride-destination';
export type {RideFareOffer,RideFareOffers,CustomerRideOffersWithBasis} from './domains/mobility/ride-offers';

export {
  parseManagedDiscoveryReel,
  parsePublicDiscoveryReel,
} from './domains/content/reels';
export type {
  CreateOperatorReelInput,
  DiscoveryReelOrigin,
  DiscoveryReelReviewAction,
  DiscoveryReelStatus,
  DiscoveryReelTargetType,
  ManagedDiscoveryReel,
  PublicDiscoveryReel,
  ReviewOperatorReelInput,
  SubmitStoreReelInput,
} from './domains/content/reels';

export type {StoreBusinessLinks,StoreBusinessLinkInput,RelatedPublicStore} from './domains/merchants/contracts';

export type {OfferPurchaseLimit,OfferPurchaseLimitInput} from './domains/catalog/contracts';

export type {OfferHours,OfferHoursInput} from './domains/catalog/contracts';

export type {ComplementCandidate,OfferComplements,OfferComplementsInput,PublicComplement} from './domains/catalog/offer-complements';

export type {InquiryMessage,InquiryPage,InquiryCommand,StoreConversations} from "./domains/commerce/inquiries";

export type {InquiryNotificationItem,InquiryNotificationHistory} from "./domains/commerce/inquiry-notifications";

export type {OfferComparison} from './domains/discovery/offer-comparison';

export {emptyProductContent,validProductContent,type ProductContent} from './domains/catalog/product-content';
export type {CodDiscrepancyReview} from './domains/finance/cod-discrepancies';

export type {LoyaltyReview, LoyaltyReviewPage} from "./domains/promotions/loyalty-reviews";

export type {ReviewPhoto,ReviewPhotoTakedownItem,CustomerProductReviewPhotoCommand,ProductReviewPhotoQueueItem,ReviewPhotoCommand,CustomerReviewPhotoCommand,OperatorReviewPhotoCommand,ReviewPhotoQueueItem} from "./domains/discovery/review-photos";

export type {SyntheticPrizeWheelState,SyntheticPrizeWheelBudgetUpdate} from './domains/promotions/synthetic-prize-wheel';
export type {PassengerRideTrackingState,ChangePassengerRideTracking,PublicPassengerRideTracking} from './domains/mobility/passenger-tracking';
export type {TrackingShareState} from './validation/tracking-share';
