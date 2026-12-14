-- name: ListAccessibleStores :many
SELECT s.id, s.name FROM scope_probe.stores s
JOIN merchants.store_owners o ON o.store_id = s.id
JOIN merchants.merchants m ON m.id = o.merchant_id AND m.state = 'active'
JOIN scope_probe.grants g ON g.store_id = s.id
WHERE g.person_id = $1 AND g.revoked_at IS NULL ORDER BY s.id;
-- name: GetAccessibleStore :one
SELECT s.id, s.name FROM scope_probe.stores s
JOIN merchants.store_owners o ON o.store_id = s.id
JOIN merchants.merchants m ON m.id = o.merchant_id AND m.state = 'active'
JOIN scope_probe.grants g ON g.store_id = s.id
WHERE g.person_id = $1 AND s.id = $2 AND g.revoked_at IS NULL;

-- name: CreateStoreDraft :one
SELECT merchants.create_draft(sqlc.arg(subject)::uuid, sqlc.arg(request_key)::uuid, sqlc.arg(display_name)::text)::bigint AS store_id;

-- name: OwnerDraft :one
SELECT name, city, address, activity, stage, revision
FROM merchants.owner_drafts WHERE provider_subject=$1 AND id=$2;

-- name: SaveDraft :one
SELECT merchants.save_draft(sqlc.arg(subject)::uuid, sqlc.arg(target)::bigint,
 sqlc.arg(expected)::bigint, sqlc.arg(display_name)::text, sqlc.arg(city)::text,
 sqlc.arg(address)::text, sqlc.arg(activity)::text, sqlc.arg(stage)::text)::bigint AS revision;

-- name: IsActiveOperator :one
SELECT EXISTS(
    SELECT 1 FROM scope_probe.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id
    WHERE l.provider_subject = $1 AND o.state = 'active'
)::boolean AS active;

-- name: ListStoreSubmissions :many
SELECT id, name, city, address, activity, stage, revision, review_note
FROM operators.submitted_stores ORDER BY id;

-- name: GetReviewableStore :one
SELECT id, name, city, address, activity, stage, revision, review_note
FROM operators.reviewable_stores WHERE id = $1;

-- name: ReviewSubmission :one
SELECT merchants.review_submission(sqlc.arg(operator_subject)::uuid, sqlc.arg(target)::bigint,
 sqlc.arg(expected)::bigint, sqlc.arg(decision)::text, sqlc.arg(note)::text)::bigint AS revision;

-- name: ListPublishedStores :many
SELECT id, name, city, address, activity
FROM merchants.published_stores ORDER BY id;

-- name: GetPublishedStore :one
SELECT id, name, city, address, activity
FROM merchants.published_stores WHERE id = $1;

-- name: IsStoreOwner :one
SELECT EXISTS(
    SELECT 1 FROM merchants.store_owners o
    JOIN merchants.merchants m ON m.id = o.merchant_id AND m.state = 'active'
    JOIN scope_probe.identity_links l ON l.person_id = m.person_id
    JOIN scope_probe.grants g ON g.store_id = o.store_id AND g.person_id = m.person_id AND g.revoked_at IS NULL
    WHERE l.provider_subject = $1 AND o.store_id = $2
)::boolean AS owned;

-- name: ListOwnerItems :many
SELECT id, store_id, title, unit, price_minor, currency, stock_qty, available, revision
FROM catalog.owner_items WHERE provider_subject = $1 AND store_id = $2 ORDER BY id;

-- name: GetOwnerItem :one
SELECT id, store_id, title, unit, price_minor, currency, stock_qty, available, revision
FROM catalog.owner_items WHERE provider_subject = $1 AND store_id = $2 AND id = $3;

-- name: CreateCatalogItem :one
SELECT catalog.create_item(sqlc.arg(subject)::uuid, sqlc.arg(target_store)::bigint,
 sqlc.arg(request_key)::uuid, sqlc.arg(title)::text, sqlc.arg(unit)::text,
 sqlc.arg(price_minor)::bigint, sqlc.arg(currency)::text,
 sqlc.arg(stock_qty)::integer, sqlc.arg(available)::boolean)::bigint AS item_id;

-- name: UpdateCatalogItem :one
SELECT catalog.update_item(sqlc.arg(subject)::uuid, sqlc.arg(target_store)::bigint,
 sqlc.arg(target_item)::bigint, sqlc.arg(expected)::bigint,
 sqlc.arg(title)::text, sqlc.arg(unit)::text,
 sqlc.arg(price_minor)::bigint, sqlc.arg(currency)::text,
 sqlc.arg(stock_qty)::integer, sqlc.arg(available)::boolean)::bigint AS revision;

-- name: ListPublicStoreItems :many
SELECT id, store_id, title, unit, price_minor, currency, stock_qty
FROM catalog.public_store_items WHERE store_id = $1 ORDER BY id;

-- name: CreateOrder :one
SELECT commerce.create_order(sqlc.arg(subject)::uuid, sqlc.arg(target_store)::bigint,
 sqlc.arg(request_key)::uuid, sqlc.arg(item_ids)::bigint[], sqlc.arg(quantities)::integer[])::bigint AS order_id;

-- name: ListCustomerOrders :many
SELECT id, store_id, status, currency, total_minor, revision, delivery_status, payment_status
FROM commerce.customer_orders WHERE provider_subject = $1 ORDER BY id;

