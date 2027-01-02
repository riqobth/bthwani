-- name: ReconcileSyntheticTopup :one
SELECT finance.reconcile_synthetic_topup(sqlc.arg(operator_subject)::uuid,sqlc.arg(provider)::text,
 sqlc.arg(transfer_ref)::uuid,sqlc.arg(wallet_ref)::uuid,sqlc.arg(outcome)::text,
 sqlc.arg(currency)::text,sqlc.arg(gross)::bigint,sqlc.arg(fee)::bigint,sqlc.arg(net)::bigint)::jsonb AS receipt;

-- name: CustomerSyntheticTopup :one
SELECT finance.customer_synthetic_topup(sqlc.arg(subject)::uuid,sqlc.arg(provider)::text,
 sqlc.arg(transfer_ref)::uuid)::jsonb AS receipt;

-- name: HoldOrderPaymentFenced :one
SELECT finance.hold_order_payment_fenced(sqlc.arg(subject)::uuid, sqlc.arg(target_order)::bigint,
 sqlc.arg(request_key)::uuid, sqlc.arg(expected_revision)::bigint, sqlc.arg(expected_amount)::bigint,
 sqlc.arg(expected_currency)::text)::bigint AS entry_id;

-- name: ReadActiveOrderPayment :one
SELECT finance.read_active_order_payment(sqlc.arg(subject)::uuid, sqlc.arg(target_order)::bigint,
 sqlc.arg(request_key)::uuid)::bigint AS entry_id;

-- name: ReadOrderPaymentAttempt :one
SELECT finance.read_order_payment_attempt(sqlc.arg(subject)::uuid, sqlc.arg(target_order)::bigint,
 sqlc.arg(request_key)::uuid)::jsonb AS receipt;

-- name: ReleaseOrderHold :one
SELECT finance.release_order_hold(sqlc.arg(subject)::uuid, sqlc.arg(target_order)::bigint)::bigint AS entry_id;

-- name: SettleCompletedOrder :one
SELECT finance.settle_completed_order(sqlc.arg(subject)::uuid, sqlc.arg(target_store)::bigint,
 sqlc.arg(target_order)::bigint, sqlc.arg(commission_bps)::integer)::bigint AS entry_id;

-- name: GetLedgerEntrySummary :one
SELECT entry_id, reference_type, reference_id, currency, amount_minor
FROM finance.entry_summaries WHERE entry_id = $1;

-- name: ListCustomerWallets :many
SELECT account_id, currency, balance_minor
FROM finance.customer_wallets WHERE provider_subject = $1 ORDER BY currency;

-- name: ListMerchantWallets :many
SELECT merchant_id, account_id, currency, balance_minor
FROM finance.merchant_wallets WHERE provider_subject = $1 ORDER BY currency;

-- name: ListOperatorLedgerAccounts :many
SELECT id, owner_type, owner_id, account_kind, currency, balance_minor
FROM finance.operator_accounts
ORDER BY id;

-- name: ListOperatorLedgerEntries :many
SELECT entry_id, reference_type, reference_id, currency, amount_minor
FROM finance.entry_summaries
ORDER BY entry_id DESC
LIMIT 100;

-- name: ListOperatorStoreCommissionPolicies :one
SELECT finance.list_operator_store_commission_policies(sqlc.arg(subject)::uuid)::jsonb AS policies;

-- name: SetStoreCommissionPolicy :one
SELECT finance.set_store_commission_policy(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(bps)::integer,sqlc.arg(expected_revision)::bigint,sqlc.arg(request_id)::uuid)::jsonb AS receipt;

-- name: ListUnsettledOrders :many
SELECT order_id, store_id, currency, total_minor, commission_bps
FROM finance.operator_unsettled_orders
ORDER BY order_id;

-- name: SettleOrderByPolicy :one
SELECT finance.settle_order_by_policy(sqlc.arg(operator_subject)::uuid, sqlc.arg(target_order)::bigint)::bigint AS entry_id;

-- name: ListMerchantAgreementVersions :one
SELECT finance.list_merchant_agreement_versions(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint)::jsonb AS versions;

-- name: ConsentMerchantAgreementVersion :one
SELECT finance.consent_merchant_agreement_version(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,sqlc.arg(target_version)::uuid)::uuid AS evidence_ref;

-- name: ReadOrderSettlement :one
SELECT finance.read_order_settlement(sqlc.arg(operator_subject)::uuid,sqlc.arg(target_order)::bigint)::jsonb AS receipt;

