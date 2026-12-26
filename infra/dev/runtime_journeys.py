"""Select focused browser journeys by their affected product owners."""

import argparse
import json
import os
import re
import subprocess


REFUND_CONSUMERS = (
    r"apps/(?:operator/src/features/finance/(?:InspectedWalletRefundPanel|ReturnPaymentEvidencePanel)|"
    r"customer/src/features/orders/CustomerOrderReceipt|merchant/src/features/orders/OrdersPanel)\.tsx$|"
    r"packages/ui-expo/src/features/orders/(?:InspectedRefundReadback\.tsx|refund-line\.ts)$|"
    r"packages/api-client/src/operations/(?:partial-)?inspected-wallet-refund\.ts$|"
    r"backend/internal/modules/finance/(?:partial_)?inspected_(?:wallet_)?refund[^/]*\.go$|"
    r"tests/journeys/after-delivery/inspected-refund-browser\.cjs$"
)


# The mobility selector leaves the separately owned service and parcel policy
# files to their focused journeys. Shared parcel screens retain both owners.
JOURNEYS = (
    ("store-index-html", r"apps/customer/src/features/discovery/StoreMetadata(?:\.web)?\.tsx$|apps/merchant/src/features/stores/(?:StorePublicationConsentPanel|StoreSettingsPanel)\.tsx$|backend/internal/web/customerstore/|backend/internal/modules/merchants/(?:search_indexing|publication)\.go$|backend/database/migrations/00313_|packages/api-client/src/(?:operations/stores|validation/stores)\.ts$|tests/journeys/marketing/store-index-browser\.cjs$|specs/278-store-index-eligibility/"),
    ("merchant-order-attention", r"apps/merchant/src/features/(?:orders/(?:StoreOrderAttentionPanel\.tsx|OrdersPanel\.tsx|useMerchantOrders\.ts)|dashboard/(?:MerchantOverview\.tsx|MerchantWorkspace\.tsx|useStoreOrderSummary\.ts))$|backend/internal/modules/commerce/store_order_attention(?:_test)?\.go$|backend/database/(?:migrations/00309_|tests/store_order_attention\.sql$)|packages/api-client/src/validation/store-order-attention\.ts$|tests/journeys/navigation/merchant-priority-browser\.cjs$|tests/journeys/contract/store-order-attention/"),
    ("marketplace-consent", r"apps/merchant/src/features/stores/(?:StorePublicationConsentPanel|StoreSettingsPanel|AvailabilityPanel|StoreSchedulePreview|StoreAreaPreview|BranchPickupPreview|BranchesPanel)\.tsx|apps/operator/src/features/stores/StoreReviewQueue\.tsx|apps/customer/src/features/stores/NextOpening\.tsx|backend/internal/modules/merchants/(?:marketplace_consent|publication|schedule_preview|area_preview|branch_pickup_preview)(?:_test)?\.go|backend/internal/modules/merchants/internal/queries/|backend/database/(?:migrations/0024[012345]_|tests/marketplace_consent\.sql)|packages/api-client/src/(?:operations/stores|validation/stores)\.ts|tests/journeys/(?:merchant-store-access/qualification/marketplace-consent-browser\.cjs|stores/(?:next-opening|schedule-preview|area-preview|branch-pickup-preview)\.test\.cjs)"),
    ("branch-bundle", r"apps/merchant/src/features/catalog/BundleAssemblyControl\.tsx|backend/database/(?:migrations/0023[23]_|tests/branch_bundle_(?:assembly|availability)\.sql)|backend/internal/modules/inventory/bundle_(?:assembly|availability)(?:_test)?\.go|tests/journeys/catalogue/branch-bundle-browser\.cjs"),
    ("shipment-unit", r"apps/merchant/src/features/catalog/OfferEditForm\.tsx|backend/database/(?:migrations/00231_|tests/shipment_unit_conflict\.sql)|tools/locked-migrate/shipment_unit_concurrency\.py|tests/journeys/catalogue/shipment-unit-browser\.cjs"),
    ("replenishment", r"apps/merchant/src/features/inventory/(?:ReplenishmentPanel\.tsx|replenishment\.ts|PurchaseOrdersPanel\.tsx|StockDetailPanel\.tsx|purchase-order-slot\.ts)|backend/internal/modules/inventory/(?:replenishment|purchase_orders)\.go|backend/database/(?:migrations/0022[789]_|tests/replenishment_advice\.sql)|packages/api-client/src/validation/replenishment\.ts|tests/journeys/(?:catalogue/replenishment(?:-browser)?\.cjs|catalogue/replenishment\.test\.cjs|contract/replenishment-evidence/)"),
    ("captain-earnings", r"apps/captain/src/features/delivery/CaptainEarningsPanel\.tsx|apps/operator/src/features/finance/Captain(?:Pay|LegacyPay)Panel\.tsx|backend/internal/modules/finance/captain_earnings\.go|backend/database/(?:migrations/00214_|tests/captain_synthetic_earnings\.sql)|packages/api-client/src/operations/captain-earnings\.ts|tests/journeys/(?:support/captain-earnings-browser\.cjs|contract/(?:captain-earnings/|captain-legacy-pay/|captain_earnings\.py))"),
    ("merchant-payout", r"apps/merchant/src/features/agreements/MerchantPayoutPanel\.tsx|apps/operator/src/features/finance/(?:PayoutReviewPanel|LedgerTables)\.tsx|backend/internal/modules/finance/synthetic_payouts|backend/cmd/synthetic-payment-provider/payout|backend/database/(?:migrations/00213_|tests/synthetic_merchant_payouts\.sql)|packages/api-client/src/validation/payouts|tests/journeys/(?:support/merchant-payout-browser\.cjs|contract/merchant-payout/)"),
    ("customer-order-qualification", r"apps/customer/src/features/account/OrderQualificationPanel\.tsx|backend/internal/modules/commerce/[^/]*qualification[^/]*\.go|backend/database/(?:migrations|tests)/[^/]*order_qualification[^/]*|tests/journeys/(?:contract/order_qualification\.py|contract/order-qualification/|support/order-qualification-browser\.cjs)"),
    ("dispatch-safety", r"apps/(?:merchant/src/features/orders/BthwaniCaptainPicker|(?:operator|captain)/src/features/fleet/VehicleSafetyHoldsPanel|captain/src/features/delivery/Mission)\.tsx|backend/database/migrations/001(?:76|77|78|79|80|81|82|83)_|backend/database/tests/(?:vehicle_safety_holds|transport_vehicle_safety_holds|merchant_captain_selection)\.sql|backend/internal/modules/fulfillment/(?:vehicle_safety_holds|merchant_captain_selection)\.go|packages/api-client/src/operations/(?:vehicle-safety-holds|merchant-captain-selection)\.ts|tests/journeys/contract/(?:run_dispatch_safety_contract\.py|dispatch-safety-browser\.cjs)"),
    ("vehicle-registry", r"apps/operator/src/features/fleet/(?:fleet-scoped-access(?:\.ts|\.test\.cjs)|useFleetScopedAccess\.ts)$|apps/(?:captain|operator)/src/features/fleet/VehicleRegistryPanel\.tsx$|apps/captain/src/features/delivery/CaptainScreen\.tsx$|apps/operator/src/features/fleet/FleetPanel\.tsx$|backend/internal/modules/fulfillment/vehicle_registry(?:_test)?\.go$|backend/database/(?:migrations/00277_|tests/service_vehicle_registry\.sql$)|packages/api-client/src/(?:operations/vehicle-registry\.ts|vehicle-registry\.test\.cjs)$|tests/journeys/(?:vehicle-registry/|contract/vehicle-registry/)"),
    ("vehicle-fuel", r"apps/operator/src/features/fleet/(?:FleetPanel|VehicleFuelPanel)\.tsx|backend/internal/modules/fulfillment/vehicle_fuel\.go|backend/database/migrations/00158_|backend/database/tests/vehicle_fuel_reports\.sql|packages/api-client/src/operations/vehicle-fuel\.ts|tests/journeys/operator/vehicle-fuel-browser\.cjs"),
    ("captain-maintenance", r"apps/captain/src/features/fleet/(?:MaintenanceReminder|MaintenanceDueNotice|VehiclePanel)\.tsx|apps/captain/src/features/fleet/maintenance-date\.ts|apps/captain/src/features/delivery/CaptainScreen\.tsx|backend/internal/modules/fulfillment/captain_maintenance_reminder\.go|backend/database/migrations/00161_|backend/database/tests/captain_maintenance_reminder\.sql|packages/api-client/src/operations/captain-maintenance-reminder\.ts|tests/journeys/captain/maintenance-reminder-browser\.cjs"),
    ("agreement-preview", r"apps/operator/src/features/finance/(AgreementPreviewPanel|LedgerOverviewPanel)\.tsx|backend/internal/modules/finance/agreements\.go|backend/database/migrations/00124_|tests/journeys/operator/operator-browser\.cjs"),
    ("operator-store-navigation", r"apps/operator/src/(app/App\.tsx|features/dashboard/(OperationsOverview|OperatorPanels)\.tsx|features/analytics/|ui/navigation-search\.ts)|backend/internal/modules/commerce/operator_analytics\.go|backend/database/migrations/00107_operator_platform_analytics\.sql|tests/journeys/operator/operator-browser\.cjs"),
    ("draft-restore", r"apps/merchant/src/features/(dashboard/MerchantWorkspace|auth/useMerchantSessionRestore|stores/DraftEditor)\."),
    ("mission-history", r"apps/captain/src/features/delivery/(MissionHistory|Mission|CaptainNavigation|CaptainScreen)\.|apps/captain/src/features/delivery/mission-history-search|apps/captain/src/features/delivery/(mission-directions|DirectionsButton)|tests/journeys/delivery/captain-directions-browser\.cjs|backend/internal/modules/fulfillment/mission_history|backend/database/migrations/00105_|backend/cmd/api/main\.go|tests/journeys/delivery/captain-history-browser\.cjs"),
    ("live-location", r"apps/customer/src/features/orders/Live(DeliveryLocation|LocationMap)|apps/captain/src/features/delivery/(?:live-location|stop-location)|backend/internal/modules/fulfillment/live_location|backend/database/migrations/(00097|00104|00204|00205)_|backend/database/tests/(?:location_session_revocation|location_revocation_bound)\.sql|tests/journeys/delivery/live-location-browser\.cjs"),
    ("shared-catalogue", r"apps/(merchant|operator)/src/features/catalog/|backend/internal/modules/catalog/(shared_catalogue|product_categories|proposals|images|gtin|catalog|bundle_availability|bundle_recipes|bundle_publication)\.go|backend/database/migrations/(?:001(4[89]|5[012])_|0018[567]_|00225_|00237_|00283_|00323_)|backend/database/tests/(?:product_categories|categorized_operator_products|bundle_availability_preview|store_bundle_recipes|published_bundle_recipes|fixed_sale_packs|catalogue_import_fixed_packs)\.sql|backend/database/tests/catalogue_(proposals|promotion_images|proposal_gtin_link)\.sql|tools/locked-migrate/categorized_product_concurrency\.py|tests/journeys/(?:catalogue/shared-catalogue-browser\.cjs|contract/catalogue-products/)"),
    ("store-appearance", r"apps/merchant/src/features/stores/(?:StoreMediaEditor|StoreSettingsPanel)\.tsx|apps/merchant/src/features/stores/read-store-media-file\.ts|apps/operator/src/features/stores/StoreMediaEditor\.tsx|apps/customer/src/features/stores/StoreOverview\.tsx|apps/customer/src/features/discovery/useStoreMedia\.ts|backend/internal/modules/merchants/media|backend/internal/mediaimage/stored|backend/database/migrations/0032[45]_|packages/api-client/src/operations/store-media\.ts|tests/journeys/store-media/|tests/journeys/contract/store-media/|apps/merchant/src/features/stores/StoreAppearanceEditor\.tsx|apps/merchant/src/features/dashboard/MerchantHeader\.tsx|apps/merchant/src/features/appearance/PersonalAppearanceEditor\.tsx|apps/operator/src/features/stores/(StoreAppearanceEditor|StoreReviewQueue)\.tsx|apps/customer/src/features/stores/StoreExperience\.tsx|backend/internal/modules/merchants/appearance|apps/operator/src/features/appearance/|packages/design-tokens/src/appearance-preview|packages/ui-expo/src/theme/|backend/internal/modules/appearance/|backend/database/migrations/0010[12]_|tests/journeys/(?:store|application)-appearance/"),
    ("after-delivery-review", r"apps/customer/src/features/stores/(StoreReviews|StoreRating)\.tsx|apps/operator/src/features/stores/StoreReviewModeration\.tsx|backend/internal/modules/discovery/|packages/api-client/src/operations/store-reviews\.ts|backend/database/migrations/000(92|93)_|tests/journeys/support/store-rating-browser\.cjs|apps/(customer|merchant)/src/features/orders/|backend/internal/modules/commerce/(after_delivery|return_inspections|orders|order_page|order_commands|order_inputs|order_projection)\.go|packages/api-client/src/validation/commerce\.ts|backend/database/migrations/000(73|74|79)_|tests/journeys/after-delivery/review-browser\.cjs"),
    ("return-payment-evidence", r"apps/operator/src/.*(ReturnPaymentEvidence|App\.tsx)|backend/internal/modules/finance/|backend/internal/modules/commerce/(after_delivery|return_inspections)\.go|backend/database/migrations/(?:000(?:74|75|76)_|00284_)|tests/journeys/operator/operator-browser\.cjs"),
    ("stock-transfer", r"apps/merchant/src/features/(inventory/|catalog/useMerchantCatalog)|backend/internal/modules/(catalog/(?:stock_locations|purchase_orders|purchase_batches|purchase_lots|purchase_rejections|stock_shipments|suppliers)|merchants/branches)\.go|packages/api-client/src/validation/stock\.ts|backend/database/migrations/(?:000(?:71|72)|0015[3569]|0016[23467]|00238)_|backend/database/tests/(?:expiry_transfer_allocation|purchase_orders|purchase_batches|purchase_lot_trace|purchase_lot_branch|purchase_order_cancellation|purchase_batch_cancellations|purchase_delivery_rejections|stock_shipments|purchase_suppliers)\.sql|tests/journeys/catalogue/(?:stock-transfer|purchase-orders|purchase-batches|stock-shipments)-browser\.cjs"),
    ("addresses-browser", r"apps/customer/src/features/home/(?:(?:CustomerBrowsingLocation|CustomerNavigation)\.tsx|browsing-location\.ts)$"),
    ("order-history-browser", r"apps/(customer|merchant)/src/features/(orders/|home/CustomerHome\.tsx|dashboard/(?:(?:MerchantWorkspace|MerchantOverview|StorePerformance)\.tsx|store-intake-status\.ts))|backend/internal/modules/commerce/(order_page|orders|order_commands|order_inputs|order_projection|store_performance)\.go|backend/database/migrations/(000(77|78)|00106|00123)_|tests/journeys/(delivery/delivery-browser\.cjs|navigation/merchant-activity-browser\.cjs|merchant-store-access/navigation-browser\.cjs)"),
    ("support", r"apps/(customer|operator)/src/features/support/|backend/internal/modules/support/|packages/api-client/src/operations/support\.ts|backend/database/migrations/000(83|84|85|86|88|89|90|91)_|backend/database/migrations/00173_|backend/database/tests/operator_order_support\.sql|apps/operator/src/features/orders/OrderSupportContext\.tsx|tests/journeys/operator/order-monitor-browser\.cjs|tests/journeys/support/live-browser\.cjs"),
    ("favorites", r"apps/customer/src/features/stores/useStoreOfferCollection\.ts|apps/customer/src/features/home/CustomerCartDock\.tsx|packages/ui-expo/src/offer-card\.tsx|packages/api-client/src/operations/offer-favorites\.ts|backend/database/migrations/00326_|tests/journeys/offer-favorites/|tests/journeys/contract/offer-favorites/|apps/customer/src/features/discovery/|backend/internal/modules/discovery/|packages/api-client/src/operations/favorites\.ts|backend/database/migrations/00087_|tests/journeys/favorites/|tests/journeys/catalogue/marketplace-browsing-browser\.cjs|backend/database/migrations/00327_|backend/database/tests/public_store_publication_dates\.sql|backend/internal/modules/merchants/publication\.go|backend/internal/modules/merchants/internal/queries/query\.sql$|tests/journeys/contract/store-publication-time/"),
    ("commerce-admin-foundations", r"apps/customer/src/features/checkout/CouponPreview\.tsx$|apps/(merchant|operator|captain)/src/features/(?:(?:promotions|staff)/|fleet/(?!(?:Vehicle(?:Maintenance|Fuel|Registry)Panel|MaintenanceReminder|MaintenanceDueNotice)\.tsx$|maintenance-date\.ts$))|backend/internal/modules/(promotions/|identity/store_staff|fulfillment/vehicles)|backend/database/migrations/(?:001(08|09|10)|00122|00168)_|backend/database/tests/coupon_schedule_correction\.sql|tests/journeys/commerce-admin/"),
    ("mobility-logistics", r"apps/customer/src/features/transport/|backend/database/(?:migrations/00317_retire_enterprise_services\.sql|tests/enterprise_service_retirement\.sql)$|backend/cmd/api/enterprise_retirement_test\.go$|(?!(?:backend/internal/modules/logistics/(?:services|parcelpolicy)/|backend/database/migrations/00274_|backend/database/tests/parcel_policy\.sql$|apps/operator/src/features/logistics/(?:ParcelPolicyPanel\.tsx$|parcel-policy-state(?:\.ts|\.test\.cjs)$)|tests/journeys/mobility/parcel-policy-browser\.cjs$))(?:apps/(customer|captain|operator)/src/features/(mobility|logistics)/|apps/customer/src/features/addresses/ServiceAddressChoices\.tsx|apps/captain/src/features/delivery/(DirectionsButton|transport-directions)|backend/internal/modules/(mobility|logistics)/|backend/database/migrations/(?:0011[1234]|0013[4-8]|00154|00165|0019[0-9]|0020[0-2])_|backend/database/migrations/\d+_(?:parcel|ride|mobility|logistics)_|backend/database/tests/(?:captain_(?:offer_privacy|transport_availability)|(?:parcel|ride)_[a-z_]+|operator_parcel_exception_resolution|customer_service_history)\.sql|packages/api-client/src/(?:operations/(?:logistics|mobility)|parcel-quote-time)\.ts|tests/journeys/mobility/)"),
    ("stock-count", r"apps/merchant/src/features/inventory/(?:StockCount|StockReceiving)|backend/internal/modules/catalog/(?:stock_count|stock_receipt)\.go|tests/journeys/catalogue/(?:branch-count|branch-receiving|stock-count|stock-receiving)-browser\.cjs"),
    ("catalogue-public", r"apps/customer/src/features/stores/(?:StoreExperience|CustomerExperience)|apps/customer/src/features/discovery/offer-search|backend/internal/modules/catalog/(?:gtin|images|offer_search)\.go|backend/database/(?:migrations/(?:00226|00239)_|tests/(?:public_product_categories|comparable_pack_prices)\.sql)|packages/api-client/src/validation/catalog\.ts|tests/journeys/catalogue/(?:customer-pages|public-gtin|public-category|comparable-pack)-browser\.cjs"),
    ("embedded-preview", r"apps/(?:merchant|customer|captain)/src/app/_layout\.tsx|apps/operator/src/main\.tsx|apps/(customer/src/features/stores/CustomerExperience|merchant/src/features/dashboard/MerchantExperience|captain/src/features/delivery/CaptainExperience|operator/src/features/appearance/OperatorExperience)\.tsx|packages/experience/src/appearance-preview\.ts|tests/journeys/application-appearance/embedded-browser\.cjs"),
    ("marketing-campaigns", r"apps/(merchant/src/features/promotions/Marketing|operator/src/features/(?:promotions/Marketing|content/Banners)|customer/src/features/discovery/(?:(?:MarketplaceBanner|MarketingCampaigns|Market|MarketplaceResults)\.tsx|usePublicCampaignFeed\.ts))|backend/internal/modules/(?:promotions/(?:campaigns|public_campaigns)|content/)|backend/database/migrations/(?:00171|00246|00270|00311|00312)_|apps/customer/src/features/stores/StoreExperience\.tsx|packages/ui-expo/src/store-(?:link\.ts|share\.tsx)|packages/api-client/src/operations/marketing\.ts|backend/database/tests/campaign_card_expiry\.sql|tests/journeys/marketing/"),
    ("platform-cash", r"backend/database/(?:migrations/002(?:08|86)_|tests/(?:cash_checkout_confirmation|store_agreement_gap_readiness)\.sql)|apps/(captain/src/features/delivery|operator/src/features/finance)/CodCustodyPanel\.tsx|backend/internal/modules/finance/cod_custody\.go|backend/database/migrations/001(?:19|30)_|tests/journeys/delivery/(?:captain|customer)-cash-browser\.cjs"),
    ("ledger-reconciliation", r"apps/operator/src/features/finance/(?:AccountReconciliationPanel|EntryReconciliationPanel|LedgerOverviewPanel)\.tsx|backend/internal/modules/finance/(?:account_reconciliation|entry_reconciliation)\.go"),
    ("settlement", r"apps/operator/src/features/finance/LedgerOverviewPanel\.tsx|backend/internal/modules/finance/(?:settlement|recorded_cash_settlement)\.go|backend/database/migrations/00128_"),
    ("wallet-recovery", r"apps/operator/src/features/finance/Wallet(?:Credit|ChangeReview)Panel\.tsx|apps/customer/src/features/account/Wallet(?:ReceiptLookup|ChangePanel)\.tsx|packages/ui-expo/src/features/wallet-change/|apps/merchant/src/features/dashboard/(?:MerchantAccountModals|MerchantHeader|MerchantWorkspace)\.tsx|apps/captain/src/features/(?:account/|delivery/CaptainScreen\.tsx)|backend/internal/modules/finance/(?:wallet_credit|synthetic_topups|wallet_ownership|merchant_wallet_ownership|captain_wallet_ownership)\.go|backend/cmd/synthetic-payment-provider/|backend/database/(?:migrations/002(?:09|10|11|12)_|tests/synthetic_(?:(?:merchant|captain)_)?wallet_(?:confirmation|ownership_change)\.sql)|tests/journeys/(?:support/(?:wallet-(?:receipt|ownership)|(?:merchant|captain)-wallet-ownership)-browser\.cjs|contract/(?:wallet-(?:confirmation|ownership)|(?:merchant|captain)-wallet-ownership)/)"),
    ("merchant-agreement", r"apps/merchant/src/features/agreements/|tests/journeys/merchant-agreements/"),
    ("account-security", r"apps/operator/src/features/auth/|packages/ui-expo/src/features/delivery-board/(AccountSessions|PasswordPanel)\.tsx|packages/api-client/src/operations/(identity|identity-sessions)\.ts|backend/cmd/api/(main|session_response_test)\.go|backend/internal/modules/identity/(revoke_other_sessions|scoped_sessions)\.go|tests/journeys/support/(password|session-list)"),
    ("account-recovery", r"apps/operator/src/features/auth/|apps/(?:customer|merchant|captain)/src/app/_layout\.tsx|apps/merchant/src/features/auth/|packages/ui-expo/src/features/account-recovery/|packages/api-client/src/operations/account-recovery\.ts|infra/dev/(?:identity/|gateway/|compose\.yaml|live\.py)|backend/cmd/api/main\.go|tests/journeys/support/recovery-browser\.cjs"),
    ("parcel-policy", r"apps/(?:customer/src/features/logistics/ParcelsPanel\.tsx$|captain/src/features/logistics/CaptainParcelsPanel\.tsx$|operator/src/features/(?:logistics/(?:ParcelPolicyPanel\.tsx$|parcel-policy-state(?:\.ts|\.test\.cjs)$|LogisticsPanel\.tsx$)|policies/PoliciesPanel\.tsx$))|backend/internal/modules/logistics/parcelpolicy/|backend/cmd/api/(?:composition|browser_write(?:_test)?)\.go$|backend/database/(?:migrations/00274_|tests/parcel_policy\.sql$)|packages/api-client/src/operations/parcel-policy\.ts$|tests/journeys/(?:parcel-policy/|mobility/parcel-policy-browser\.cjs$)"),
    ("customer-order-action-recovery", r"apps/customer/src/features/orders/(?:OrderActionRecovery\.tsx|order-action(?:\.ts|\.test\.cjs)|useOrderActions\.ts)$|backend/internal/modules/finance/(?:order_payments|order_payment_terms_test)\.go$|backend/database/(?:migrations/00285_|tests/order_payment_terms_fence\.sql$)|tools/locked-migrate/(?:order_payment_terms_|verify-order-payment-terms)|tests/journeys/delivery/(?:customer-order-action-recovery-browser\.cjs|customer_order_action_recovery\.py)$|tests/journeys/contract/order-payment-terms/"),
    ("vehicle-assignment", r"apps/operator/src/features/fleet/(?:VehicleAssignmentPanel\.tsx|VehiclePolicyEditor\.tsx|fleet-scoped-access(?:\.ts|\.test\.cjs)|useFleetScopedAccess\.ts)$|tests/journeys/vehicle-assignment/"),
    ("commission-policy", r"apps/operator/src/features/policies/(?:CommissionPolicyPanel\.tsx|commission-checkpoint(?:\.ts|\.test\.cjs))$|backend/internal/modules/finance/commissions(?:_test)?\.go$|backend/database/(?:migrations/00281_|tests/financial_policy_authority\.sql$)|tests/journeys/operator/policy-(?:readback-browser\.cjs)$|tests/journeys/operator/policy_readback_verify\.py$|postman/collections/commission-policy/"),
    ("inspected-refund", REFUND_CONSUMERS + r"|tests/journeys/contract/inspected-refund/"),
    ("partial-inspected-refund", REFUND_CONSUMERS),
    ("multiline-inspected-refund", REFUND_CONSUMERS + r"|tests/journeys/contract/multiline-inspected-refund/"),
    ("coupon-inspected-refund", REFUND_CONSUMERS + r"|backend/database/(?:migrations/0028[24]_|tests/(?:merchant_coupon_full_refund|return_coupon_evidence)\.sql$)|tests/journeys/(?:after-delivery/merchant_coupon_refund\.py$|contract/inspected-refund/)"),
    ("measured-quantity", r"backend/database/(?:migrations/0028[78]_|tests/(?:measured_sale_|store_performance_measured\.sql))|backend/internal/modules/(?:catalog/variable_offers\.go|inventory/measured_stock|commerce/measured_quantity)|backend/internal/transport/httpapi/measured_quantity|apps/customer/src/features/(?:stores/(?:MeasuredOffers|RecoveryPickup)|discovery/MeasuredBarcodeResults)\.tsx|apps/merchant/src/features/(?:catalog/Measured(?:Offer|Stock)Manager\.tsx|catalog/measured-stock-summary|orders/return-recovery)|apps/merchant/src/features/dashboard/(?:StorePerformance\.tsx|measured-performance)|packages/api-client/src/validation/commerce\.ts|packages/api-client/src/(?:measured-quantity|measurement-input|operations/(?:variable-offers|measured-stock))\.ts|tools/locked-migrate/(?:measured_order_|verify-measured-order)|tests/journeys/measured-quantity/"),
    ("measured-procurement", r"backend/database/(?:migrations/00305_|tests/measured_procurement\.sql$)|backend/internal/modules/inventory/measured_purchases(?:_test)?\.go$|apps/merchant/src/features/catalog/(?:MeasuredPurchasesPanel|MeasuredStockManager)\.tsx$|packages/api-client/src/(?:operations/measured-purchases\.ts|measured-purchases\.test\.cjs)$|tools/locked-migrate/(?:measured_procurement_concurrency|verify-measured-procurement)\.py$|tests/journeys/(?:measured-procurement/|contract/measured-procurement/)"),
    ("store-agreement-gap", r"backend/database/(?:migrations/00286_|tests/store_agreement_gap_readiness\.sql$)|backend/internal/modules/finance/store_payment_readiness(?:_test)?\.go$|apps/merchant/src/features/agreements/StoreAgreementReadiness\.tsx$|packages/api-client/src/(?:validation/payment-readiness\.ts|payment-readiness\.test\.cjs)$|tools/locked-migrate/(?:store_agreement_gap_mutations\.json|verify-store-agreement-gap\.py)$|tests/journeys/(?:store-agreement-gap/|contract/store-agreement-gap/)"),
    ("shopping-attention", r"apps/operator/src/features/dashboard/(?:ShoppingAttention\.tsx|shopping-attention(?:\.ts|\.test\.cjs))$|backend/internal/modules/finance/shopping_evidence(?:_test)?\.go$|backend/database/(?:migrations/00310_|tests/shopping_groups\.sql$)|packages/api-client/src/(?:validation/shopping-finance\.ts|shopping\.test\.cjs)|tests/journeys/(?:shopping-groups/|contract/shopping-groups/)"),
    ("operator-expired-offer-attention", r"apps/operator/src/features/dashboard/OrderAttention\.tsx$|backend/internal/modules/commerce/operator_expired_offer_attention(?:_test)?\.go$|packages/api-client/src/validation/operator-expired-offer-attention(?:\.ts|\.test\.cjs)$|tests/journeys/(?:operator-expired-offer-attention/|contract/operator-expired-offer-attention/)"),
    ("customer-order-history-search", r"apps/customer/src/features/orders/CustomerOrders\.tsx$|backend/internal/modules/commerce/order_page(?:_test)?\.go$|packages/api-client/src/validation/customer-order-search(?:\.ts|\.test\.cjs)$|tests/journeys/(?:customer-order-history-search/|contract/customer-order-history-search/|delivery/customer-order-search-browser\.cjs$)"),
)
# Shared app mappings and the actual fixture runner can affect every journey.
SHARED = re.compile(
    r"^(apps/customer/src/features/(?:(?:cart|stores)/|checkout/(?!CouponPreview\.tsx$))|apps/merchant/src/features/agreements/|apps/operator/src/features/(dashboard|session)/|apps/captain/src/features/availability/|apps/merchant/src/features/dashboard/MerchantWorkspace\.tsx$|packages/api-client/src/(operations/(?!parcel-policy\.ts$|vehicle-registry\.ts$|measured-purchases\.ts$)|client-context\.ts$|validation/)|backend/internal/modules/identity/|backend/contracts/http/openapi\.json$|packages/(api-client/src/(index|contracts)\.ts$|ui-expo/)|"
    r"tests/journeys/(_shared/|merchant-store-access/qualification/verify_dev\.py$)|"
    r"infra/dev/runtime_journeys\.py$|\.github/workflows/product\.yml$)"
)
# Narrow leaf files inside shared directories that belong solely to specific journeys.
SCOPED_LEAF_OWNERS = re.compile(
    r"^apps/operator/src/features/dashboard/(?:ShoppingAttention|OrderAttention)\.tsx$"
    r"|^packages/api-client/src/validation/customer-order-search(?:\.ts|\.test\.cjs)$"
    r"|^(?:apps/customer/src/features/stores/(?:MeasuredOffers|RecoveryPickup|NextOpening|StoreRating|StoreReviews)\.tsx"
    r"|apps/customer/src/features/stores/measured-pickup\.ts"
    r"|apps/merchant/src/features/agreements/StoreAgreementReadiness\.tsx"
    r"|backend/internal/modules/identity/(?:store_staff|revoke_other_sessions|scoped_sessions)\.go)$"
)
UNIT_TEST_FILE = re.compile(r"(?:_test\.go|\.test\.cjs)$")