-- name: GetCustomerOrder :one
SELECT id, store_id, status, currency, total_minor, revision, delivery_status, payment_status
FROM commerce.customer_orders WHERE provider_subject = $1 AND id = $2;

-- name: ListCustomerOrderItems :many
SELECT order_id, item_id, title, unit, unit_price_minor, quantity, line_total_minor
FROM commerce.customer_order_items WHERE provider_subject = $1 AND order_id = $2 ORDER BY item_id;

-- name: CancelCustomerOrder :one
SELECT commerce.cancel_customer_order(sqlc.arg(subject)::uuid, sqlc.arg(target_order)::bigint,
 sqlc.arg(expected)::bigint)::bigint AS revision;

-- name: ListStoreOrders :many
SELECT id, store_id, status, currency, total_minor, revision, delivery_status
FROM commerce.store_orders WHERE provider_subject = $1 AND store_id = $2 ORDER BY id;

-- name: GetStoreOrder :one
SELECT id, store_id, status, currency, total_minor, revision, delivery_status
FROM commerce.store_orders WHERE provider_subject = $1 AND store_id = $2 AND id = $3;

-- name: ListStoreOrderItems :many
SELECT order_id, item_id, title, unit, unit_price_minor, quantity, line_total_minor
FROM commerce.store_order_items WHERE provider_subject = $1 AND store_id = $2 AND order_id = $3 ORDER BY item_id;

-- name: TransitionStoreOrder :one
SELECT commerce.transition_store_order(sqlc.arg(subject)::uuid, sqlc.arg(target_store)::bigint,
 sqlc.arg(target_order)::bigint, sqlc.arg(expected)::bigint, sqlc.arg(action)::text)::bigint AS revision;

-- name: CreditCustomerWallet :one
SELECT finance.credit_customer_wallet(sqlc.arg(operator_subject)::uuid, sqlc.arg(target_person)::bigint,
 sqlc.arg(request_key)::uuid, sqlc.arg(credit_amount)::bigint, sqlc.arg(curr)::text)::bigint AS entry_id;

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

-- name: CaptainTasks :many
SELECT order_id, store_id, stage, revision, handoff_code, offer_seconds FROM fulfillment.captain_board
WHERE provider_subject = $1 ORDER BY order_id;

-- name: DeliveryAction :one
SELECT fulfillment.act(sqlc.arg(subject)::uuid, sqlc.arg(target_order)::bigint,
 sqlc.arg(expected)::bigint, sqlc.arg(action)::text, sqlc.arg(proof)::text)::bigint AS revision;

-- name: CaptainAvailability :one
SELECT availability_revision, remaining_seconds FROM fulfillment.captain_availability
WHERE provider_subject = $1;

-- name: SetCaptainAvailability :one
SELECT fulfillment.set_availability(sqlc.arg(subject)::uuid, sqlc.arg(expected)::bigint,
 sqlc.arg(duration_minutes)::integer)::bigint AS revision;

-- name: ListOperatorMerchants :many
SELECT id, person_id, state FROM operators.merchant_accounts ORDER BY id;

-- name: GetOperatorMerchant :one
SELECT id, person_id, state FROM operators.merchant_accounts WHERE person_id = $1;

-- name: SetMerchantState :one
SELECT operators.set_merchant_state(sqlc.arg(operator_subject)::uuid, sqlc.arg(target_person)::bigint,
 sqlc.arg(new_state)::text)::bigint AS merchant_id;

-- name: ListOperatorCaptains :many
SELECT person_id, active FROM operators.captain_accounts ORDER BY person_id;

-- name: GetOperatorCaptain :one
SELECT person_id, active FROM operators.captain_accounts WHERE person_id = $1;

-- name: SetCaptainState :one
SELECT operators.set_captain_state(sqlc.arg(operator_subject)::uuid, sqlc.arg(target_person)::bigint,
 sqlc.arg(is_active)::boolean)::bigint AS person_id;

-- name: ListStoreCaptains :many
SELECT person_id, active, captain_active
FROM fulfillment.store_captains
WHERE provider_subject = $1 AND store_id = $2
ORDER BY person_id;

-- name: GetStoreCaptain :one
SELECT person_id, active, captain_active
FROM fulfillment.store_captains
WHERE provider_subject = $1 AND store_id = $2 AND person_id = $3;

-- name: SetStoreCaptain :one
SELECT fulfillment.set_store_captain(sqlc.arg(subject)::uuid, sqlc.arg(target_store)::bigint,
 sqlc.arg(target_captain)::bigint, sqlc.arg(is_active)::boolean)::bigint AS person_id;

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

-- name: GetAccountProfile :one
SELECT person_id, merchant_state, captain_state, is_operator
FROM identity.account_profiles
WHERE provider_subject = $1;

-- name: RegisterPerson :one
SELECT identity.register_person(sqlc.arg(subject)::uuid)::bigint AS person_id;

-- name: ApplyMerchant :one
SELECT identity.apply_merchant(sqlc.arg(subject)::uuid)::bigint AS merchant_id;

-- name: ApplyCaptain :one
SELECT identity.apply_captain(sqlc.arg(subject)::uuid)::bigint AS person_id;