-- name: ReadReturnPaymentEvidence :one
SELECT finance.read_return_payment_evidence_page(sqlc.arg(subject)::uuid,
 sqlc.narg(before_order)::bigint,sqlc.narg(before_item)::bigint,sqlc.arg(include_attestation)::boolean)::jsonb AS page;

-- name: ReadReturnPaymentEvidenceWithCoupons :one
SELECT finance.read_return_payment_evidence_with_coupons(sqlc.arg(subject)::uuid,
 sqlc.narg(before_order)::bigint,sqlc.narg(before_item)::bigint,sqlc.arg(include_attestation)::boolean)::jsonb AS page;

-- name: AttestReturnEvidence :one
SELECT finance.attest_return_coupon_evidence(sqlc.arg(subject)::uuid,sqlc.arg(target_order)::bigint,
 sqlc.arg(target_item)::bigint,sqlc.arg(expected_version)::text,sqlc.arg(coupon_reviewed)::boolean)::jsonb AS receipt;

-- name: ListCaptainCodCustody :one
SELECT finance.list_captain_cod_custody(sqlc.arg(subject)::uuid)::jsonb AS result;

-- name: ListOperatorCodCustody :one
SELECT finance.list_operator_cod_custody(sqlc.arg(operator_subject)::uuid)::jsonb AS result;

-- name: SettleCodHandover :one
SELECT finance.settle_cod_handover(sqlc.arg(operator_subject)::uuid,sqlc.arg(target_order)::bigint,
 sqlc.arg(request_key)::uuid)::jsonb AS result;

-- name: PreviewOperatorAgreements :one
SELECT finance.preview_operator_agreements(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,sqlc.arg(sample_minor)::bigint)::jsonb AS preview;

-- name: CustomerCheckoutCashAvailable :one
SELECT coalesce(finance.customer_checkout_cash_available(sqlc.arg(target_store)::bigint,sqlc.arg(curr)::text)::integer,-1)::integer AS availability;

-- name: OperatorLedgerAccountReconciliation :one
SELECT finance.operator_account_reconciliation(sqlc.arg(subject)::uuid,sqlc.arg(target_account)::bigint)::jsonb AS result;

-- name: OperatorDeliveryFunding :one
SELECT finance.operator_delivery_funding(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,sqlc.arg(curr)::text)::jsonb AS result;

-- name: OwnerDeliveryFunding :one
SELECT finance.owner_delivery_funding(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,sqlc.arg(curr)::text)::jsonb AS result;

-- name: ProposeDeliveryFunding :one
SELECT finance.propose_delivery_funding(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,sqlc.arg(curr)::text,
 sqlc.arg(request_key)::uuid,sqlc.narg(previous)::uuid,sqlc.arg(sponsor_kind)::text)::jsonb AS result;

-- name: ConsentDeliveryFunding :one
SELECT finance.consent_delivery_funding(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,sqlc.arg(version)::uuid)::jsonb AS result;

-- name: ActivateDeliveryFunding :one
SELECT finance.activate_delivery_funding(sqlc.arg(subject)::uuid,sqlc.arg(version)::uuid,sqlc.arg(request_key)::uuid)::jsonb AS result;

-- name: OperatorEntryReconciliation :one
SELECT finance.operator_entry_reconciliation(sqlc.arg(subject)::uuid,sqlc.arg(target_entry)::bigint)::jsonb AS result;

-- name: OperatorSyntheticTopup :one
SELECT finance.operator_synthetic_topup(sqlc.arg(subject)::uuid,sqlc.arg(provider)::text,
 sqlc.arg(transfer_ref)::uuid)::jsonb AS receipt;

-- name: RequestSyntheticWalletChange :one
SELECT finance.request_synthetic_wallet_change(sqlc.arg(subject)::uuid,sqlc.arg(request_id)::uuid,
 sqlc.arg(provider)::text,sqlc.arg(wallet_ref)::uuid)::jsonb AS receipt;

-- name: CustomerSyntheticWalletChange :one
SELECT finance.customer_synthetic_wallet_change(sqlc.arg(subject)::uuid,sqlc.arg(request_id)::uuid)::jsonb AS receipt;

-- name: AuthorizeSyntheticWalletReviewer :one
SELECT finance.authorize_synthetic_wallet_reviewer(sqlc.arg(subject)::uuid)::boolean AS authorized;