OPENAPI_DOMAIN_MAP = (
    ("store-appearance", re.compile(r"^/(?:store-media|(?:operator/)?stores/[^/]+/media)(?:/|$)")),
    ("favorites", re.compile(r"^/(?:me/favorite-offers|public/stores/[^/]+/popular-offers)(?:/|$)")),
    ("store-index-html", re.compile(r"^/stores/[^/]+/search-indexing$")),
    ("customer-order-history-search", re.compile(r"^/orders/page$")),
    ("operator-expired-offer-attention", re.compile(r"^/operator/orders/expired-offer-attention$")),
    ("shopping-attention", re.compile(r"^/operator/finance/shopping-evidence$")),
    ("merchant-order-attention", re.compile(r"^/stores/[^/]+/orders/attention$")),
    ("measured-procurement", re.compile(r"^/stores/[^/]+/variable-offers/[^/]+/(?:purchase-commands|purchases)$")),
    ("measured-quantity", re.compile(r"^/(?:public/(?:stores/[^/]+/variable-offers|marketplace/variable-offers)|stores/[^/]+/variable-offers)(?:/|$)(?![^/]+/(?:purchase-commands|purchases)$)")),
    ("store-agreement-gap", re.compile(r"^/(?:public/)?stores/[^/]+/(?:checkout-payment-readiness|agreement-readiness)$")),
    ("customer-order-action-recovery", re.compile(r"^/orders/[^/]+/(?:pay|payment-attempts/[^/]+)$")),
    ("commission-policy", re.compile(r"^/operator/(?:commissions|commission-policies|stores/[^/]+/commission-policy)$")),
    ("marketing-campaigns", re.compile(r"^/public/(?:marketing/campaigns|stores/[^/]+/marketing/campaigns)(?:/|$)")),
    ("marketplace-consent", re.compile(r"^/stores/[^/]+/(?:marketplace-consent|schedule-preview|area-preview|branch-pickup-preview)$")),
    ("replenishment", re.compile(r"^/stores/[^/]+/items/[^/]+/replenishment-evidence$")),
    ("customer-order-qualification", re.compile(r"^/me/order-qualification$")),
    ("parcel-policy", re.compile(r"^/(?:operator/)?logistics/parcel-policy$")),
    ("mobility-logistics", re.compile(r"^/(?!(?:operator/)?logistics/(?:parcel-policy)(?:/|$))(?:logistics|mobility|captain/(?:parcels|rides)|operator/(?:logistics|mobility|parcels|rides))(?:/|$)")),
    ("support", re.compile(r"^/(?:support|operator/support)(?:/|$)")),
    ("favorites", re.compile(r"^/(?:me/favorites|favorites)(?:/|$)")),
    ("vehicle-registry", re.compile(r"^/(?:captain/vehicle-registry|operator/fleet/(?:vehicle-registry|vehicle-identity-authorities))(?:/|$)")),
    ("vehicle-fuel", re.compile(r"^/operator/fleet/.*fuel(?:/|$)")),
    ("captain-maintenance", re.compile(r"^/captain/fleet/.*maintenance(?:/|$)")),
)
OPENAPI_SCHEMA_MAP = (
    ("store-appearance", re.compile(r"^(?:PublicStoreMedia|StoreMedia)")),
    ("store-index-html", re.compile(r"^StoreSearch(?:Indexing(?:Input)?|Metadata)$")),
    ("operator-expired-offer-attention", re.compile(r"^OperatorExpiredOfferAttention(?:Item)?$")),
    ("merchant-order-attention", re.compile(r"^StoreOrderAttention(?:Item|Reason)?$")),
    ("measured-procurement", re.compile(r"^MeasuredPurchase")),
    ("measured-quantity", re.compile(r"^(?:MeasurementKind|Measured(?:Quantity|Stock|Lot|Return)|(?:Owner|Create|Update)?VariableOffer)")),
    ("store-agreement-gap", re.compile(r"^(?:StoreCheckoutPaymentReadiness|MerchantStoreAgreementReadiness)$")),
    ("customer-order-action-recovery", re.compile(r"^(?:OrderPayInput|OrderPaymentTerms|OrderPaymentAttempt)$")),
    ("commission-policy", re.compile(r"^(?:StoreCommission|StoreCommissionPolicy|SetStoreCommissionPolicyInput)$")),
    ("marketing-campaigns", re.compile(r"^PublicCampaign(?:Detail|Page)$")),
    ("marketplace-consent", re.compile(r"^MarketplaceConsent(?:Input)?$")),
    ("replenishment", re.compile(r"^ReplenishmentEvidence$")),
    ("vehicle-registry", re.compile(r"^(?:RegisteredVehicle|VehicleRegistrySelection|CaptainVehicleRegistryPage|OperatorVehicleRegistryPage|VehicleIdentityAuthority|RegisterVehicleInput|UpdateRegisteredVehicleInput|SelectRegisteredVehicleInput|ReviewRegisteredVehicleInput)$")),
    ("captain-earnings", re.compile(r"^(?:SyntheticCaptain|OperatorSyntheticCaptain)")),
    ("merchant-payout", re.compile(r"^Synthetic(?:MerchantPayout|Payout)")),
    ("customer-order-qualification", re.compile(r"^OrderQualification$")),
    ("parcel-policy", re.compile(r"^(?:ParcelPolicy|PublishParcelPolicyInput)$")),
    ("mobility-logistics", re.compile(r"^(?!ParcelPolicy$)(?:Parcel|CreateParcel|CancelParcel|ApproveParcel|ConfirmParcel|ResolveOperatorParcel|ReportCaptainParcel|TransitionCaptainParcel|UpdateOperatorParcel|CaptainParcel|Ride|RequestRide|CancelRide|CaptainRide|TransitionCaptainRide)")),
    ("support", re.compile(r"^(?:Support|OperatorSupport)")),
    ("favorites", re.compile(r"^(?:Favorite|PopularOffer)")),
)


