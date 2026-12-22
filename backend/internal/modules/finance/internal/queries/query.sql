-- name: ReconcileSyntheticTopup :one
SELECT finance.reconcile_synthetic_topup(sqlc.arg(operator_subject)::uuid,sqlc.arg(provider)::text,
 sqlc.arg(transfer_ref)::uuid,sqlc.arg(wallet_ref)::uuid,sqlc.arg(outcome)::text,
 sqlc.arg(currency)::text,sqlc.arg(gross)::bigint,sqlc.arg(fee)::bigint,sqlc.arg(net)::bigint)::jsonb AS receipt;

-- name: CustomerSyntheticTopup :one
SELECT finance.customer_synthetic_topup(sqlc.arg(subject)::uuid,sqlc.arg(provider)::text,
 sqlc.arg(transfer_ref)::uuid)::jsonb AS receipt;

-- name: HoldOrderPayment :one
SELECT finance.hold_order_payment(sqlc.arg(subject)::uuid, sqlc.arg(target_order)::bigint,
 sqlc.arg(request_key)::uuid)::bigint AS entry_id;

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

-- name: ListOperatorStoreCommissions :many
SELECT store_id, store_name, commission_bps
FROM finance.operator_store_commissions
ORDER BY store_id;

-- name: GetOperatorStoreCommission :one
SELECT store_id, store_name, commission_bps
FROM finance.operator_store_commissions
WHERE store_id = $1;

-- name: SetStoreCommission :one
SELECT finance.set_store_commission(sqlc.arg(operator_subject)::uuid, sqlc.arg(target_store)::bigint,
 sqlc.arg(bps)::integer)::bigint AS store_id;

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


-- name: AttestReturnEvidence :one
SELECT finance.attest_return_evidence(sqlc.arg(subject)::uuid,sqlc.arg(target_order)::bigint,
 sqlc.arg(target_item)::bigint,sqlc.arg(expected_version)::text)::jsonb AS receipt;

-- name: RecordCodCollection :one
SELECT finance.record_cod_collection(sqlc.arg(subject)::uuid,sqlc.arg(target_order)::bigint,
 sqlc.arg(request_key)::uuid)::jsonb AS result;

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

-- name: OperatorEntryReconciliation :one
SELECT finance.operator_entry_reconciliation(sqlc.arg(subject)::uuid,sqlc.arg(target_entry)::bigint)::jsonb AS result;

-- name: OperatorSyntheticTopup :one
SELECT finance.operator_synthetic_topup(sqlc.arg(subject)::uuid,sqlc.arg(provider)::text,
 sqlc.arg(transfer_ref)::uuid)::jsonb AS receipt;