-- name: ListSyntheticWalletChanges :one
SELECT finance.list_synthetic_wallet_changes(sqlc.arg(subject)::uuid)::jsonb AS receipts;

-- name: OperatorSyntheticWalletChange :one
SELECT finance.operator_synthetic_wallet_change(sqlc.arg(subject)::uuid,sqlc.arg(request_id)::uuid)::jsonb AS receipt;

-- name: ReviewSyntheticWalletChange :one
SELECT finance.review_synthetic_wallet_change(sqlc.arg(subject)::uuid,sqlc.arg(request_id)::uuid,
 sqlc.arg(decision)::text,sqlc.arg(reason)::text,sqlc.narg(proof_id)::uuid,sqlc.narg(proof_subject)::uuid,
 sqlc.narg(proof_provider)::text,sqlc.narg(proof_wallet)::uuid,sqlc.narg(proof_expires)::timestamptz)::jsonb AS receipt;

-- name: CustomerSyntheticWalletChanges :one
SELECT finance.customer_synthetic_wallet_changes(sqlc.arg(subject)::uuid)::jsonb AS receipts;

-- name: RequestMerchantSyntheticWalletChange :one
SELECT finance.request_merchant_synthetic_wallet_change(sqlc.arg(subject)::uuid,sqlc.arg(request_id)::uuid,
 sqlc.arg(provider)::text,sqlc.arg(wallet_ref)::uuid)::jsonb AS receipt;

-- name: MerchantSyntheticWalletChange :one
SELECT finance.merchant_synthetic_wallet_change(sqlc.arg(subject)::uuid,sqlc.arg(request_id)::uuid)::jsonb AS receipt;

-- name: MerchantSyntheticWalletChanges :one
SELECT finance.merchant_synthetic_wallet_changes(sqlc.arg(subject)::uuid)::jsonb AS receipts;

-- name: ListMerchantSyntheticWalletChanges :one
SELECT finance.list_merchant_synthetic_wallet_changes(sqlc.arg(subject)::uuid)::jsonb AS receipts;

-- name: OperatorMerchantSyntheticWalletChange :one
SELECT finance.operator_merchant_synthetic_wallet_change(sqlc.arg(subject)::uuid,sqlc.arg(request_id)::uuid)::jsonb AS receipt;

-- name: ReviewMerchantSyntheticWalletChange :one
SELECT finance.review_merchant_synthetic_wallet_change(sqlc.arg(subject)::uuid,sqlc.arg(request_id)::uuid,
 sqlc.arg(decision)::text,sqlc.arg(reason)::text,sqlc.narg(proof_id)::uuid,sqlc.narg(proof_subject)::uuid,
 sqlc.narg(proof_provider)::text,sqlc.narg(proof_wallet)::uuid,sqlc.narg(proof_expires)::timestamptz)::jsonb AS receipt;

-- name: RequestCaptainSyntheticWalletChange :one
SELECT finance.request_captain_synthetic_wallet_change(sqlc.arg(subject)::uuid,sqlc.arg(request_id)::uuid,
 sqlc.arg(provider)::text,sqlc.arg(wallet_ref)::uuid)::jsonb AS receipt;

-- name: CaptainSyntheticWalletChange :one
SELECT finance.captain_synthetic_wallet_change(sqlc.arg(subject)::uuid,sqlc.arg(request_id)::uuid)::jsonb AS receipt;

-- name: CaptainSyntheticWalletChanges :one
SELECT finance.captain_synthetic_wallet_changes(sqlc.arg(subject)::uuid)::jsonb AS receipts;

-- name: ListCaptainSyntheticWalletChanges :one
SELECT finance.list_captain_synthetic_wallet_changes(sqlc.arg(subject)::uuid)::jsonb AS receipts;

-- name: OperatorCaptainSyntheticWalletChange :one
SELECT finance.operator_captain_synthetic_wallet_change(sqlc.arg(subject)::uuid,sqlc.arg(request_id)::uuid)::jsonb AS receipt;

-- name: ReviewCaptainSyntheticWalletChange :one
SELECT finance.review_captain_synthetic_wallet_change(sqlc.arg(subject)::uuid,sqlc.arg(request_id)::uuid,
 sqlc.arg(decision)::text,sqlc.arg(reason)::text,sqlc.narg(proof_id)::uuid,sqlc.narg(proof_subject)::uuid,
 sqlc.narg(proof_provider)::text,sqlc.narg(proof_wallet)::uuid,sqlc.narg(proof_expires)::timestamptz)::jsonb AS receipt;