def select_openapi_journeys(diff_text):
    """Narrow an OpenAPI diff to owning journeys when every changed hunk is provably domain-scoped."""
    if not diff_text:
        return None
    matched = set()
    current_section = None
    in_hunk = False
    seen_change = False
    for line in diff_text.splitlines():
        if line.startswith("@@"):
            in_hunk = True
            header = line.split("@@")[-1].strip()
            path_match = re.search(r'"(/[^"]+)":\s*\{', header)
            schema_match = re.search(r'"([A-Z][A-Za-z0-9]+)":\s*\{', header)
            if path_match:
                current_section = ("path", path_match.group(1))
            elif schema_match:
                current_section = ("schema", schema_match.group(1))
            else:
                current_section = None
            continue
        if not in_hunk or not (line.startswith("+") or line.startswith("-")):
            continue
        if line.startswith("+++") or line.startswith("---"):
            continue
        seen_change = True
        if current_section is None:
            return None
        kind, name = current_section
        table = OPENAPI_DOMAIN_MAP if kind == "path" else OPENAPI_SCHEMA_MAP
        owners = [j for j, pat in table if pat.search(name)]
        if not owners:
            return None
        matched.update(owners)
    return tuple(name for name, _ in JOURNEYS if name in matched) if seen_change and matched else None


