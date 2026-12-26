from contextlib import redirect_stderr, redirect_stdout
from io import StringIO
import json
import unittest
from unittest.mock import patch

from runtime_journeys import ci_plan, main, product_scope, select, shard


class RuntimeJourneysTest(unittest.TestCase):
    def test_customer_history_search_selects_its_owners(self):
        for path in ("apps/customer/src/features/orders/CustomerOrders.tsx",
                     "backend/internal/modules/commerce/order_page.go",
                     "packages/api-client/src/validation/customer-order-search.ts",
                     "tests/journeys/customer-order-history-search/browser.cjs",
                     "tests/journeys/contract/customer-order-history-search/Customer.request.yaml"):
            self.assertIn("customer-order-history-search", select([path]))
        diff = '@@ -1,0 +1,1 @@ "/orders/page": {\n+ "changed": true\n'
        self.assertEqual(select(["backend/contracts/http/openapi.json"], openapi_diff=diff),
                         ("customer-order-history-search",))
        self.assertTrue(ci_plan(("customer-order-history-search",), 1, False)["journey_shards"][0]["postman"])

    def test_expired_offer_attention_selects_its_owners(self):
        for path in ("apps/operator/src/features/dashboard/OrderAttention.tsx",
                     "backend/internal/modules/commerce/operator_expired_offer_attention.go",
                     "packages/api-client/src/validation/operator-expired-offer-attention.ts",
                     "tests/journeys/operator-expired-offer-attention/browser.cjs",
                     "tests/journeys/contract/operator-expired-offer-attention/Operator.request.yaml"):
            self.assertIn("operator-expired-offer-attention", select([path]))
        for section in ("/operator/orders/expired-offer-attention", "OperatorExpiredOfferAttentionItem"):
            diff = f'@@ -1,0 +1,1 @@ "{section}": {{\n+ "changed": true\n'
            self.assertEqual(select(["backend/contracts/http/openapi.json"], openapi_diff=diff),
                             ("operator-expired-offer-attention",))

    def test_local_feedback_tools_select_focused_checks(self):
        watcher = product_scope("pull_request", "", ["infra/dev/watch-quality.cjs"], "base")
        self.assertTrue(watcher["run_frontend"] and watcher["run_fast_check_only"])
        self.assertFalse(watcher["run_runtime"] or watcher["run_browser"])
        smoke = product_scope("pull_request", "", ["infra/dev/runtime_check.py"], "base")
        self.assertTrue(smoke["run_tooling"])
        self.assertFalse(smoke["run_runtime"] or smoke["run_browser"])

    def test_measured_quantity_selects_its_owners(self):
        for path in ("backend/database/migrations/00287_measured_sale_quantities.sql",
                     "backend/database/tests/measured_sale_lifecycle.sql",
                     "backend/database/migrations/00288_measured_store_performance.sql",
                     "backend/database/tests/store_performance_measured.sql",
                     "apps/customer/src/features/stores/RecoveryPickup.tsx",
                     "apps/merchant/src/features/orders/return-recovery.ts",
                     "apps/merchant/src/features/catalog/measured-stock-summary.ts",
                     "backend/internal/modules/catalog/variable_offers.go",
                     "backend/internal/modules/inventory/measured_stock.go",
                     "apps/customer/src/features/stores/MeasuredOffers.tsx",
                     "apps/merchant/src/features/catalog/MeasuredStockManager.tsx",
                     "tests/journeys/measured-quantity/browser.cjs"):
            with self.subTest(path=path):
                self.assertIn("measured-quantity", select([path]))
        for section in ("/public/stores/{id}/variable-offers",
                        "/stores/{id}/variable-offers/{itemId}/stock",
                        "MeasuredStockCommand"):
            diff = f'@@ -1,0 +1,1 @@ "{section}": {{\n+ "changed": true\n'
            self.assertEqual(select(["backend/contracts/http/openapi.json"], openapi_diff=diff),
                             ("measured-quantity",))

    def test_measured_procurement_selects_its_owners(self):
        for path in (
            "backend/database/migrations/00305_measured_procurement.sql",
            "backend/database/tests/measured_procurement.sql",
            "backend/internal/modules/inventory/measured_purchases.go",
            "apps/merchant/src/features/catalog/MeasuredPurchasesPanel.tsx",
            "packages/api-client/src/operations/measured-purchases.ts",
            "tests/journeys/measured-procurement/browser.cjs",
            "tests/journeys/contract/measured-procurement/01 create.request.yaml",
        ):
            with self.subTest(path=path):
                self.assertIn("measured-procurement", select([path]))
        for section in (
            "/stores/{id}/variable-offers/{itemId}/purchase-commands",
            "/stores/{id}/variable-offers/{itemId}/purchases",
            "MeasuredPurchaseCommand",
        ):
            diff = f'@@ -1,0 +1,1 @@ "{section}": {{\n+ "changed": true\n'
            self.assertEqual(select(["backend/contracts/http/openapi.json"], openapi_diff=diff),
                             ("measured-procurement",))
        self.assertTrue(ci_plan(("measured-procurement",), 1, False)["journey_shards"][0]["postman"])

    def test_store_agreement_gap_selects_its_owners(self):
        for path in (
            "backend/database/migrations/00286_store_agreement_gap_readiness.sql",
            "backend/database/tests/store_agreement_gap_readiness.sql",
            "backend/internal/modules/finance/store_payment_readiness.go",
            "apps/merchant/src/features/agreements/StoreAgreementReadiness.tsx",
            "packages/api-client/src/validation/payment-readiness.ts",
            "tests/journeys/store-agreement-gap/browser.cjs",
            "tests/journeys/contract/store-agreement-gap/01 public checkout decision.request.yaml",
        ):
            with self.subTest(path=path):
                self.assertIn("store-agreement-gap", select([path]))
        for section in ("/public/stores/{id}/checkout-payment-readiness",
                        "/stores/{id}/agreement-readiness", "StoreCheckoutPaymentReadiness",
                        "MerchantStoreAgreementReadiness"):
            with self.subTest(section=section):
                diff = f'@@ -1,0 +1,1 @@ "{section}": {{\n+ "changed": true\n'
                self.assertEqual(select(["backend/contracts/http/openapi.json"], openapi_diff=diff),
                                 ("store-agreement-gap",))

    def test_inspected_refund_consumers_run_all_receipt_variants(self):
        variants = {"inspected-refund", "partial-inspected-refund",
                    "multiline-inspected-refund", "coupon-inspected-refund"}
        for path in ("apps/operator/src/features/finance/InspectedWalletRefundPanel.tsx",
                     "apps/operator/src/features/finance/ReturnPaymentEvidencePanel.tsx",
                     "apps/customer/src/features/orders/CustomerOrderReceipt.tsx",
                     "apps/merchant/src/features/orders/OrdersPanel.tsx",
                     "packages/ui-expo/src/features/orders/refund-line.ts",
                     "packages/ui-expo/src/features/orders/InspectedRefundReadback.tsx",
                     "tests/journeys/after-delivery/inspected-refund-browser.cjs"):
            with self.subTest(path=path):
                self.assertTrue(variants.issubset(select([path])))
        for name in ("inspected-refund", "multiline-inspected-refund"):
            self.assertTrue(ci_plan([name], 1, False)["journey_shards"][0]["postman"])

    def test_coupon_refund_selects_its_own_journey(self):
        for path in (
            "backend/database/migrations/00282_merchant_coupon_full_refund.sql",
            "backend/database/tests/merchant_coupon_full_refund.sql",
            "backend/database/tests/return_coupon_evidence.sql",
            "tests/journeys/after-delivery/merchant_coupon_refund.py",
            "tests/journeys/after-delivery/inspected-refund-browser.cjs",
            "tests/journeys/contract/inspected-refund/Exact replay.request.yaml",
        ):
            with self.subTest(path=path):
                self.assertIn("coupon-inspected-refund", select([path]))
        selected = select(["backend/database/migrations/00284_return_coupon_evidence.sql"])
        self.assertIn("coupon-inspected-refund", selected)
        self.assertIn("return-payment-evidence", selected)

    def test_fixed_pack_import_selects_catalogue_journey(self):
        for path in (
            "backend/database/migrations/00283_catalogue_import_fixed_packs.sql",
            "backend/database/tests/catalogue_import_fixed_packs.sql",
            "apps/merchant/src/features/catalog/CatalogImportPanel.tsx",
            "tests/journeys/catalogue/shared-catalogue-browser.cjs",
        ):
            with self.subTest(path=path):
                self.assertIn("shared-catalogue", select([path]))

    def test_commission_policy_selects_its_own_journey(self):
        for path in (
            "apps/operator/src/features/policies/CommissionPolicyPanel.tsx",
            "apps/operator/src/features/policies/commission-checkpoint.test.cjs",
            "backend/database/migrations/00281_store_commission_authority.sql",
            "backend/database/tests/financial_policy_authority.sql",
            "tests/journeys/operator/policy-readback-browser.cjs",
            "tests/journeys/operator/policy_readback_verify.py",
            "postman/collections/commission-policy/collection.json",
        ):
            with self.subTest(path=path):
                self.assertIn("commission-policy", select([path]))
        for section in ("/operator/commission-policies", "/operator/stores/{id}/commission-policy",
                        "StoreCommissionPolicy", "SetStoreCommissionPolicyInput"):
            with self.subTest(section=section):
                diff = f'@@ -1,0 +1,1 @@ "{section}": {{\n+ "changed": true\n'
                self.assertEqual(select(["backend/contracts/http/openapi.json"], openapi_diff=diff), ("commission-policy",))

    def test_customer_order_recovery_selects_its_journey(self):
        for path in (
            "apps/customer/src/features/orders/OrderActionRecovery.tsx",
            "apps/customer/src/features/orders/order-action.ts",
            "apps/customer/src/features/orders/order-action.test.cjs",
            "apps/customer/src/features/orders/useOrderActions.ts",
            "tests/journeys/delivery/customer-order-action-recovery-browser.cjs",
            "tests/journeys/delivery/customer_order_action_recovery.py",
            "backend/internal/modules/finance/order_payments.go",
            "backend/database/migrations/00285_order_payment_terms_fence.sql",
            "backend/database/tests/order_payment_terms_fence.sql",
            "tools/locked-migrate/order_payment_terms_concurrency.py",
            "tests/journeys/contract/order-payment-terms/04 reviewed payment.request.yaml",
        ):
            with self.subTest(path=path):
                self.assertIn("customer-order-action-recovery", select([path]))

    def test_payment_contract_and_scoped_fleet_select_affected_journeys(self):
        for section in ("/orders/{id}/pay", "/orders/{id}/payment-attempts/{requestId}",
                        "OrderPayInput", "OrderPaymentTerms", "OrderPaymentAttempt"):
            with self.subTest(section=section):
                diff = f'@@ -1,0 +1,1 @@ "{section}": {{\n+ "changed": true\n'
                self.assertEqual(select(["backend/contracts/http/openapi.json"], openapi_diff=diff),
                                 ("customer-order-action-recovery",))
        for path in ("apps/operator/src/features/fleet/fleet-scoped-access.ts",
                     "apps/operator/src/features/fleet/useFleetScopedAccess.ts"):
            with self.subTest(path=path):
                self.assertIn("vehicle-registry", select([path]))
                self.assertIn("vehicle-assignment", select([path]))
                self.assertIn("commerce-admin-foundations", select([path]))
        self.assertIn("vehicle-assignment", select(["tests/journeys/vehicle-assignment/browser.cjs"]))

    def test_enterprise_services_selects_its_own_journey(self):
        for path in (
            "apps/customer/src/app/enterprise-services.tsx",
            "apps/customer/src/features/service-requests/CustomerEnterpriseRequests.tsx",
            "apps/customer/src/features/service-requests/enterprise-request-checkpoint.ts",
            "apps/customer/src/features/service-requests/EnterpriseRequestDetail.checks.cjs",
            "apps/operator/src/features/services/ServicePolicyPanel.tsx",
            "apps/operator/src/features/services/ServiceRequestsPanel.tsx",
            "backend/internal/modules/logistics/services/service_requests.go",
            "backend/internal/modules/logistics/services/service_requests_test.go",
            "backend/database/migrations/00273_enterprise_service_requests.sql",
            "backend/database/tests/enterprise_service_requests.sql",
            "backend/database/migrations/00275_service_execution.sql",
            "backend/database/migrations/00276_service_correspondence.sql",
            "backend/database/tests/service_correspondence.sql",
            "apps/customer/src/features/service-requests/ServiceCorrespondence.tsx",
            "apps/customer/src/features/service-requests/service-correspondence.checks.cjs",
            "apps/operator/src/features/services/ServiceCorrespondence.tsx",
            "packages/api-client/src/operations/service-correspondence.ts",
            "backend/database/tests/service_execution.sql",
            "backend/internal/modules/logistics/services/service_execution.go",
            "apps/operator/src/features/services/service-execution-checkpoint.ts",
            "packages/api-client/src/operations/enterprise-services.ts",
            "tests/journeys/enterprise-services/postman_fixture.py",
            "tests/journeys/contract/enterprise-services/Quote.request.yaml",
            "tests/journeys/operator/enterprise-service-browser.cjs",
        ):
            with self.subTest(path=path):
                self.assertEqual(select([path]), ("enterprise-services",))

    def test_vehicle_registry_selects_its_own_journey(self):
        for path in (
            "apps/captain/src/features/fleet/VehicleRegistryPanel.tsx",
            "apps/operator/src/features/fleet/VehicleRegistryPanel.tsx",
            "backend/internal/modules/fulfillment/vehicle_registry.go",
            "backend/database/migrations/00277_service_vehicle_registry.sql",
            "backend/database/tests/service_vehicle_registry.sql",
            "packages/api-client/src/operations/vehicle-registry.ts",
            "packages/api-client/src/vehicle-registry.test.cjs",
            "tests/journeys/vehicle-registry/browser.cjs",
            "tests/journeys/vehicle-registry/verify.py",
            "tests/journeys/contract/vehicle-registry/Review.request.yaml",
        ):
            with self.subTest(path=path):
                self.assertEqual(select([path]), ("vehicle-registry",))
        for section in ("/captain/vehicle-registry/selection", "/operator/fleet/vehicle-identity-authorities",
                        "RegisteredVehicle", "ReviewRegisteredVehicleInput"):
            with self.subTest(section=section):
                diff = f'@@ -1,0 +1,1 @@ "{section}": {{\n+ "changed": true\n'
                self.assertEqual(select(["backend/contracts/http/openapi.json"], openapi_diff=diff), ("vehicle-registry",))
        for path in ("apps/captain/src/features/delivery/CaptainScreen.tsx",
                     "apps/operator/src/features/fleet/FleetPanel.tsx"):
            self.assertIn("vehicle-registry", select([path]))

    def test_parcel_policy_selects_its_own_journey(self):
        for path in (
            "apps/operator/src/features/logistics/ParcelPolicyPanel.tsx",
            "apps/operator/src/features/logistics/parcel-policy-state.ts",
            "apps/operator/src/features/logistics/parcel-policy-state.test.cjs",
            "backend/internal/modules/logistics/parcelpolicy/policy.go",
            "backend/internal/modules/logistics/parcelpolicy/policy_test.go",
            "backend/database/migrations/00274_parcel_policy.sql",
            "backend/database/tests/parcel_policy.sql",
            "packages/api-client/src/operations/parcel-policy.ts",
            "tests/journeys/parcel-policy/contract.py",
            "tests/journeys/mobility/parcel-policy-browser.cjs",
        ):
            with self.subTest(path=path):
                self.assertEqual(select([path]), ("parcel-policy",))
        for path in (
            "apps/customer/src/features/logistics/ParcelsPanel.tsx",
            "apps/captain/src/features/logistics/CaptainParcelsPanel.tsx",
            "apps/operator/src/features/logistics/LogisticsPanel.tsx",
        ):
            with self.subTest(shared=path):
                self.assertEqual(select([path]), ("mobility-logistics", "parcel-policy"))
        self.assertEqual(select(["apps/operator/src/features/policies/PoliciesPanel.tsx"]),
                         ("enterprise-services", "parcel-policy"))
        for path in ("backend/cmd/api/composition.go", "backend/cmd/api/browser_write.go",
                     "backend/cmd/api/browser_write_test.go"):
            with self.subTest(shared_api=path):
                self.assertEqual(select([path]), ("enterprise-services", "parcel-policy"))

    def test_enterprise_and_parcel_openapi_changes_keep_distinct_owners(self):
        cases = (
            ("/logistics/service-policies", "enterprise-services"),
            ("/operator/logistics/service-requests/{id}/quote", "enterprise-services"),
            ("/logistics/parcel-policy", "parcel-policy"),
            ("/operator/logistics/parcel-policy", "parcel-policy"),
            ("ServiceRequest", "enterprise-services"),
            ("ServicePolicyPage", "enterprise-services"),
            ("ServiceExecutionInput", "enterprise-services"),
            ("ServiceExecutionEvent", "enterprise-services"),
            ("ServiceExecutionReceipt", "enterprise-services"),
            ("ServiceCorrespondenceMessage", "enterprise-services"),
            ("ServiceCorrespondencePage", "enterprise-services"),
            ("SendServiceCorrespondenceInput", "enterprise-services"),
            ("/logistics/service-requests/{id}/correspondence/messages", "enterprise-services"),
            ("ServiceRequestLegacy", "enterprise-services"),
            ("ServiceRequestPageLegacy", "enterprise-services"),
            ("/operator/logistics/service-requests/{id}/execution", "enterprise-services"),
            ("PublishParcelPolicyInput", "parcel-policy"),
            ("ParcelPolicy", "parcel-policy"),
            ("/logistics/parcels", "mobility-logistics"),
            ("ParcelRequest", "mobility-logistics"),
        )
        for section, owner in cases:
            with self.subTest(section=section):
                diff = f'@@ -1,0 +1,1 @@ "{section}": {{\n+ "changed": true\n'
                self.assertEqual(select(["backend/contracts/http/openapi.json"], openapi_diff=diff), (owner,))

    def test_branch_pickup_preview_selects_merchant_journey(self):
        for path in ("backend/database/migrations/00245_branch_pickup_preview.sql",
                     "backend/internal/modules/merchants/branch_pickup_preview.go",
                     "apps/merchant/src/features/stores/BranchPickupPreview.tsx"):
            self.assertIn("marketplace-consent", select([path]))

    def test_area_preview_selects_merchant_journey(self):
        for path in ("backend/database/migrations/00244_store_area_preview.sql",
                     "backend/internal/modules/merchants/area_preview.go",
                     "apps/merchant/src/features/stores/StoreAreaPreview.tsx"):
            self.assertIn("marketplace-consent", select([path]))

    def test_schedule_preview_selects_merchant_journey(self):
        for path in ("backend/database/migrations/00243_store_schedule_preview.sql",
                     "backend/internal/modules/merchants/schedule_preview.go",
                     "apps/merchant/src/features/stores/StoreSchedulePreview.tsx",
                     "apps/merchant/src/features/stores/AvailabilityPanel.tsx"):
            self.assertIn("marketplace-consent", select([path]))

    def test_branch_bundle_selects_merchant_journey(self):
        for path in ("backend/database/migrations/00232_branch_bundle_assembly.sql",
                     "backend/database/migrations/00233_branch_bundle_availability.sql",
                     "backend/database/tests/branch_bundle_availability.sql",
                     "backend/internal/modules/inventory/bundle_availability.go",
                     "apps/merchant/src/features/catalog/BundleAssemblyControl.tsx",
                     "tests/journeys/catalogue/branch-bundle-browser.cjs"):
            self.assertIn("branch-bundle", select([path]))

    def test_shipment_unit_selects_merchant_journey(self):
        for path in ("backend/database/migrations/00231_shipment_unit_conflict.sql",
                     "apps/merchant/src/features/catalog/OfferEditForm.tsx",
                     "tests/journeys/catalogue/shipment-unit-browser.cjs"):
            self.assertIn("shipment-unit", select([path]))

    def test_replenishment_selects_merchant_journey(self):
        for path in ("backend/database/migrations/00227_replenishment_advice.sql",
                     "backend/internal/modules/inventory/replenishment.go",
                     "apps/merchant/src/features/inventory/ReplenishmentPanel.tsx",
                     "tests/journeys/catalogue/replenishment-browser.cjs"):
            self.assertIn("replenishment", select([path]))

    def test_public_product_categories_select_customer_journey(self):
        for path in (
            "backend/database/migrations/00226_public_product_categories.sql",
            "backend/internal/modules/catalog/offer_search.go",
            "packages/api-client/src/validation/catalog.ts",
            "apps/customer/src/features/discovery/offer-search.ts",
        ):
            self.assertIn("catalogue-public", select([path]))

    def test_captain_earnings_selects_its_journey(self):
        for path in ("apps/captain/src/features/delivery/CaptainEarningsPanel.tsx",
                     "apps/operator/src/features/finance/CaptainPayPanel.tsx",
                     "apps/operator/src/features/finance/CaptainLegacyPayPanel.tsx",
                     "tests/journeys/contract/captain-legacy-pay/Resolve.request.yaml",
                     "backend/internal/modules/finance/captain_earnings.go",
                     "backend/database/migrations/00214_captain_earnings.sql",
                     "packages/api-client/src/operations/captain-earnings.ts",
                     "tests/journeys/support/captain-earnings-browser.cjs"):
            self.assertIn("captain-earnings", select([path]))

    def test_merchant_payout_selects_its_journey(self):
        for path in ("apps/merchant/src/features/agreements/MerchantPayoutPanel.tsx",
                     "apps/operator/src/features/finance/PayoutReviewPanel.tsx",
                     "backend/internal/modules/finance/synthetic_payouts.go",
                     "backend/database/migrations/00213_synthetic_merchant_payouts.sql",
                     "backend/database/tests/synthetic_merchant_payouts.sql",
                     "packages/api-client/src/validation/payouts.ts",
                     "tests/journeys/support/merchant-payout-browser.cjs"):
            self.assertIn("merchant-payout", select([path]))

    def test_customer_order_qualification_selects_its_journey(self):
        for path in ("apps/customer/src/features/account/OrderQualificationPanel.tsx",
                     "backend/internal/modules/commerce/order_qualification.go",
                     "tests/journeys/contract/order_qualification.py",
                     "tests/journeys/support/order-qualification-browser.cjs",
                     "tests/journeys/contract/order-qualification/Qualified customer.request.yaml"):
            self.assertIn("customer-order-qualification", select([path]))
        diff = ('@@ -1,0 +1,1 @@ "/me/order-qualification": {\n'
                '+ "get": {}\n')
        self.assertEqual(select(["backend/contracts/http/openapi.json"], openapi_diff=diff),
                         ("customer-order-qualification",))

    def test_wallet_confirmation_selects_its_journey(self):
        for path in ("apps/customer/src/features/account/WalletReceiptLookup.tsx",
                     "apps/customer/src/features/account/WalletChangePanel.tsx",
                     "packages/ui-expo/src/features/wallet-change/WalletChangePanel.tsx",
                     "apps/merchant/src/features/dashboard/MerchantAccountModals.tsx",
                     "apps/captain/src/features/delivery/CaptainScreen.tsx",
                     "backend/internal/modules/finance/captain_wallet_ownership.go",
                     "backend/database/migrations/00212_captain_wallet_ownership_change.sql",
                     "backend/database/tests/synthetic_captain_wallet_ownership_change.sql",
                     "tests/journeys/support/captain-wallet-ownership-browser.cjs",
                     "tests/journeys/contract/captain-wallet-ownership/Missing session.request.yaml",
                     "backend/internal/modules/finance/merchant_wallet_ownership.go",
                     "backend/database/migrations/00211_merchant_wallet_ownership_change.sql",
                     "backend/database/tests/synthetic_merchant_wallet_ownership_change.sql",
                     "tests/journeys/support/merchant-wallet-ownership-browser.cjs",
                     "tests/journeys/contract/merchant-wallet-ownership/Missing session.request.yaml",
                     "tests/journeys/support/wallet-ownership-browser.cjs",
                     "apps/operator/src/features/finance/WalletChangeReviewPanel.tsx",
                     "backend/internal/modules/finance/wallet_ownership.go",
                     "backend/database/migrations/00210_synthetic_wallet_ownership_change.sql",
                     "backend/internal/modules/finance/synthetic_topups.go",
                     "backend/cmd/synthetic-payment-provider/main.go",
                     "backend/database/migrations/00209_synthetic_wallet_confirmation.sql",
                     "tests/journeys/support/wallet-receipt-browser.cjs",
                     "tests/journeys/contract/wallet-confirmation/Operator replay.request.yaml"):
            self.assertIn("wallet-recovery", select([path]))

    def test_cash_confirmation_selects_its_journey(self):
        self.assertIn("platform-cash", select(["backend/database/migrations/00208_cash_checkout_confirmation.sql"]))

    def test_dispatch_safety_selects_its_journey(self):
        for path in ("apps/merchant/src/features/orders/BthwaniCaptainPicker.tsx",
                     "apps/captain/src/features/fleet/VehicleSafetyHoldsPanel.tsx",
                     "apps/operator/src/features/fleet/VehicleSafetyHoldsPanel.tsx",
                     "backend/database/migrations/00180_captain_board_targeted_flag.sql",
                     "backend/database/migrations/00181_store_withdrawn_delivery.sql",
                     "backend/database/migrations/00182_target_offer_retry_intent.sql",
                     "backend/database/migrations/00183_reoffer_requires_delivery.sql",
                     "tests/journeys/contract/dispatch-safety-browser.cjs"):
            self.assertIn("dispatch-safety", select([path]))

    def test_order_support_selects_support_journey(self):
        for path in ("backend/database/migrations/00173_operator_order_support.sql",
                     "backend/database/tests/operator_order_support.sql",
                     "apps/operator/src/features/orders/OrderSupportContext.tsx",
                     "tests/journeys/operator/order-monitor-browser.cjs"):
            self.assertIn("support", select([path]))

    def test_location_revocation_selects_tracking_journey(self):
        for path in ("backend/database/migrations/00204_location_session_revocation.sql",
                     "backend/database/migrations/00205_location_revocation_bound.sql",
                     "backend/database/tests/location_revocation_bound.sql",
                     "backend/database/tests/location_session_revocation.sql",
                     "apps/captain/src/features/delivery/stop-location.ts"):
            self.assertIn("live-location", select([path]))

    def test_parcel_expiry_selects_mobility_journey(self):
        for path in ("backend/database/migrations/00165_parcel_quote_expiry.sql",
                     "backend/database/migrations/00196_parcel_quote_eligibility.sql",
                     "backend/database/migrations/00197_ride_service_eligibility.sql",
                     "backend/database/migrations/00198_parcel_delivery_exceptions.sql",
                     "backend/database/migrations/00199_operator_parcel_exception_resolution.sql",
                     "backend/database/migrations/00200_parcel_payload_attributes.sql",
                     "backend/database/migrations/00201_parcel_access_and_pins.sql",
                     "backend/database/migrations/00202_ride_access_and_pins.sql",
                     "backend/database/tests/parcel_quote_expiry.sql",
                     "backend/database/tests/ride_service_eligibility.sql",
                     "backend/database/tests/parcel_delivery_exceptions.sql",
                     "backend/database/tests/operator_parcel_exception_resolution.sql",
                     "backend/database/tests/parcel_payload_attributes.sql",
                     "backend/database/tests/parcel_access_and_pins.sql",
                     "backend/database/tests/ride_access_and_pins.sql",
                     "packages/api-client/src/parcel-quote-time.ts"):
            self.assertEqual(select([path]), ("mobility-logistics",))

    def test_unmatched_migration_keeps_full_coverage(self):
        self.assertEqual(
            select(["backend/database/migrations/00999_new_unknown_domain.sql"]),
            select(None),
        )

    def test_openapi_diff_narrows_to_known_domain_and_falls_back_on_shared(self):
        parcel_diff = (
            "diff --git a/backend/contracts/http/openapi.json b/backend/contracts/http/openapi.json\n"
            "@@ -40551,0 +40552,5 @@ \"ParcelRequest\": {\n"
            "+ \"pickupAccessNote\": { \"type\": \"string\" }\n"
        )
        self.assertEqual(
            select(["backend/contracts/http/openapi.json"], openapi_diff=parcel_diff),
            ("mobility-logistics",),
        )
        ambiguous_diff = (
            "@@ -10,0 +11,1 @@ \"Session\": {\n"
            "+ \"foo\": { \"type\": \"string\" }\n"
        )
        self.assertEqual(
            select(["backend/contracts/http/openapi.json"], openapi_diff=ambiguous_diff),
            select(None),
        )

    def test_coupon_schedule_selects_its_journey(self):
        for path in ("backend/database/migrations/00168_coupon_schedule_correction.sql",
                     "backend/database/tests/coupon_schedule_correction.sql",
                     "apps/merchant/src/features/promotions/CouponScheduleEditor.tsx"):
            self.assertEqual(select([path]), ("commerce-admin-foundations",))

    def test_agreement_preview_selects_its_journey(self):
        self.assertEqual(select(["backend/database/migrations/00124_synthetic_agreement_preview.sql"]),
                         ("agreement-preview",))

    def test_captain_maintenance_selects_its_journey(self):
        for path in ("apps/captain/src/features/fleet/MaintenanceReminder.tsx",
                     "apps/captain/src/features/fleet/MaintenanceDueNotice.tsx",
                     "apps/captain/src/features/fleet/maintenance-date.ts",
                     "backend/database/migrations/00161_captain_maintenance_reminder.sql",
                     "backend/internal/modules/fulfillment/captain_maintenance_reminder.go"):
            self.assertEqual(select([path]), ("captain-maintenance",))
        self.assertEqual(select(["packages/api-client/src/operations/captain-maintenance-reminder.ts"]), select(None))

    def test_purchase_lots_select_stock_journey(self):
        for path in ("backend/database/migrations/00162_purchase_lot_trace.sql",
                     "backend/database/migrations/00163_purchase_lot_location_identity.sql",
                     "backend/database/tests/purchase_lot_branch.sql",
                     "backend/database/migrations/00164_purchase_order_cancellation.sql",
                     "backend/database/migrations/00166_purchase_batch_cancellations.sql",
                     "backend/database/tests/purchase_batch_cancellations.sql",
                     "backend/database/migrations/00167_purchase_delivery_rejections.sql",
                     "backend/database/tests/purchase_delivery_rejections.sql",
                     "backend/database/tests/purchase_order_cancellation.sql",
                     "backend/database/tests/purchase_lot_trace.sql",
                     "backend/internal/modules/catalog/purchase_lots.go",
                     "tests/journeys/catalogue/purchase-orders-browser.cjs"):
            self.assertEqual(select([path]), ("stock-transfer",))

    def test_vehicle_fuel_selects_its_journey(self):
        for path in ("apps/operator/src/features/fleet/VehicleFuelPanel.tsx",
                     "backend/database/migrations/00158_vehicle_fuel_reports.sql",
                     "backend/internal/modules/fulfillment/vehicle_fuel.go"):
            self.assertEqual(select([path]), ("vehicle-fuel",))
        self.assertIn("captain-maintenance", select(["apps/captain/src/features/fleet/VehiclePanel.tsx"]))
        self.assertIn("vehicle-fuel", select(["apps/operator/src/features/fleet/FleetPanel.tsx"]))

    def test_narrow_owners_do_not_schedule_other_journeys(self):
        for path in ("backend/database/migrations/00238_expiry_transfer_allocation.sql",
                     "backend/database/tests/expiry_transfer_allocation.sql"):
            self.assertEqual(select([path]), ("stock-transfer",))
        self.assertEqual(select(["apps/operator/src/features/catalog/CatalogueImport.tsx"]), ("shared-catalogue",))
        self.assertEqual(select(["apps/merchant/src/features/catalog/share-offers.native.ts"]), ("shared-catalogue",))
        self.assertEqual(select(["apps/merchant/src/features/catalog/catalog-list.ts"]), ("shared-catalogue",))
        for path in ("backend/database/migrations/00237_fixed_sale_packs.sql",
                     "backend/database/tests/fixed_sale_packs.sql",
                     "backend/internal/modules/catalog/bundle_availability.go",
                     "backend/database/migrations/00185_bundle_availability_preview.sql",
                     "backend/database/tests/bundle_availability_preview.sql",
                     "backend/internal/modules/catalog/bundle_recipes.go",
                     "backend/database/migrations/00186_store_bundle_recipes.sql",
                     "backend/database/tests/store_bundle_recipes.sql",
                     "backend/internal/modules/catalog/bundle_publication.go",
                     "backend/database/migrations/00187_publish_bundle_recipes.sql",
                     "backend/database/tests/published_bundle_recipes.sql"):
            self.assertEqual(select([path]), ("shared-catalogue",))
        self.assertEqual(select(["apps/merchant/src/features/dashboard/MerchantHeader.tsx"]), ("store-appearance","wallet-recovery"))
        self.assertEqual(select(["apps/merchant/src/features/catalog/useMerchantCatalog.ts"]), ("shared-catalogue", "stock-transfer"))
        self.assertEqual(select(["backend/internal/modules/finance/return_payment_evidence.go"]), ("return-payment-evidence",))
        self.assertEqual(select(["apps/merchant/src/features/inventory/stock-transfer-slot.ts"]), ("stock-transfer",))
        self.assertEqual(select(["backend/internal/modules/commerce/order_page.go"]), ("after-delivery-review", "order-history-browser", "customer-order-history-search"))
        self.assertEqual(select(["backend/internal/modules/commerce/store_performance.go"]), ("order-history-browser",))
        self.assertEqual(select(["apps/merchant/src/features/dashboard/StorePerformance.tsx"]), ("order-history-browser", "measured-quantity"))
        self.assertEqual(select(["backend/database/migrations/00106_store_performance.sql"]), ("order-history-browser",))
        self.assertEqual(select(["tests/journeys/merchant-store-access/navigation-browser.cjs"]), ("order-history-browser",))
        self.assertEqual(select(["backend/internal/platform/logging/readme.txt"]), ())

    def test_cash_readback_selects_order_history(self):
        self.assertEqual(select(["backend/database/migrations/00123_customer_cash_payment_readback.sql"]),
                         ("order-history-browser",))

    def test_coupon_arithmetic_selects_its_consumer_journey(self):
        self.assertEqual(select(["backend/database/migrations/00122_exact_coupon_percentage.sql"]),
                         ("commerce-admin-foundations",))

    def test_appearance_selects_only_its_owned_runtime_journey(self):
        for change in ("apps/operator/src/features/appearance/AppearanceEditor.tsx",
                       "backend/internal/modules/appearance/appearance.go",
                       "backend/database/migrations/00102_application_appearance.sql",
                       "tests/journeys/application-appearance/browser.cjs"):
            with self.subTest(change=change):
                self.assertEqual(select([change]), ("store-appearance",))

    def test_marketplace_visibility_selects_its_runtime_journey(self):
        for change in ("backend/internal/modules/merchants/marketplace_consent.go",
                       "backend/database/migrations/00240_marketplace_consent.sql",
                       "backend/database/migrations/00241_marketplace_banner_visibility.sql",
                       "backend/database/tests/marketplace_consent.sql",
                       "tests/journeys/merchant-store-access/qualification/marketplace-consent-browser.cjs"):
            with self.subTest(change=change):
                self.assertEqual(select([change]), ("marketplace-consent",))

    def test_store_search_indexing_selects_its_owners(self):
        for path in ("apps/merchant/src/features/stores/StorePublicationConsentPanel.tsx",
                     "backend/internal/modules/merchants/search_indexing.go",
                     "backend/database/migrations/00313_store_search_indexing.sql",
                     "backend/internal/web/customerstore/page.go",
                     "apps/customer/src/features/discovery/StoreMetadata.web.tsx"):
            self.assertIn("store-index-html", select([path]))
        self.assertIn("marketplace-consent", select(["apps/merchant/src/features/stores/StorePublicationConsentPanel.tsx"]))

    def test_store_next_opening_selects_customer_detail_journey(self):
        for path in ("backend/database/migrations/00242_store_next_opening.sql",
                     "backend/internal/modules/merchants/internal/queries/query.sql",
                     "apps/customer/src/features/stores/NextOpening.tsx",
                     "tests/journeys/stores/next-opening.test.cjs",
                     "packages/api-client/src/validation/stores.ts"):
            self.assertIn("marketplace-consent", select([path]))

    def test_support_discovery_and_account_owners_select_real_journeys(self):
        self.assertIn("live-location", select(["apps/customer/src/features/orders/LiveDeliveryLocation.tsx"]))
        self.assertEqual(select(["backend/internal/modules/fulfillment/live_location.go"]), ("live-location",))
        self.assertEqual(select(["apps/operator/src/features/support/SupportPanel.tsx"]), ("support",))
        self.assertEqual(select(["apps/customer/src/features/discovery/FavoriteStores.tsx"]), ("favorites",))
        self.assertEqual(select(["backend/cmd/api/main.go"]), ("mission-history", "account-security", "account-recovery"))
        self.assertIn("mission-history", select(["apps/captain/src/features/delivery/MissionHistory.tsx"]))
        self.assertEqual(select(["apps/captain/src/features/delivery/mission-directions.ts"]), ("mission-history",))
        self.assertEqual(select(["apps/captain/src/features/delivery/mission-history-search.ts"]), ("mission-history",))
        self.assertEqual(select(["backend/internal/modules/discovery/module.go"]), ("after-delivery-review", "favorites"))

    def test_returns_and_shared_inputs(self):
        self.assertEqual(
            select(["backend/internal/modules/commerce/return_inspections.go"]),
            ("after-delivery-review", "return-payment-evidence"),
        )
        for changed in (None, ["backend/contracts/http/openapi.json"],
                        ["tests/journeys/merchant-store-access/qualification/verify_dev.py"]):
            with self.subTest(changed=changed):
                self.assertEqual(select(changed), (
                    "store-index-html", "merchant-order-attention", "marketplace-consent", "branch-bundle", "shipment-unit", "replenishment", "captain-earnings", "merchant-payout", "customer-order-qualification", "dispatch-safety", "vehicle-registry", "vehicle-fuel", "captain-maintenance", "agreement-preview", "operator-store-navigation", "draft-restore", "mission-history", "live-location", "shared-catalogue", "store-appearance", "after-delivery-review", "return-payment-evidence", "stock-transfer", "order-history-browser",
                    "support", "favorites", "commerce-admin-foundations", "mobility-logistics", "stock-count", "catalogue-public", "embedded-preview", "marketing-campaigns", "platform-cash", "ledger-reconciliation", "settlement", "wallet-recovery", "merchant-agreement", "account-security", "account-recovery", "enterprise-services", "parcel-policy",
                    "customer-order-action-recovery", "vehicle-assignment", "commission-policy", "inspected-refund", "partial-inspected-refund", "multiline-inspected-refund", "coupon-inspected-refund", "measured-quantity", "measured-procurement", "store-agreement-gap", "shopping-attention", "operator-expired-offer-attention", "customer-order-history-search"))

    def test_shopping_attention_selects_its_browser_and_contract(self):
        for path in ("apps/operator/src/features/dashboard/ShoppingAttention.tsx",
                     "backend/internal/modules/finance/shopping_evidence.go",
                     "backend/database/migrations/00310_shopping_policy_attention.sql",
                     "backend/database/tests/shopping_groups.sql",
                     "tests/journeys/shopping-groups/browser.cjs"):
            with self.subTest(path=path):
                self.assertIn("shopping-attention", select([path]))
        self.assertTrue(ci_plan(("shopping-attention",), 1, False)["journey_shards"][0]["postman"])

    def test_merchant_order_attention_selects_its_browser(self):
        for path in ("apps/merchant/src/features/orders/StoreOrderAttentionPanel.tsx",
                     "apps/merchant/src/features/orders/OrdersPanel.tsx",
                     "apps/merchant/src/features/orders/useMerchantOrders.ts",
                     "apps/merchant/src/features/dashboard/MerchantWorkspace.tsx",
                     "apps/merchant/src/features/dashboard/useStoreOrderSummary.ts",
                     "backend/internal/modules/commerce/store_order_attention.go",
                     "backend/database/migrations/00309_merchant_order_attention.sql",
                     "backend/database/tests/store_order_attention.sql",
                     "packages/api-client/src/validation/store-order-attention.ts",
                     "tests/journeys/navigation/merchant-priority-browser.cjs"):
            with self.subTest(path=path):
                self.assertIn("merchant-order-attention", select([path]))

        self.assertTrue(ci_plan(("merchant-order-attention",), 1, False)["journey_shards"][0]["postman"])

    def test_account_recovery_owners_select_recovery(self):
        for path in ("infra/dev/identity/kratos.json", "infra/dev/identity/mail-sink.go",
                     "infra/dev/gateway/main.go", "packages/api-client/src/operations/account-recovery.ts",
                     "packages/ui-expo/src/features/account-recovery/AccountRecovery.tsx",
                     "tests/journeys/support/recovery-browser.cjs"):
            self.assertIn("account-recovery", select([path]))

    def test_independent_trip_and_parcel_owners_select_their_http_workspace(self):
        for path in ("backend/internal/modules/mobility/rides.go",
                     "apps/customer/src/features/addresses/ServiceAddressChoices.tsx",
                     "apps/captain/src/features/delivery/transport-directions.ts",
                     "backend/database/migrations/00113_parcel_request_identity.sql",
                     "backend/database/migrations/00114_parcel_submission_readback.sql",
                     "backend/database/migrations/00192_parcel_delivery_proof.sql",
                     "backend/database/migrations/00193_parcel_custody_revision.sql",
                     "backend/database/migrations/00194_parcel_service_eligibility.sql",
                     "backend/database/migrations/00195_parcel_offer_eligibility.sql",
                     "backend/database/tests/parcel_service_eligibility.sql",
                     "backend/database/tests/parcel_delivery_proof.sql",
                     "apps/customer/src/features/logistics/parcel-checkpoint.ts",
                     "backend/database/migrations/00138_captain_transport_availability.sql",
                     "backend/database/tests/captain_transport_availability.sql",
                     "tests/journeys/mobility/ride-browser.cjs"):
            with self.subTest(path=path):
                self.assertEqual(select([path]), ("mobility-logistics",))

    def test_coupon_staff_and_vehicle_inputs_select_the_owner_workspace(self):
        for path in ("backend/internal/modules/promotions/coupons.go",
                     "apps/merchant/src/features/staff/StoreStaffPanel.tsx",
                     "apps/customer/src/features/checkout/CouponPreview.tsx",
                     "tests/journeys/commerce-admin/foundations-browser.cjs"):
            with self.subTest(path=path):
                self.assertEqual(select([path]), ("commerce-admin-foundations",))

    def test_operator_store_search_selects_its_own_journey(self):
        self.assertEqual(select(["apps/operator/src/ui/navigation-search.ts"]), ("operator-store-navigation",))

    def test_platform_analytics_selects_the_operator_window_journey(self):
        for path in ("apps/operator/src/features/analytics/PlatformAnalyticsPanel.tsx",
                     "backend/internal/modules/commerce/operator_analytics.go",
                     "backend/database/migrations/00107_operator_platform_analytics.sql"):
            with self.subTest(path=path):
                self.assertEqual(select([path]), ("operator-store-navigation",))

    def test_moved_responsibilities_keep_browser_coverage(self):
        self.assertEqual(select(["backend/internal/modules/commerce/order_commands.go"]),
                         ("after-delivery-review", "order-history-browser"))
        self.assertEqual(select(["apps/merchant/src/features/orders/useMerchantOrders.ts"]),
                         ("merchant-order-attention", "after-delivery-review", "order-history-browser"))
        self.assertIn("stock-transfer", select(["apps/merchant/src/features/catalog/useMerchantCatalog.ts"]))
        self.assertEqual(select(["packages/api-client/src/operations/checkout.ts"]), select(None))
        self.assertEqual(select(["apps/customer/src/features/checkout/CartReview.tsx"]), select(None))
        self.assertEqual(select(["packages/api-client/src/validation/identity.ts"]), select(None))

    def test_stock_count_receiving_and_public_catalogue_have_owners(self):
        for path in ("backend/database/migrations/00239_comparable_pack_prices.sql",
                     "backend/database/tests/comparable_pack_prices.sql",
                     "tests/journeys/catalogue/comparable-pack-browser.cjs"):
            self.assertIn("catalogue-public", select([path]))
        for path, journey in (
            ("backend/internal/modules/catalog/stock_count.go", "stock-count"),
            ("backend/internal/modules/catalog/stock_receipt.go", "stock-count"),
            ("tests/journeys/catalogue/branch-count-browser.cjs", "stock-count"),
            ("tests/journeys/catalogue/stock-receiving-browser.cjs", "stock-count"),
            ("tests/journeys/catalogue/customer-pages-browser.cjs", "catalogue-public"),
            ("backend/internal/modules/catalog/gtin.go", "catalogue-public"),
        ):
            with self.subTest(path=path):
                self.assertIn(journey, select([path]))

    def test_embedded_preview_layouts_select_isolation_journey(self):
        for path in ("apps/merchant/src/app/_layout.tsx", "apps/captain/src/app/_layout.tsx",
                     "apps/customer/src/app/_layout.tsx", "apps/operator/src/main.tsx",
                     "tests/journeys/application-appearance/embedded-browser.cjs"):
            self.assertIn("embedded-preview", select([path]))

    def test_marketing_and_content_select_own_journey(self):
        for path in ("apps/merchant/src/features/promotions/MarketingWorkspace.tsx",
                     "apps/operator/src/features/content/BannersPanel.tsx",
                     "backend/internal/modules/promotions/campaigns.go",
                     "backend/internal/modules/promotions/public_campaigns.go",
                     "backend/database/migrations/00246_public_campaign_details.sql",
                     "apps/customer/src/features/discovery/MarketingCampaigns.tsx",
                     "tests/journeys/marketing/live-browser.cjs"):
            self.assertIn("marketing-campaigns", select([path]))
        self.assertIn("marketing-campaigns", select(["apps/customer/src/features/discovery/usePublicCampaignFeed.ts"]))
        self.assertIn("marketing-campaigns", select(["backend/database/migrations/00311_campaign_evidence.sql"]))
        self.assertIn("marketing-campaigns", select(["backend/database/migrations/00270_campaign_card_expiry.sql"]))
        self.assertIn("marketing-campaigns", select(["backend/database/tests/campaign_card_expiry.sql"]))

    def test_financial_journeys_are_selected_by_their_actual_owners(self):
        for path, journey in (
            ("apps/captain/src/features/delivery/CodCustodyPanel.tsx", "platform-cash"),
            ("apps/operator/src/features/finance/CodCustodyPanel.tsx", "platform-cash"),
            ("apps/operator/src/features/finance/AccountReconciliationPanel.tsx", "ledger-reconciliation"),
            ("apps/operator/src/features/finance/EntryReconciliationPanel.tsx", "ledger-reconciliation"),
            ("apps/operator/src/features/finance/LedgerOverviewPanel.tsx", "settlement"),
            ("apps/operator/src/features/finance/WalletCreditPanel.tsx", "wallet-recovery"),
            ("tests/journeys/merchant-agreements/agreement-browser.cjs", "merchant-agreement"),
        ):
            with self.subTest(path=path):
                self.assertIn(journey, select([path]))

    def test_pr_cli_uses_the_exact_base_and_prints_only_owned_modes(self):
        base = "a" * 40
        result = StringIO()
        with patch("runtime_journeys.subprocess.check_output", return_value=b"apps/merchant/src/features/inventory/StockTransferPanel.tsx\0") as diff:
            with redirect_stdout(result):
                main(["--base", base])
            diff.assert_called_once_with(["git", "diff", "--name-only", "-z", base + "...HEAD"])
        self.assertEqual(result.getvalue(), "stock-transfer\n")
        with redirect_stderr(StringIO()), self.assertRaises(SystemExit):
            main(["--base", "main"])

    def test_sharding_partitions_all_selected_journeys_without_drops_or_duplicates(self):
        all_journeys = select(None)
        shards = shard(all_journeys, 3)
        self.assertEqual(len(shards), 3)
        self.assertEqual([item["index"] for item in shards], [0, 1, 2])
        combined = [name for item in shards for name in item["journeys"].split(",")]
        self.assertEqual(len(combined), len(all_journeys))
        self.assertEqual(set(combined), set(all_journeys))
        for item in shards:
            expected = len(all_journeys[item["index"]::3])
            self.assertEqual(len(item["journeys"].split(",")), expected)
        self.assertEqual(shard((), 3), [])
        self.assertEqual(shard(("support",), 3), [{"index": 0, "journeys": "support"}])
        self.assertEqual(
            shard(("support", "favorites"), 3),
            [{"index": 0, "journeys": "support"}, {"index": 1, "journeys": "favorites"}],
        )
        with self.assertRaises(ValueError):
            shard(("support",), 0)

    def test_local_device_tools_never_schedule_unrelated_product_runtime(self):
        from runtime_journeys import product_scope
        base = "c" * 40
        for path in ("infra/dev/android.py", "infra/dev/android-journey.py", "infra/dev/check-android-runtime.py", "infra/dev/check-eas-archive.py", "infra/dev/test_android_journey.py"):
            with self.subTest(path=path):
                plan = product_scope("pull_request", "full", [path], base)
                self.assertEqual({key for key, value in plan.items() if key.startswith("run_") and value is True}, {"run_tooling"})
                self.assertEqual(plan["journey_shards"], [])
        plan = product_scope("pull_request", "full", ["infra/dev/android.py", "apps/operator/src/features/policies/CommissionPolicyPanel.tsx"], base)
        self.assertEqual(plan["focused_journeys"], "commission-policy")
        self.assertTrue(plan["run_tooling"])
        self.assertFalse(plan["run_backend"] or plan["run_database"])

    def test_manual_evidence_driver_changes_do_not_run_unrelated_product_journeys(self):
        from runtime_journeys import product_scope
        base = "b" * 40
        plan = product_scope("pull_request", "full", ["tests/journeys/navigation/merchant-intake-lifecycle.cjs"], base)
        self.assertEqual({key for key, value in plan.items() if key.startswith("run_") and value is True}, {"run_frontend", "run_fast_check_only"})
        self.assertEqual(plan["journey_shards"], [])

    def test_known_leaf_owners_do_not_expand_to_unrelated_journeys(self):
        self.assertEqual(select(["apps/customer/src/features/stores/MeasuredOffers.tsx"]), ("measured-quantity",))
        self.assertEqual(select(["apps/customer/src/features/stores/RecoveryPickup.tsx"]), ("measured-quantity",))
        self.assertEqual(select(["apps/merchant/src/features/agreements/StoreAgreementReadiness.tsx"]), ("merchant-agreement", "store-agreement-gap"))
        for path in ("apps/customer/src/features/stores/StoreExperience.tsx", "apps/customer/src/features/stores/UnknownNewSharedComponent.tsx", "apps/merchant/src/features/agreements/AgreementPanel.tsx"):
            with self.subTest(path=path):
                self.assertEqual(select([path]), select(None))

    def test_github_scope_classifies_existing_product_owners_without_skipping_gates(self):
        from runtime_journeys import product_scope
        base = "d" * 40
        def flags(paths):
            return product_scope("pull_request", "full", paths, base)
        fast = flags(["infra/dev/check-fast.test.cjs"])
        self.assertEqual({key for key, value in fast.items() if key.startswith("run_") and value is True},
                         {"run_frontend", "run_fast_check_only"})
        browser = flags(["tests/journeys/delivery/delivery-browser.cjs"])
        self.assertEqual({key for key, value in browser.items() if key.startswith("run_") and value is True},
                         {"run_runtime", "run_browser"})
        frontend = flags(["apps/operator/src/features/policies/CommissionPolicyPanel.tsx"])
        self.assertFalse(frontend["run_postman"])
        self.assertEqual(frontend["focused_journeys"], "commission-policy")
        self.assertTrue(frontend["journey_shards"][0]["postman"])
        backend = flags(["backend/internal/modules/finance/commissions.go"])
        self.assertTrue(backend["run_backend"] and backend["run_runtime"] and backend["run_browser"] and backend["run_postman"])
        self.assertFalse(backend["run_frontend"] or backend["run_database"])
        for paths in ([], ["infra/dev/runtime_journeys.py"], ["backend/contracts/http/openapi.json"]):
            full = flags(paths)
            self.assertTrue(all(full[key] for key in ("run_backend", "run_database", "run_frontend", "run_runtime", "run_postman", "run_browser")))

    def test_manual_product_scopes_are_not_promoted_to_full_acceptance(self):
        from runtime_journeys import product_scope
        expectations = {
            "backend": {"run_backend"}, "database": {"run_database"},
            "frontend": {"run_frontend"}, "typecheck": {"run_typecheck_only"},
            "postman": {"run_runtime", "run_postman"}, "browser": {"run_runtime", "run_browser"},
            "integration": {"run_runtime", "run_browser", "run_postman"},
        }
        for name, expected in expectations.items():
            with self.subTest(scope=name):
                plan = product_scope("workflow_dispatch", name, None, "")
                self.assertEqual({key for key, value in plan.items() if key.startswith("run_") and value is True}, expected)
        for event in ("push", "workflow_dispatch"):
            plan = product_scope(event, "full", None, "")
            self.assertTrue(all(plan[key] for key in ("run_backend", "run_database", "run_frontend", "run_runtime", "run_postman", "run_browser")))
        with self.assertRaises(ValueError):
            product_scope("workflow_dispatch", "unknown", None, "")

    def test_github_scope_cli_reads_candidate_diff_once(self):
        base, head = "a" * 40, "b" * 40
        result = StringIO()
        with patch.dict("os.environ", {"EVENT_NAME":"pull_request", "INPUT_SCOPE":"full", "PR_BASE":base, "HEAD_SHA":head}):
            with patch("runtime_journeys.subprocess.check_output",return_value=b"apps/operator/src/features/policies/CommissionPolicyPanel.tsx\0") as diff:
                with redirect_stdout(result):
                    main(["--github-scope"])
                diff.assert_called_once_with(["git", "diff", "--name-only", "-z", base+"..."+head])
        outputs = dict(line.split("=", 1) for line in result.getvalue().splitlines())
        self.assertEqual(outputs["run_postman"], "false")
        self.assertEqual(outputs["focused_journeys"], "commission-policy")
        self.assertEqual(json.loads(outputs["journey_shards"]),[{"index":0,"journeys":"commission-policy","postman":True}])

    def test_scope_avoids_contract_diff_when_shared_changes_already_select_all(self):
        from runtime_journeys import changed_inputs
        base = "a" * 40
        blob = b"infra/dev/runtime_journeys.py\0backend/contracts/http/openapi.json\0"
        with patch("runtime_journeys.subprocess.check_output", return_value=blob) as diff:
            paths, contract = changed_inputs(base)
            diff.assert_called_once_with(["git", "diff", "--name-only", "-z", base+"...HEAD"])
        self.assertIsNone(contract)
        self.assertEqual(select(paths, contract), select(None))

    def test_ci_plan_resolves_postman_once_for_selected_shards(self):
        base = "c" * 40
        paths = (b"apps/operator/src/features/policies/CommissionPolicyPanel.tsx\0"
                 b"apps/customer/src/features/discovery/FavoriteStores.tsx\0")
        for global_postman in (False, True):
            with self.subTest(global_postman=global_postman):
                output = StringIO()
                with patch("runtime_journeys.subprocess.check_output", return_value=paths) as diff:
                    with redirect_stdout(output):
                        main(["--base", base, "--shards", "3", "--postman", str(global_postman).lower()])
                    diff.assert_called_once()
                plan = json.loads(output.getvalue())
                self.assertEqual(plan["focused_journeys"], "favorites commission-policy")
                self.assertEqual(plan["journey_shards"], [
                    {"index": 0, "journeys": "favorites", "postman": global_postman},
                    {"index": 1, "journeys": "commission-policy", "postman": True},
                ])

    def test_ci_plan_preserves_empty_shards(self):
        self.assertEqual(ci_plan((), 3, True), {"focused_journeys": "", "journey_shards": []})
        self.assertEqual(ci_plan((), 3, False), {"focused_journeys": "", "journey_shards": []})

    def test_shards_cli_emits_compact_json_matrix(self):
        base = "b" * 40
        result = StringIO()
        payload = b"apps/operator/src/features/support/SupportPanel.tsx\0apps/customer/src/features/discovery/FavoriteStores.tsx\0"
        with patch("runtime_journeys.subprocess.check_output", return_value=payload):
            with redirect_stdout(result):
                main(["--base", base, "--shards", "3"])
        self.assertEqual(
            json.loads(result.getvalue()),
            {"focused_journeys": "support favorites", "journey_shards": [
                {"index": 0, "journeys": "support", "postman": False},
                {"index": 1, "journeys": "favorites", "postman": False}]},
        )
        with redirect_stderr(StringIO()), self.assertRaises(SystemExit):
            main(["--shards", "-1"])