-- name: RequestMerchantSyntheticPayout :one
SELECT finance.request_merchant_synthetic_payout(sqlc.arg(subject)::uuid,sqlc.arg(request_id)::uuid,
 sqlc.arg(provider)::text,sqlc.arg(currency)::text,sqlc.arg(amount)::bigint,sqlc.arg(binding_version)::bigint)::jsonb AS receipt;

-- name: MerchantSyntheticPayout :one
SELECT finance.merchant_synthetic_payout(sqlc.arg(subject)::uuid,sqlc.arg(request_id)::uuid)::jsonb AS receipt;

-- name: MerchantSyntheticPayouts :one
SELECT finance.merchant_synthetic_payouts(sqlc.arg(subject)::uuid)::jsonb AS receipts;

-- name: OperatorSyntheticPayout :one
SELECT finance.operator_synthetic_payout(sqlc.arg(subject)::uuid,sqlc.arg(request_id)::uuid)::jsonb AS receipt;

-- name: ListSyntheticPayouts :one
SELECT finance.list_synthetic_payouts(sqlc.arg(subject)::uuid)::jsonb AS receipts;

-- name: ReviewSyntheticPayout :one
SELECT finance.review_synthetic_payout(sqlc.arg(subject)::uuid,sqlc.arg(request_id)::uuid,
 sqlc.arg(decision)::text,sqlc.arg(reason)::text)::jsonb AS receipt;

-- name: SyntheticPayoutDispatch :one
SELECT finance.synthetic_payout_dispatch(sqlc.arg(subject)::uuid,sqlc.arg(request_id)::uuid)::jsonb AS dispatch;

-- name: ApplySyntheticPayoutResult :one
SELECT finance.apply_synthetic_payout_result(sqlc.arg(subject)::uuid,sqlc.arg(request_id)::uuid,
 sqlc.arg(provider)::text,sqlc.arg(wallet_ref)::uuid,sqlc.arg(owner_subject)::uuid,
 sqlc.arg(currency)::text,sqlc.arg(amount)::bigint,sqlc.arg(status)::text)::jsonb AS receipt;

-- name: MerchantSyntheticPayoutDestinations :one
SELECT finance.merchant_synthetic_payout_destinations(sqlc.arg(subject)::uuid)::jsonb AS destinations;

-- name: CancelMerchantSyntheticPayout :one
SELECT finance.cancel_merchant_synthetic_payout(sqlc.arg(subject)::uuid,sqlc.arg(request_id)::uuid)::jsonb AS receipt;

-- name: GetCaptainEarnings :one
SELECT finance.list_captain_earnings(sqlc.arg(subject)::uuid)::jsonb AS receipt;

-- name: ListOperatorCaptainEarnings :one
SELECT finance.list_operator_captain_earnings(sqlc.arg(subject)::uuid)::jsonb AS receipts;

-- name: ListCaptainPayPolicies :one
SELECT finance.list_operator_captain_pay_policies(sqlc.arg(subject)::uuid)::jsonb AS receipts;

-- name: ApproveCaptainPayPolicy :one
SELECT finance.approve_captain_pay_policy(sqlc.arg(subject)::uuid,sqlc.arg(request_id)::uuid,
 sqlc.arg(currency)::text,sqlc.arg(amount)::bigint)::jsonb AS receipt;

-- name: GetCaptainEarning :one
SELECT finance.captain_earning(sqlc.arg(subject)::uuid,sqlc.arg(order_id)::bigint)::jsonb AS receipt;

-- name: GetOperatorCaptainEarning :one
SELECT finance.operator_captain_earning(sqlc.arg(subject)::uuid,sqlc.arg(order_id)::bigint)::jsonb AS receipt;

-- name: RequestCaptainSyntheticPayout :one
SELECT finance.request_captain_synthetic_payout(sqlc.arg(subject)::uuid,sqlc.arg(request_id)::uuid,
 sqlc.arg(provider)::text,sqlc.arg(currency)::text,sqlc.arg(amount)::bigint,sqlc.arg(binding_version)::bigint)::jsonb AS receipt;

-- name: CaptainSyntheticPayout :one
SELECT finance.captain_synthetic_payout(sqlc.arg(subject)::uuid,sqlc.arg(request_id)::uuid)::jsonb AS receipt;

