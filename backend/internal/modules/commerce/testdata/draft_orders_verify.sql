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
    reviewed jsonb;
    reviewed_token uuid;
    reviewed_request uuid := '00000000-0000-4000-8000-000000916104';
    reviewed_order bigint;
    binding bigint;
    replay bigint;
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

    -- A reviewed draft must be saved for the same customer and token before
    -- binding. The order and conversion share the caller's transaction.
    res := commerce.create_store_draft_order(owner_id, 902002, ARRAY[902002::bigint], ARRAY[1], NULL, 24);
    reviewed_token := (res->>'reviewToken')::uuid;
    reviewed := jsonb_build_object(
      'requestId', reviewed_request, 'draftToken', reviewed_token, 'storeId', 902002,
      'items', jsonb_build_array(jsonb_build_object('itemId', 902002, 'quantity', 1,
        'expected', jsonb_build_object('title', res->'items'->0->>'title',
          'unit', res->'items'->0->>'unit', 'currency', res->>'currency', 'priceMinor', (res->'items'->0->>'unitPriceMinor')::bigint))),
      'expectedTotalMinor', (res->>'subtotalMinor')::bigint, 'handoverMethod', 'pickup'
    );
    IF commerce.bind_reviewed_draft(customer, reviewed_token, reviewed_request, reviewed, NULL) <> -1 THEN
      RAISE EXCEPTION 'Unsaved draft review was accepted'; END IF;
    IF commerce.save_checkout_attempt(customer, reviewed_request, reviewed) <> 1 THEN
      RAISE EXCEPTION 'Could not save draft review'; END IF;
    IF commerce.bind_reviewed_draft(other_id, reviewed_token, reviewed_request, reviewed, NULL) <> -1
      OR commerce.bind_reviewed_draft(customer, draft_tok, reviewed_request, reviewed, NULL) <> -1
      OR commerce.bind_reviewed_draft(customer, reviewed_token, reviewed_request,
        reviewed || '{"expectedTotalMinor":0}'::jsonb, NULL) <> -1
    THEN RAISE EXCEPTION 'Conflicting draft review was accepted'; END IF;
    IF commerce.bind_reviewed_draft(customer, reviewed_token, reviewed_request, reviewed, NULL) <> 1 THEN
      RAISE EXCEPTION 'Draft review was rejected'; END IF;
    reviewed_order := commerce.create_order_with_tender(customer, 902002, reviewed_request,
      ARRAY[902002::bigint], ARRAY[1], 'pickup', NULL, NULL, NULL, NULL, NULL, NULL, NULL, 'wallet', false);
    IF reviewed_order IS NULL OR reviewed_order <= 0 THEN RAISE EXCEPTION 'Reviewed order failed'; END IF;
    binding := commerce.bind_reviewed_draft(customer, reviewed_token, reviewed_request, reviewed, reviewed_order);
    replay := commerce.bind_reviewed_draft(customer, reviewed_token, reviewed_request, reviewed, NULL);
    IF binding <> 1 OR replay <> 1 OR NOT EXISTS (SELECT FROM commerce.draft_orders WHERE review_token=reviewed_token
        AND converted_order_id=reviewed_order AND converted_by=902001)
    THEN RAISE EXCEPTION 'Reviewed draft conversion or replay failed: binding %, replay %, order %', binding, replay, reviewed_order; END IF;

    -- Cancellation prevents a later binding, even with a saved review.
    PERFORM commerce.close_checkout_attempt(customer, reviewed_request);
    res := commerce.create_store_draft_order(owner_id, 902002, ARRAY[902002::bigint], ARRAY[1], NULL, 24);
    cancel_res := commerce.cancel_store_draft_order(owner_id, 902002, (res->>'id')::bigint, 1);
    IF cancel_res->>'status' <> 'cancelled' THEN
        RAISE EXCEPTION 'Expected cancelled draft, got %', cancel_res;
    END IF;
    reviewed_token := (res->>'reviewToken')::uuid;
    reviewed_request := '00000000-0000-4000-8000-000000916103';
    reviewed := reviewed || jsonb_build_object('draftToken', reviewed_token, 'requestId', reviewed_request);
    IF commerce.save_checkout_attempt(customer, reviewed_request, reviewed) <> 1
      OR commerce.bind_reviewed_draft(customer, reviewed_token, reviewed_request, reviewed, NULL) <> -1
    THEN RAISE EXCEPTION 'Cancelled draft was accepted'; END IF;
END;
$test$;

ROLLBACK;
