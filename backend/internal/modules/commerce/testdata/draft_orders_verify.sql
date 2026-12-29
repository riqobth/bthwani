-- Verify Decision #285: Manual Draft Orders with non-reserving review link.
-- Reuses refund_check's existing seeded store 902002, item 902002, customer and non-owner.
BEGIN;

INSERT INTO identity.identity_links(provider_subject, person_id)
VALUES ('00000000-0000-4000-8000-000000902002', 902002);
INSERT INTO identity.store_access_grants(person_id, store_id)
VALUES (902002, 902002);

DO $test$
DECLARE
    owner_id uuid := '00000000-0000-4000-8000-000000902002';
    customer uuid := '00000000-0000-4000-8000-000000902001';
    other_id uuid := '00000000-0000-4000-8000-000000902003';
    stock_before integer;
    stock_after integer;
    orders_before bigint;
    orders_after bigint;
    je_before bigint;
    je_after bigint;
    res jsonb;
    draft_tok uuid;
    cancel_res jsonb;
    confirm_res jsonb;
    confirm_replay jsonb;
    confirm_conflict jsonb;
BEGIN
    SELECT s.available_qty INTO stock_before
    FROM inventory.stock s
    JOIN catalog.store_items si ON si.stock_id = s.id
    WHERE si.id = 902002;
    SELECT count(*) INTO orders_before FROM commerce.orders;
    SELECT count(*) INTO je_before FROM finance.journal_entries;

    -- Non-owner rejected
    res := commerce.create_store_draft_order(other_id, 902002, ARRAY[902002::bigint], ARRAY[1], 'Test', 24);
    IF res <> '403'::jsonb THEN RAISE EXCEPTION 'Expected 403 for non-owner create, got %', res; END IF;

    -- Create draft order: MUST NOT reserve stock, hold funds, or create an order
    res := commerce.create_store_draft_order(owner_id, 902002, ARRAY[902002::bigint], ARRAY[1], 'مراجعة قبل الدفع', 24);
    IF res->>'status' <> 'open' OR (res->>'reservesStockOrFunds')::boolean IS NOT FALSE THEN
        RAISE EXCEPTION 'Unexpected draft order create result: %', res;
    END IF;
    draft_tok := (res->>'reviewToken')::uuid;

    SELECT s.available_qty INTO stock_after
    FROM inventory.stock s
    JOIN catalog.store_items si ON si.stock_id = s.id
    WHERE si.id = 902002;
    SELECT count(*) INTO orders_after FROM commerce.orders;
    SELECT count(*) INTO je_after FROM finance.journal_entries;
    IF stock_after <> stock_before OR orders_after <> orders_before OR je_after <> je_before THEN
        RAISE EXCEPTION 'Draft order mutated stock/orders/journal! stock=%->%, orders=%->%, je=%->%',
            stock_before, stock_after, orders_before, orders_after, je_before, je_after;
    END IF;

    -- Review link exposes boolean availability without stock balance
    res := commerce.get_draft_order_by_token(draft_tok);
    IF (res->>'itemsAvailable')::boolean IS NOT TRUE OR res::text LIKE '%available_qty%' OR res::text LIKE '%availableQty%' THEN
        RAISE EXCEPTION 'Unexpected review link payload: %', res;
    END IF;

    -- A changed price must not create an order or reserve stock.
    UPDATE catalog.store_items SET price_minor = price_minor + 1 WHERE id = 902002;
    confirm_conflict := commerce.confirm_draft_order(customer, draft_tok,
        '00000000-0000-4000-8000-000000916100', 'pickup', NULL, NULL, NULL, NULL);
    IF confirm_conflict IS DISTINCT FROM '409'::jsonb
       OR (SELECT count(*) FROM commerce.orders) IS DISTINCT FROM orders_before
       OR (SELECT available_qty FROM inventory.stock WHERE id = (SELECT stock_id FROM catalog.store_items WHERE id = 902002)) IS DISTINCT FROM stock_before
    THEN RAISE EXCEPTION 'Changed draft price was accepted or changed stock: %', confirm_conflict; END IF;
    UPDATE catalog.store_items SET price_minor = price_minor - 1 WHERE id = 902002;

    -- Confirm draft order as Customer -> creates real order via canonical create_order_with_coupon
    confirm_res := commerce.confirm_draft_order(
        customer, draft_tok,
        '00000000-0000-4000-8000-000000916101', 'pickup', NULL, NULL, NULL, NULL
    );
    IF confirm_res->>'status' <> 'converted' OR (confirm_res->>'orderId')::bigint < 1 THEN
        RAISE EXCEPTION 'Expected converted draft order, got %', confirm_res;
    END IF;

    -- Idempotent replay with same request_key returns same orderId
    confirm_replay := commerce.confirm_draft_order(
        customer, draft_tok,
        '00000000-0000-4000-8000-000000916101', 'pickup', NULL, NULL, NULL, NULL
    );
    IF confirm_replay->>'orderId' IS DISTINCT FROM confirm_res->>'orderId' THEN
        RAISE EXCEPTION 'Expected idempotent replay orderId %, got %', confirm_res->>'orderId', confirm_replay->>'orderId';
    END IF;

    -- Reusing a reference with different delivery intent must not confirm it.
    confirm_conflict := commerce.confirm_draft_order(customer, draft_tok,
        '00000000-0000-4000-8000-000000916101', 'delivery', 1, 'Changed', 'Recipient', 'bthwani');
    IF confirm_conflict IS DISTINCT FROM '409'::jsonb THEN
        RAISE EXCEPTION 'Changed confirmation intent was replayed';
    END IF;

    -- Different request_key on already-converted draft returns 409
    confirm_conflict := commerce.confirm_draft_order(
        customer, draft_tok,
        '00000000-0000-4000-8000-000000916102', 'pickup', NULL, NULL, NULL, NULL
    );
    IF confirm_conflict <> '409'::jsonb THEN
        RAISE EXCEPTION 'Expected 409 on re-confirm with new key, got %', confirm_conflict;
    END IF;

    -- Independent drafts use independent checkout commitments, even when a
    -- caller chooses the same confirmation reference for both drafts.
    res := commerce.create_store_draft_order(owner_id, 902002, ARRAY[902002::bigint], ARRAY[1], NULL, 24);
    confirm_replay := commerce.confirm_draft_order(
        customer, (res->>'reviewToken')::uuid,
        '00000000-0000-4000-8000-000000916101', 'pickup', NULL, NULL, NULL, NULL
    );
    IF confirm_replay->>'status' IS DISTINCT FROM 'converted'
       OR (confirm_replay->>'orderId')::bigint IS NULL
       OR confirm_replay->>'orderId' = confirm_res->>'orderId'
       OR (SELECT count(*) FROM commerce.orders) <> orders_before + 2
    THEN RAISE EXCEPTION 'Independent drafts must create distinct orders'; END IF;

    -- Cancel flow: create another draft, cancel it, then confirm must fail with 409
    res := commerce.create_store_draft_order(owner_id, 902002, ARRAY[902002::bigint], ARRAY[1], NULL, 24);
    cancel_res := commerce.cancel_store_draft_order(owner_id, 902002, (res->>'id')::bigint, 1);
    IF cancel_res->>'status' <> 'cancelled' THEN
        RAISE EXCEPTION 'Expected cancelled draft, got %', cancel_res;
    END IF;
    confirm_conflict := commerce.confirm_draft_order(
        customer, (res->>'reviewToken')::uuid,
        '00000000-0000-4000-8000-000000916103', 'pickup', NULL, NULL, NULL, NULL
    );
    IF confirm_conflict <> '409'::jsonb THEN
        RAISE EXCEPTION 'Expected 409 confirming cancelled draft, got %', confirm_conflict;
    END IF;
END;
$test$;

ROLLBACK;