-- name: CaptainSyntheticPayouts :one
SELECT finance.captain_synthetic_payouts(sqlc.arg(subject)::uuid)::jsonb AS receipts;

-- name: CaptainSyntheticPayoutDestinations :one
SELECT finance.captain_synthetic_payout_destinations(sqlc.arg(subject)::uuid)::jsonb AS destinations;

-- name: CancelCaptainSyntheticPayout :one
SELECT finance.cancel_captain_synthetic_payout(sqlc.arg(subject)::uuid,sqlc.arg(request_id)::uuid)::jsonb AS receipt;

-- name: ListCaptainSyntheticPayouts :one
SELECT finance.list_captain_synthetic_payouts(sqlc.arg(subject)::uuid)::jsonb AS receipts;

-- name: OperatorCaptainSyntheticPayout :one
SELECT finance.operator_captain_synthetic_payout(sqlc.arg(subject)::uuid,sqlc.arg(request_id)::uuid)::jsonb AS receipt;

-- name: ReviewCaptainSyntheticPayout :one
SELECT finance.review_captain_synthetic_payout(sqlc.arg(subject)::uuid,sqlc.arg(request_id)::uuid,
 sqlc.arg(decision)::text,sqlc.arg(reason)::text)::jsonb AS receipt;

-- name: CaptainSyntheticPayoutDispatch :one
SELECT finance.captain_synthetic_payout_dispatch(sqlc.arg(subject)::uuid,sqlc.arg(request_id)::uuid)::jsonb AS dispatch;

-- name: ApplyCaptainSyntheticPayoutResult :one
SELECT finance.apply_captain_synthetic_payout_result(sqlc.arg(subject)::uuid,sqlc.arg(request_id)::uuid,
 sqlc.arg(provider)::text,sqlc.arg(wallet_ref)::uuid,sqlc.arg(owner_subject)::uuid,
 sqlc.arg(currency)::text,sqlc.arg(amount)::bigint,sqlc.arg(status)::text)::jsonb AS receipt;

-- name: ReadInspectedWalletRefund :one
SELECT finance.read_inspected_wallet_refund(sqlc.arg(subject)::uuid,sqlc.arg(target_order)::bigint,
 sqlc.arg(target_item)::bigint)::jsonb AS receipt;

-- name: RefundInspectedWalletOrder :one
SELECT finance.refund_inspected_wallet_order(sqlc.arg(subject)::uuid,sqlc.arg(target_order)::bigint,
 sqlc.arg(target_item)::bigint,sqlc.arg(request_key)::uuid,sqlc.arg(expected_version)::text,
 sqlc.arg(reason)::text)::jsonb AS receipt;

-- name: CustomerInspectedWalletRefund :one
SELECT finance.customer_inspected_wallet_refund(sqlc.arg(subject)::uuid,sqlc.arg(target_order)::bigint,
 sqlc.arg(target_item)::bigint)::jsonb AS receipt;

-- name: MerchantInspectedWalletRefund :one
SELECT finance.merchant_inspected_wallet_refund(sqlc.arg(subject)::uuid,sqlc.arg(target_order)::bigint,
 sqlc.arg(target_item)::bigint)::jsonb AS receipt;

-- name: ReadPartialInspectedWalletRefund :one
SELECT finance.read_partial_inspected_wallet_refund(sqlc.arg(subject)::uuid,sqlc.arg(target_order)::bigint,
 sqlc.arg(target_item)::bigint)::jsonb AS receipt;

-- name: RefundPartialInspectedWalletOrder :one
SELECT finance.refund_partial_inspected_wallet_order(sqlc.arg(subject)::uuid,sqlc.arg(target_order)::bigint,
 sqlc.arg(target_item)::bigint,sqlc.arg(request_key)::uuid,sqlc.arg(expected_version)::text,
 sqlc.arg(reason)::text)::jsonb AS receipt;

-- name: CustomerPartialInspectedWalletRefund :one
SELECT finance.customer_partial_inspected_wallet_refund(sqlc.arg(subject)::uuid,sqlc.arg(target_order)::bigint,
 sqlc.arg(target_item)::bigint)::jsonb AS receipt;

-- name: MerchantPartialInspectedWalletRefund :one
SELECT finance.merchant_partial_inspected_wallet_refund(sqlc.arg(subject)::uuid,sqlc.arg(target_order)::bigint,
 sqlc.arg(target_item)::bigint)::jsonb AS receipt;