def select(paths, openapi_diff=None):
    if paths is None:
        return tuple(name for name, _ in JOURNEYS)
    non_openapi = [p for p in paths if p and p != "backend/contracts/http/openapi.json"]
    has_openapi = "backend/contracts/http/openapi.json" in paths
    if any(SHARED.search(path) and not SCOPED_LEAF_OWNERS.match(path) and not UNIT_TEST_FILE.search(path) for path in non_openapi):
        return tuple(name for name, _ in JOURNEYS)
    selected = set(name for name, owners in JOURNEYS if any(re.match(owners, path) for path in non_openapi))
    if has_openapi:
        narrowed = select_openapi_journeys(openapi_diff)
        if narrowed is None:
            return tuple(name for name, _ in JOURNEYS)
        selected.update(narrowed)
    # Unclassified store or agreement components and migrations can have shared consumers.
    if any(
        re.match(r"^(?:backend/database/migrations/[^/]+\.sql$|apps/customer/src/features/stores/|apps/merchant/src/features/agreements/)", path)
        and not any(re.match(owners, path) for _, owners in JOURNEYS)
        for path in non_openapi
    ):
        return tuple(name for name, _ in JOURNEYS)
    return tuple(name for name, _ in JOURNEYS if name in selected)


def shard(journeys, max_shards=3):
    if max_shards < 1:
        raise ValueError("max_shards must be positive")
    selected = tuple(journeys)
    if not selected:
        return []
    count = min(max_shards, len(selected))
    return [
        {"index": index, "journeys": ",".join(selected[index::count])}
        for index in range(count)
    ]