-- name: CustomerCheckoutPaymentReadiness :one
SELECT coalesce(finance.customer_checkout_payment_readiness(sqlc.arg(target_store)::bigint,sqlc.arg(curr)::text),'unavailable')::text AS state;

-- name: MerchantStorePaymentReadiness :one
SELECT finance.merchant_store_payment_readiness(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint)::jsonb AS readiness;

-- name: ListOperatorShoppingEvidence :one
SELECT finance.list_operator_shopping_evidence_filtered(sqlc.arg(subject)::uuid,sqlc.narg(before_id)::bigint,
 sqlc.arg(policy_only)::boolean)::jsonb AS evidence;

-- name: AttestReturnMeasuredEvidence :one
SELECT finance.attest_return_measured_evidence(sqlc.arg(subject)::uuid,sqlc.arg(target_order)::bigint,
 sqlc.arg(target_item)::bigint,sqlc.arg(expected_version)::text,sqlc.arg(reviewed_quantity)::jsonb)::jsonb AS receipt;

-- name: ListAccountingPeriods :one
SELECT finance.list_accounting_periods(sqlc.arg(subject)::uuid)::jsonb AS result;

-- name: LockAccountingPeriod :one
SELECT finance.lock_accounting_period(sqlc.arg(subject)::uuid,sqlc.arg(request_key)::uuid,
 sqlc.arg(period_key)::text,sqlc.arg(starts_at)::timestamptz,sqlc.arg(ends_at)::timestamptz,
 sqlc.arg(lock_note)::text)::jsonb AS result;

-- name: ListPeriodAdjustments :one
SELECT finance.list_period_adjustments(sqlc.arg(subject)::uuid,sqlc.narg(before_id)::bigint)::jsonb AS result;

-- name: PostPeriodAdjustment :one
SELECT finance.post_period_adjustment(sqlc.arg(subject)::uuid,sqlc.arg(request_key)::uuid,
 sqlc.arg(original_entry)::bigint,sqlc.arg(debit_acc)::bigint,sqlc.arg(credit_acc)::bigint,
 sqlc.arg(amount)::bigint,sqlc.arg(reason)::text)::jsonb AS result;

-- name: ListProviderReconciliationRuns :one
SELECT finance.list_provider_reconciliation_runs(sqlc.arg(subject)::uuid,sqlc.arg(limit_count)::integer)::jsonb AS result;

-- name: RunProviderReconciliation :one
SELECT finance.run_provider_reconciliation(
    sqlc.narg(subject)::uuid,
    sqlc.arg(run_date)::date,
    sqlc.arg(provider)::text,
    sqlc.arg(trigger_kind)::text
)::jsonb AS result;

-- name: AcknowledgeProviderReconciliationDiscrepancy :one
SELECT finance.acknowledge_provider_reconciliation_discrepancy(
    sqlc.arg(subject)::uuid,
    sqlc.arg(target_id)::bigint,
    sqlc.arg(note)::text
)::jsonb AS result;

-- name: ListServiceSubscriptions :one
SELECT finance.list_service_subscriptions(
    sqlc.arg(subject)::uuid,
    sqlc.arg(limit_count)::integer,
    sqlc.narg(before_id)::bigint
)::jsonb AS result;

-- name: CreateServiceSubscription :one
SELECT finance.create_service_subscription(
    sqlc.arg(subject)::uuid,
    sqlc.arg(request_id)::uuid,
    sqlc.arg(subscriber_kind)::text,
    sqlc.arg(subscriber_id)::bigint,
    sqlc.arg(plan_code)::text,
    sqlc.arg(plan_label)::text,
    sqlc.arg(currency)::text,
    sqlc.arg(price_minor)::bigint,
    sqlc.arg(grace_period_days)::integer
)::jsonb AS result;

-- name: MarkSubscriptionInvoicePastDue :one
SELECT finance.mark_subscription_invoice_past_due(
    sqlc.arg(subject)::uuid,
    sqlc.arg(invoice_id)::bigint,
    sqlc.arg(failure_reason)::text
)::jsonb AS result;

-- name: MarkSubscriptionInvoicePaid :one
SELECT finance.mark_subscription_invoice_paid(
    sqlc.arg(subject)::uuid,
    sqlc.arg(invoice_id)::bigint
)::jsonb AS result;

-- name: SuspendExpiredGraceSubscription :one
SELECT finance.suspend_expired_grace_subscription(
    sqlc.arg(subject)::uuid,
    sqlc.arg(subscription_id)::bigint,
    sqlc.arg(expected_revision)::integer
)::jsonb AS result;

-- name: CustomerCaptainTip :one
SELECT finance.captain_tip_context(sqlc.arg(subject)::uuid,sqlc.arg(kind)::text,sqlc.arg(target)::bigint)::jsonb AS receipt;

-- name: GiveCustomerCaptainTip :one
SELECT finance.give_captain_tip(sqlc.arg(subject)::uuid,sqlc.arg(kind)::text,sqlc.arg(target)::bigint,
 sqlc.arg(request_id)::uuid,sqlc.arg(amount)::bigint,sqlc.arg(currency)::text)::jsonb AS receipt;

-- name: StoreSubscriptionBilling :one
SELECT finance.store_subscription_billing(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.narg(before_id)::bigint)::jsonb AS billing;

-- name: RecordCodCollectionActual :one
SELECT finance.record_cod_collection_actual(sqlc.arg(subject)::uuid,sqlc.arg(target_order)::bigint,
 sqlc.arg(request_key)::uuid,sqlc.arg(net)::bigint)::jsonb AS result;

-- name: ReportCodDiscrepancy :one
SELECT finance.report_cod_discrepancy(sqlc.arg(subject)::uuid,sqlc.arg(target_order)::bigint,
 sqlc.arg(request_key)::uuid,sqlc.arg(net)::bigint)::jsonb AS result;

-- name: ReadCaptainCodDiscrepancy :one
SELECT finance.read_captain_cod_discrepancy(sqlc.arg(subject)::uuid,sqlc.arg(target_order)::bigint)::jsonb AS result;

-- name: ListOperatorCodDiscrepancies :one
SELECT finance.list_operator_cod_discrepancies(sqlc.arg(subject)::uuid,sqlc.narg(before_order)::bigint)::jsonb AS result;

-- name: ListSubscriptionFeatureEntitlements :one
SELECT finance.list_subscription_feature_entitlements(
    sqlc.arg(subject)::uuid,
    sqlc.arg(subscription_id)::bigint
)::jsonb AS result;

-- name: UpsertSubscriptionFeatureEntitlement :one
SELECT finance.upsert_subscription_feature_entitlement(
    sqlc.arg(subject)::uuid,
    sqlc.arg(subscription_id)::bigint,
    sqlc.arg(feature_code)::text,
    sqlc.arg(kind)::text,
    sqlc.arg(available)::boolean,
    sqlc.narg(free_quota)::bigint,
    sqlc.arg(used_count)::bigint,
    sqlc.narg(overage_rate_bps)::integer,
    sqlc.narg(overage_unit_minor)::bigint,
    sqlc.narg(overage_currency)::text
)::jsonb AS result;

-- name: ListCaptainCodDiscrepancies :one
SELECT finance.list_captain_cod_discrepancies(sqlc.arg(subject)::uuid,sqlc.narg(before_order)::bigint)::jsonb AS result;

-- name: ListCodDiscrepancyReviews :one
SELECT support.read_cod_referral(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint)::jsonb AS result;

-- name: ReviewCodDiscrepancy :one
SELECT support.write_cod_referral(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,
 sqlc.arg(request_key)::uuid,sqlc.arg(expected)::integer,sqlc.arg(action)::text,sqlc.arg(reason)::text)::jsonb AS result;

-- name: IssueGiftCredit :one
SELECT finance.issue_gift_credit(
    sqlc.arg(subject)::uuid,
    sqlc.arg(request_key)::uuid,
    sqlc.narg(recipient_person_id)::bigint,
    sqlc.arg(amount_minor)::bigint,
    sqlc.arg(discount_minor)::bigint,
    sqlc.arg(currency)::text,
    sqlc.narg(eligible_store_ids)::bigint[]
)::jsonb AS result;

-- name: VerifyGiftCreditRecipient :one
SELECT finance.verify_gift_credit_recipient(
    sqlc.arg(subject)::uuid,
    sqlc.arg(gift_credit_id)::bigint,
    sqlc.arg(request_key)::uuid,
    sqlc.arg(recipient_person_id)::bigint
)::jsonb AS result;