# Some focused journeys couple their browser outcome to contract verification.
# Keep the prerequisite at the journey planner, not repeated in each CI step.
FOCUSED_POSTMAN = frozenset(("store-appearance", "favorites", "customer-order-history-search", "operator-expired-offer-attention", "shopping-attention", "merchant-order-attention", "customer-order-qualification", "commission-policy", "inspected-refund", "multiline-inspected-refund", "coupon-inspected-refund", "measured-procurement"))


def ci_plan(journeys, max_shards, run_postman):
    selected = tuple(journeys)
    shards = shard(selected, max_shards)
    for item in shards:
        item["postman"] = run_postman or bool(FOCUSED_POSTMAN.intersection(item["journeys"].split(",")))
    return {"focused_journeys": " ".join(selected), "journey_shards": shards}


# CI planning belongs here, alongside the journey ownership map. The workflow
# consumes the resulting plan and never independently selects product checks.
FAST_CHECK_INPUT = re.compile(r"^infra/dev/(?:check-fast|watch-quality)(?:\.test)?\.cjs$")
TOOLING_INPUT = re.compile(
    r"^(?:infra/dev/(?:android(?:-journey)?|check-(?:android-runtime|eas-archive|expo-prebuild)|build|lifecycle|live|runtime_check|source_snapshot|sqlc_schema|sql_sources|test_[^/]+)\.py$"
    r"|infra/dev/(?:check-expo-native|check-workspace|expo-native-config)\.cjs$"
    r"|infra/dev/(?:address-location|check-workspace|expo-native-config)\.test\.cjs$"
    r"|infra/dev/client-tests\.json$"
    r"|tools/generate-sqlc\.py$)"
)
BROWSER_DRIVER_INPUT = re.compile(r"^tests/journeys/(?:delivery/delivery|catalogue/catalogue|catalogue/customer-price|onboarding/onboarding)-browser\.cjs$")
SHARED_PRODUCT_INPUT = re.compile(
    r"^(?:package\.json|pnpm-.*\.yaml|nx\.json|\.github/workflows/product\.yml|dev|backend/contracts/http/openapi\.json"
    r"|infra/dev/runtime_journeys\.py$"
    r"|tests/journeys/(?:_shared/|merchant-store-access/qualification/verify_dev\.py$)"
    r"|postman/|\.postman/)"
)
FULL_CHECKS = frozenset(("tooling", "backend", "database", "frontend", "runtime", "postman", "browser"))
MANUAL_CHECKS = {
    "tooling": ("tooling",),
    "backend": ("backend",), "database": ("database",), "frontend": ("frontend",),
    "typecheck": ("typecheck_only",), "postman": ("runtime", "postman"),
    "browser": ("runtime", "browser"), "integration": ("runtime", "postman", "browser"),
    "full": FULL_CHECKS,
}


def product_scope(event, manual_scope, paths, base, openapi_diff=None):
    paths = tuple(p for p in paths or () if p)
    if event == "push":
        checks = set(FULL_CHECKS)
    elif event == "workflow_dispatch":
        if manual_scope not in MANUAL_CHECKS:
            raise ValueError("unknown manual product scope")
        checks = set(MANUAL_CHECKS[manual_scope])
    elif event == "pull_request":
        if not paths or any(SHARED_PRODUCT_INPUT.match(p) for p in paths):
            checks = set(FULL_CHECKS)
        else:
            checks = set()
            has_frontend = False
            fast_only_requested = False
            for p in paths:
                if FAST_CHECK_INPUT.match(p):
                    checks.add("frontend")
                    fast_only_requested = True
                elif TOOLING_INPUT.match(p):
                    checks.add("tooling")
                elif BROWSER_DRIVER_INPUT.match(p):
                    checks.update(("runtime", "browser"))
                elif p.startswith("tests/journeys/"):
                    if any(re.match(owners, p) for _, owners in JOURNEYS):
                        checks.update(("runtime", "browser"))
                    else:
                        checks.add("frontend")
                        fast_only_requested = True
                elif re.match(r"^(?:backend/database/|tools/locked-migrate/|infra/dev/migrations\.sha256$)", p):
                    checks.update(("backend", "database", "runtime", "postman"))
                elif re.match(r"^(?:backend/|infra/dev/gateway/)", p):
                    if p.endswith("_test.go"):
                        checks.add("backend")
                    else:
                        checks.update(("backend", "runtime", "postman"))
                elif re.match(r"^(?:apps/|packages/|biome\.json$)", p):
                    if p.endswith(".test.cjs"):
                        checks.add("frontend")
                    else:
                        checks.update(("frontend", "runtime"))
                        has_frontend = True
                elif re.match(r"^(?:infra/dev/(?:identity/|compose\.yaml$|delivery-demo\.sql$))", p):
                    checks.update(("runtime", "browser"))
                else:
                    checks = set(FULL_CHECKS)
                    break
            if not checks:
                checks = set(FULL_CHECKS)
            elif checks != FULL_CHECKS:
                if has_frontend:
                    checks.add("browser")
                elif fast_only_requested and checks == {"frontend"}:
                    checks.add("fast_check_only")
    else:
        raise ValueError("unknown CI event")
    selected = ()
    if "runtime" in checks and (event != "workflow_dispatch" or "browser" in checks):
        selected = select(paths if event == "pull_request" and base else None, openapi_diff)
        if selected:
            checks.add("browser")
    build_apps = ""
    if "browser" not in checks:
        if "frontend" in checks and event == "pull_request" and paths:
            touched = sorted({m.group(1) for p in paths if (m := re.match(r"^apps/(customer|merchant|captain|operator)/", p))})
            if touched and not any(re.match(r"^(?:packages/|biome\.json$)", p) for p in paths):
                build_apps = ",".join("@bthwani/" + app for app in touched)
        elif "runtime" in checks and "frontend" not in checks:
            build_apps = "@bthwani/merchant"
    plan = ci_plan(selected, 3, "postman" in checks)
    return {**{"run_"+name: name in checks for name in (*sorted(FULL_CHECKS), "typecheck_only", "fast_check_only")},
            "build_apps": build_apps, "pr_base": base, **plan}