-- name: RedeemGiftCredit :one
SELECT finance.redeem_gift_credit(
    sqlc.arg(subject)::uuid,
    sqlc.arg(gift_credit_id)::bigint,
    sqlc.arg(request_key)::uuid,
    sqlc.arg(amount_minor)::bigint,
    sqlc.narg(store_id)::bigint,
    sqlc.narg(order_id)::bigint
)::jsonb AS result;

-- name: CancelGiftCredit :one
SELECT finance.cancel_gift_credit(
    sqlc.arg(subject)::uuid,
    sqlc.arg(gift_credit_id)::bigint,
    sqlc.arg(request_key)::uuid,
    sqlc.narg(reason)::text
)::jsonb AS result;

-- name: ReadGiftCredit :one
SELECT finance.read_gift_credit(
    sqlc.arg(subject)::uuid,
    sqlc.arg(gift_credit_id)::bigint
)::jsonb AS result;

-- name: ReadMyGiftCredits :one
SELECT finance.read_my_gift_credits(sqlc.arg(subject)::uuid,sqlc.narg(before_credit)::bigint)::jsonb AS page;

-- name: IssueGiftCreditInvitation :one
SELECT finance.issue_gift_credit_invitation(sqlc.arg(subject)::uuid,sqlc.arg(gift)::bigint,
 sqlc.arg(request_key)::uuid,sqlc.arg(token_hash)::text)::jsonb AS result;

-- name: ClaimGiftCreditInvitation :one
SELECT finance.claim_gift_credit_invitation(sqlc.arg(subject)::uuid,sqlc.arg(token_hash)::text)::jsonb AS result;

-- name: AdmitGiftInvitationClaim :one
SELECT finance.admit_gift_invitation_claim(sqlc.arg(subject)::uuid)::jsonb AS result;

-- name: PlatformOfferState :one
SELECT finance.platform_offer_state(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,sqlc.arg(operator_view)::boolean)::jsonb AS result;

-- name: ProposePlatformOffer :one
SELECT finance.propose_platform_offer(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,sqlc.arg(request_key)::uuid,
 sqlc.arg(code)::text,sqlc.arg(title)::text,sqlc.arg(kind)::text,sqlc.arg(value)::bigint,sqlc.arg(curr)::text,
 sqlc.arg(minimum)::bigint,sqlc.arg(cap)::bigint,sqlc.arg(starts)::timestamptz,sqlc.arg(ends)::timestamptz)::jsonb AS result;

-- name: ConsentPlatformOffer :one
SELECT finance.consent_platform_offer(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,sqlc.arg(version)::uuid)::jsonb AS result;

-- name: ActPlatformOffer :one
SELECT finance.activate_platform_offer(sqlc.arg(subject)::uuid,sqlc.arg(version)::uuid,sqlc.arg(request_key)::uuid,sqlc.arg(enable)::boolean)::jsonb AS result;

-- name: OperatorSyntheticDeliveryFunding :one
SELECT finance.operator_synthetic_delivery_budget(sqlc.arg(subject)::uuid);

-- name: SetOperatorSyntheticDeliveryFunding :one
SELECT finance.set_synthetic_delivery_budget(sqlc.arg(subject)::uuid,sqlc.arg(request_key)::uuid,
 sqlc.arg(expected)::integer,sqlc.arg(cap)::bigint);

-- name: ReadShoppingPaymentPolicy :one
SELECT finance.shopping_policy(sqlc.arg(subject)::uuid)::jsonb AS policy;

-- name: PublishShoppingPaymentPolicy :one
SELECT finance.publish_shopping_policy(sqlc.arg(subject)::uuid,sqlc.arg(expected)::bigint,
 sqlc.arg(bps)::integer,sqlc.arg(key)::uuid)::jsonb AS policy;

-- name: ClearShoppingDelivery :one
SELECT finance.clear_shopping_delivery(sqlc.arg(subject)::uuid,sqlc.arg(evidence)::bigint)::jsonb AS receipt;

-- name: MerchantPickupCommissionBalances :one
SELECT finance.merchant_pickup_commission_balances(sqlc.arg(subject)::uuid)::jsonb AS balances;

-- name: RemitMerchantPickupCommission :one
SELECT finance.remit_owned_pickup_commission(sqlc.arg(subject)::uuid,sqlc.arg(currency)::text,
 sqlc.arg(amount)::bigint,sqlc.arg(request_id)::uuid)::bigint AS entry_id;