def changed_inputs(base, head="HEAD"):
    if not re.fullmatch(r"[0-9a-f]{40}", base):
        raise ValueError("base must be a full Git SHA")
    if head != "HEAD" and not re.fullmatch(r"[0-9a-f]{40}", head):
        raise ValueError("head must be a full Git SHA")
    revision = base + "..." + head
    raw = subprocess.check_output(["git", "diff", "--name-only", "-z", revision])
    paths = raw.decode("utf-8", errors="surrogateescape").split("\0")
    openapi_diff = None
    if "backend/contracts/http/openapi.json" in paths and not any(
        SHARED.search(p) for p in paths if p != "backend/contracts/http/openapi.json"
    ):
        openapi_diff = subprocess.check_output(
            ["git", "diff", "-U0", revision, "--", "backend/contracts/http/openapi.json"], text=True, errors="replace")
    return paths, openapi_diff


def github_scope():
    event = os.environ["EVENT_NAME"]
    base = os.environ["PR_BASE"] if event == "pull_request" else ""
    paths, openapi_diff = changed_inputs(base, os.environ["HEAD_SHA"]) if event == "pull_request" else (None, None)
    plan = product_scope(event, os.environ["INPUT_SCOPE"], paths, base, openapi_diff)
    for key, value in plan.items():
        print(key + "=" + (value if isinstance(value, str) else json.dumps(value, separators=(",", ":"))))


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--base", default="", help="PR base commit; blank selects all focused journeys")
    parser.add_argument("--shards", type=int, default=0, help="Emit the CI plan with at most N JSON shards")
    parser.add_argument("--postman", choices=("true", "false"), default="false", help="Include the global Postman scope in the CI plan")
    parser.add_argument("--github-scope", action="store_true", help="Emit native GitHub Actions product scope outputs")
    args = parser.parse_args(argv)
    if args.github_scope:
        github_scope()
        return
    if args.shards < 0:
        parser.error("shards must be non-negative")
    try:
        paths, openapi_diff = changed_inputs(args.base) if args.base else (None, None)
    except ValueError as error:
        parser.error(str(error))
    selected = select(paths, openapi_diff=openapi_diff)
    if args.shards:
        print(json.dumps(ci_plan(selected, args.shards, args.postman == "true"), separators=(",", ":")))
    else:
        print(" ".join(selected))


if __name__ == "__main__":
    main()
