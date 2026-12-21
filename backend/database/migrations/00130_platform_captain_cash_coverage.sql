-- +goose Up
-- Only explicitly selected, captured synthetic cash terms permit platform COD.
-- Historical orders remain wallet/legacy by default. No provider is activated.
ALTER TABLE finance.store_agreement_versions DROP CONSTRAINT store_agreement_versions_payment_mode_check,
    ADD CONSTRAINT store_agreement_versions_payment_mode_check CHECK (payment_mode IN ('wallet','cash'));

CREATE TABLE finance.order_tenders (
    order_id bigint PRIMARY KEY REFERENCES commerce.orders(id),
    mode text NOT NULL CHECK (mode='cash')
);
CREATE TRIGGER immutable_order_tender BEFORE UPDATE OR DELETE ON finance.order_tenders
    FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();
CREATE TABLE finance.cod_reservations (
    order_id bigint NOT NULL REFERENCES commerce.orders(id),
    assignment_revision bigint NOT NULL CHECK (assignment_revision>0),
    captain_person_id bigint NOT NULL REFERENCES fulfillment.captains(person_id),
    account_id bigint NOT NULL REFERENCES finance.accounts(id),
    currency text NOT NULL CHECK (currency ~ '^[A-Z]{3}$'),
    amount_minor bigint NOT NULL CHECK (amount_minor BETWEEN 1 AND 9007199254740991),
    state text NOT NULL CHECK (state IN ('reserved','released','collected')),
    PRIMARY KEY(order_id,assignment_revision)
);
CREATE UNIQUE INDEX cod_one_active_reservation ON finance.cod_reservations(order_id) WHERE state='reserved';
CREATE INDEX cod_reserved_account ON finance.cod_reservations(account_id) WHERE state='reserved';
REVOKE ALL ON finance.order_tenders,finance.cod_reservations FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.platform_cash_selected(target_order bigint)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT EXISTS (
        SELECT FROM finance.order_tenders s JOIN commerce.orders o ON o.id=s.order_id
        JOIN finance.order_commission_terms t ON t.order_id=o.id
        JOIN finance.store_agreement_versions v ON v.id=t.agreement_version_id
        WHERE s.order_id=target_order AND s.mode='cash' AND o.delivery_source='bthwani'
          AND o.handover_method='delivery' AND o.total_minor>0
          AND v.scope='synthetic_preview' AND v.payment_mode='cash' AND v.currency=o.currency
    );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.platform_cash_selected(bigint) FROM PUBLIC,scope_runtime;

-- Historical receipts keep their original shape. New platform receipts
-- explicitly identify the retention model so no handover is offered.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.cod_custody_json(rec finance.cod_custody)
RETURNS jsonb LANGUAGE sql STABLE SET search_path=pg_catalog AS $$
    SELECT jsonb_build_object(
        'orderId',rec.order_id,'captainPersonId',rec.captain_person_id,'storeId',rec.store_id,
        'currency',rec.currency,'amountMinor',rec.amount_minor,'status',rec.status,
        'collectEntryId',rec.collect_entry_id,'collectedAt',rec.collected_at,
        'handoverEntryId',rec.handover_entry_id,'handedOverAt',rec.handed_over_at
    ) || CASE WHEN EXISTS (SELECT FROM finance.order_tenders t WHERE t.order_id=rec.order_id)
              THEN jsonb_build_object('collectionMode','retain') ELSE '{}'::jsonb END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION commerce.create_order_with_tender(
    subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[],
    handover_method text, service_area_id bigint, delivery_address text, recipient_name text,
    requested_source text, pickup_branch uuid, pickup_revision bigint, coupon_code text, tender text
)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE result bigint; mode text; existing boolean;
BEGIN
    IF tender IS NULL OR tender NOT IN ('wallet','cash') THEN RETURN -2; END IF;
    -- The wrapped order, stock and coupon writes roll back together on mismatch.
    existing := commerce.customer_order_request(subject,request_key)>0;
    result := commerce.create_order_with_coupon(subject,target_store,request_key,item_ids,quantities,
        handover_method,service_area_id,delivery_address,recipient_name,requested_source,
        pickup_branch,pickup_revision,coupon_code);
    IF result<=0 THEN RETURN result; END IF;
    SELECT coalesce(v.payment_mode,'wallet') INTO mode FROM finance.order_commission_terms t
    LEFT JOIN finance.store_agreement_versions v ON v.id=t.agreement_version_id WHERE t.order_id=result;
    IF mode IS NULL OR mode<>tender THEN
        RAISE EXCEPTION 'Tender does not match captured terms' USING ERRCODE='BT002';
    END IF;
    IF tender='cash' THEN
        IF NOT EXISTS (SELECT FROM commerce.orders o WHERE o.id=result AND o.delivery_source='bthwani'
                       AND o.handover_method='delivery' AND o.total_minor>0) THEN
            RAISE EXCEPTION 'Cash requires platform delivery' USING ERRCODE='BT002';
        END IF;
        IF existing AND NOT EXISTS (SELECT FROM finance.order_tenders s WHERE s.order_id=result AND s.mode='cash') THEN
            RAISE EXCEPTION 'Missing original cash selection' USING ERRCODE='BT002';
        END IF;
        INSERT INTO finance.order_tenders VALUES(result,'cash') ON CONFLICT DO NOTHING;
    ELSIF EXISTS (SELECT FROM finance.order_tenders WHERE order_id=result) THEN
        RAISE EXCEPTION 'Conflicting tender' USING ERRCODE='BT002';
    END IF;
    RETURN result;
EXCEPTION WHEN SQLSTATE 'BT002' THEN RETURN -1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.create_order_with_tender(uuid,bigint,uuid,bigint[],integer[],text,bigint,text,text,text,uuid,bigint,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION commerce.create_order_with_tender(uuid,bigint,uuid,bigint[],integer[],text,bigint,text,text,text,uuid,bigint,text,text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.reserve_platform_cod(target_order bigint, captain bigint, revision bigint)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE ord commerce.orders%ROWTYPE; acc bigint; balance bigint; reserved numeric;
BEGIN
    IF NOT finance.platform_cash_selected(target_order) THEN RETURN false; END IF;
    SELECT * INTO STRICT ord FROM commerce.orders WHERE id=target_order;
    acc:=finance.ensure_account('captain',captain,'available',ord.currency);
    SELECT balance_minor INTO balance FROM finance.accounts WHERE id=acc FOR UPDATE;
    SELECT coalesce(sum(amount_minor),0) INTO reserved FROM finance.cod_reservations
      WHERE account_id=acc AND state='reserved';
    IF balance::numeric-reserved<ord.total_minor THEN RETURN false; END IF;
    INSERT INTO finance.cod_reservations VALUES(target_order,revision,captain,acc,ord.currency,ord.total_minor,'reserved');
    RETURN true;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.reserve_platform_cod(bigint,bigint,bigint) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.release_platform_cod(target_order bigint)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
    PERFORM a.id FROM finance.accounts a JOIN finance.cod_reservations r ON r.account_id=a.id
      WHERE r.order_id=target_order AND r.state='reserved' ORDER BY a.id FOR UPDATE OF a;
    UPDATE finance.cod_reservations SET state='released' WHERE order_id=target_order AND state='reserved';
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.release_platform_cod(bigint) FROM PUBLIC,scope_runtime;

-- Called only from the authorized collection operation while holding the order
-- and delivery locks. Cash remains with the Captain. Debit the reserved
-- liability and credit clearing once, then settle under the original terms.
-- +goose StatementBegin
CREATE FUNCTION finance.collect_platform_cod(captain bigint,target_order bigint,request_key uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE ord commerce.orders%ROWTYPE; res finance.cod_reservations%ROWTYPE;
    rec finance.cod_custody%ROWTYPE; clearing bigint; entry bigint; balance bigint;
BEGIN
    IF NOT finance.platform_cash_selected(target_order) THEN RETURN '409'::jsonb; END IF;
    SELECT * INTO STRICT ord FROM commerce.orders WHERE id=target_order;
    SELECT * INTO res FROM finance.cod_reservations WHERE order_id=target_order
      AND captain_person_id=captain AND state='reserved' FOR UPDATE;
    IF NOT FOUND OR res.currency<>ord.currency OR res.amount_minor<>ord.total_minor THEN RETURN '409'::jsonb; END IF;
    IF NOT EXISTS (SELECT FROM fulfillment.deliveries WHERE order_id=target_order AND captain_id=captain AND stage='delivered')
       OR EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key='order_hold:'||target_order::text)
       OR EXISTS (SELECT FROM finance.cod_custody WHERE order_id=target_order) THEN RETURN '409'::jsonb; END IF;
    clearing:=finance.ensure_account('platform',0,'clearing',ord.currency);
    PERFORM id FROM finance.accounts WHERE id IN (res.account_id,clearing) ORDER BY id FOR UPDATE;
    SELECT balance_minor INTO balance FROM finance.accounts WHERE id=res.account_id;
    IF balance < (SELECT sum(amount_minor) FROM finance.cod_reservations WHERE account_id=res.account_id AND state='reserved')
       THEN RETURN '409'::jsonb; END IF;
    entry:=finance.next_entry('cod_collect:'||request_key::text,'cod_collect',target_order,ord.currency,ord.total_minor);
    INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES
        (entry,res.account_id,-ord.total_minor),(entry,clearing,ord.total_minor);
    UPDATE finance.accounts SET balance_minor=balance_minor-ord.total_minor WHERE id=res.account_id;
    UPDATE finance.accounts SET balance_minor=balance_minor+ord.total_minor WHERE id=clearing;
    UPDATE finance.cod_reservations SET state='collected' WHERE order_id=target_order AND assignment_revision=res.assignment_revision;
    INSERT INTO finance.cod_custody(order_id,captain_person_id,store_id,currency,amount_minor,status,collect_request_id,collect_entry_id)
    VALUES(target_order,captain,ord.store_id,ord.currency,ord.total_minor,'collected',request_key,entry) RETURNING * INTO rec;
    RETURN finance.cod_custody_json(rec);
EXCEPTION WHEN unique_violation THEN RETURN '409'::jsonb;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.collect_platform_cod(bigint,bigint,uuid) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.hold_order_payment(subject uuid, target_order bigint, request_key uuid)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    ord commerce.orders%ROWTYPE;
    idem_key text;
    existing_id bigint;
    cust_acc bigint;
    escrow_acc bigint;
    cust_bal bigint;
    new_entry_id bigint;
BEGIN
    SELECT o.* INTO ord
    FROM commerce.orders o
    JOIN identity.identity_links l ON l.person_id = o.customer_person_id AND l.provider_subject = subject
    WHERE o.id = target_order
    FOR UPDATE OF o;
    IF NOT FOUND THEN RETURN 0; END IF;

    idem_key := 'order_hold:' || target_order::text;
    SELECT id INTO existing_id FROM finance.journal_entries WHERE idempotency_key = idem_key;
    IF FOUND THEN RETURN existing_id; END IF;

    IF EXISTS (SELECT FROM finance.order_tenders WHERE order_id=target_order AND mode='cash') OR
       EXISTS (SELECT FROM finance.order_commission_terms t JOIN finance.store_agreement_versions v
               ON v.id=t.agreement_version_id WHERE t.order_id=target_order AND v.payment_mode='cash')
    THEN RETURN -1; END IF;
    IF ord.total_minor = 0 OR NOT EXISTS (SELECT FROM finance.order_commission_terms WHERE order_id = target_order) OR
       ord.status NOT IN ('pending', 'accepted', 'ready') THEN
        RETURN -1;
    END IF;

    cust_acc := finance.ensure_account('customer', ord.customer_person_id, 'available', ord.currency);
    escrow_acc := finance.ensure_account('platform', 0, 'escrow', ord.currency);

    PERFORM id FROM finance.accounts WHERE id IN (cust_acc, escrow_acc) ORDER BY id FOR UPDATE;

    SELECT balance_minor INTO cust_bal FROM finance.accounts WHERE id = cust_acc;
    IF cust_bal < ord.total_minor THEN
        RETURN -3;
    END IF;

    new_entry_id := finance.next_entry(idem_key, 'order_hold', target_order, ord.currency, ord.total_minor);
    INSERT INTO finance.postings (entry_id, account_id, amount_minor) VALUES
        (new_entry_id, cust_acc, -ord.total_minor),
        (new_entry_id, escrow_acc, ord.total_minor);

    UPDATE finance.accounts SET balance_minor = balance_minor - ord.total_minor WHERE id = cust_acc;
    UPDATE finance.accounts SET balance_minor = balance_minor + ord.total_minor WHERE id = escrow_acc;

    RETURN new_entry_id;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION fulfillment.transition(subject uuid, target_order bigint, expected bigint,
                                       action text, target_store bigint)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    ord commerce.orders%ROWTYPE;
    task fulfillment.deliveries%ROWTYPE;
    actor bigint;
    owner_person bigint;
    next_revision bigint;
    offer_window constant interval := interval '5 minutes';
BEGIN
    IF expected IS NULL OR expected < 1 OR action IS NULL THEN RETURN -1; END IF;
    SELECT person_id INTO actor FROM identity.identity_links
    WHERE provider_subject = subject FOR SHARE;
    IF NOT FOUND THEN RETURN 0; END IF;

    SELECT * INTO ord FROM commerce.orders WHERE id = target_order FOR UPDATE;
    IF NOT FOUND THEN RETURN 0; END IF;
    SELECT * INTO task FROM fulfillment.deliveries WHERE order_id = target_order;
    SELECT m.person_id INTO owner_person FROM merchants.store_owners so
    JOIN merchants.merchants m ON m.id = so.merchant_id
    WHERE so.store_id = ord.store_id AND m.state = 'active' FOR SHARE OF so,m;
    IF NOT FOUND AND action NOT IN ('receive','pickup') THEN RETURN 0; END IF;

    IF action IN ('authorize','reoffer') THEN
        IF target_store IS DISTINCT FROM ord.store_id OR actor IS DISTINCT FROM owner_person THEN RETURN 0; END IF;
        PERFORM 1 FROM identity.store_access_grants WHERE store_id = target_store
            AND person_id = actor AND revoked_at IS NULL FOR SHARE;
        IF NOT FOUND THEN RETURN 0; END IF;
    ELSIF action IN ('request','withdraw','receive') THEN
        IF actor <> ord.customer_person_id OR target_store IS NOT NULL THEN RETURN 0; END IF;
    ELSIF action IN ('claim','pickup','decline') THEN
        IF target_store IS NOT NULL OR actor = ord.customer_person_id OR actor = owner_person OR
           (task.captain_id IS DISTINCT FROM actor AND
             NOT (action = 'claim' AND task.stage IS NOT DISTINCT FROM 'offered') AND
             NOT (action = 'decline' AND ord.revision - 1 = expected AND EXISTS(
                 SELECT FROM fulfillment.events e WHERE e.order_id=target_order AND e.revision=ord.revision
                 AND e.actor_id=actor AND e.action='decline'
             ))) THEN RETURN 0; END IF;
        PERFORM 1 FROM fulfillment.captains c
        WHERE c.person_id=actor AND c.active
          AND (ord.delivery_source='bthwani' OR EXISTS (
              SELECT FROM fulfillment.memberships ms
              WHERE ms.person_id=c.person_id AND ms.store_id=ord.store_id AND ms.active
              FOR SHARE OF ms))
          AND (task.captain_id=actor OR action='decline' OR c.available_until > clock_timestamp())
        FOR SHARE OF c;
        IF NOT FOUND THEN RETURN 0; END IF;
    ELSE
        RETURN -1;
    END IF;

    IF ord.revision <> expected THEN
        IF ord.revision - 1 = expected AND EXISTS (
            SELECT FROM fulfillment.events e WHERE e.order_id = target_order AND e.revision = ord.revision
            AND e.actor_id = actor AND e.action = $4
        ) THEN RETURN ord.revision; END IF;
        RETURN -1;
    END IF;

    IF ord.status <> 'ready' THEN RETURN -1; END IF;

    IF action = 'request' AND (task.order_id IS NULL OR task.stage = 'withdrawn' OR
       (task.stage = 'offered' AND task.offer_expires_at <= clock_timestamp())) THEN
        IF ord.handover_method IS DISTINCT FROM 'delivery' THEN RETURN -1; END IF;
        IF NOT EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key = 'order_hold:' || target_order::text)
           AND NOT finance.platform_cash_selected(target_order) THEN RETURN -1; END IF;
        IF NOT EXISTS (SELECT FROM fulfillment.captains c
               LEFT JOIN fulfillment.memberships ms ON ms.person_id=c.person_id
                   AND ms.store_id=ord.store_id AND ms.active
               WHERE c.active AND c.person_id NOT IN (actor,owner_person)
                 AND c.available_until > clock_timestamp()
                 AND (ord.delivery_source='bthwani' OR ms.person_id IS NOT NULL))
        THEN RETURN -1; END IF;
        INSERT INTO fulfillment.deliveries(order_id,stage,offer_expires_at)
        VALUES (target_order,'offered',clock_timestamp() + offer_window)
        ON CONFLICT (order_id) DO UPDATE SET stage = 'offered', offer_expires_at = excluded.offer_expires_at;
    ELSIF action = 'withdraw' AND task.stage = 'offered' THEN
        UPDATE fulfillment.deliveries SET stage = 'withdrawn', offer_expires_at = NULL WHERE order_id = target_order;
    ELSIF action = 'claim' AND task.stage = 'offered' THEN
        IF ord.handover_method IS DISTINCT FROM 'delivery' OR task.offer_expires_at <= clock_timestamp() THEN RETURN -1; END IF;
        IF finance.platform_cash_selected(target_order) AND
           NOT finance.reserve_platform_cod(target_order, actor, ord.revision + 1) THEN RETURN -1; END IF;
        UPDATE fulfillment.deliveries SET stage = 'assigned', captain_id = actor, offer_expires_at = NULL
        WHERE order_id = target_order AND offer_expires_at > clock_timestamp();
        IF NOT FOUND THEN
            -- The offer may expire while waiting for the coverage account.
            PERFORM finance.release_platform_cod(target_order);
            RETURN -1;
        END IF;
    ELSIF action = 'decline' AND task.stage = 'assigned' THEN
        PERFORM finance.release_platform_cod(target_order);
        UPDATE fulfillment.deliveries SET stage='withdrawn', captain_id=NULL, offer_expires_at=NULL
        WHERE order_id=target_order;
    ELSIF action = 'reoffer' AND task.stage IN ('assigned','authorized') THEN
        PERFORM finance.release_platform_cod(target_order);
        IF ord.handover_method = 'delivery' THEN
            UPDATE fulfillment.deliveries SET stage = 'offered', captain_id = NULL,
                offer_expires_at = clock_timestamp() + offer_window WHERE order_id = target_order;
        ELSE
            UPDATE fulfillment.deliveries SET stage = 'withdrawn', captain_id = NULL,
                offer_expires_at = NULL WHERE order_id = target_order;
        END IF;
    ELSIF action = 'authorize' AND task.stage = 'assigned' THEN
        PERFORM 1 FROM fulfillment.captains c
        WHERE c.person_id=task.captain_id AND c.active
          AND (ord.delivery_source='bthwani' OR EXISTS (
              SELECT FROM fulfillment.memberships ms
              WHERE ms.person_id=c.person_id AND ms.store_id=ord.store_id AND ms.active
              FOR SHARE OF ms))
        FOR SHARE OF c;
        IF NOT FOUND THEN RETURN -1; END IF;
        UPDATE fulfillment.deliveries SET stage = 'authorized' WHERE order_id = target_order;
    ELSIF action = 'pickup' AND task.stage = 'authorized' THEN
        UPDATE fulfillment.deliveries SET stage = 'picked_up' WHERE order_id = target_order;
    ELSIF action = 'receive' AND task.stage = 'picked_up' THEN
        UPDATE fulfillment.deliveries SET stage = 'delivered' WHERE order_id = target_order;
    ELSE
        RETURN -1;
    END IF;
    next_revision := commerce.advance_delivery(target_order, action = 'receive');
    INSERT INTO fulfillment.events(order_id,revision,actor_id,action)
    VALUES (target_order,next_revision,actor,action);
    RETURN next_revision;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.record_cod_collection(
    subject uuid,
    target_order bigint,
    request_key uuid
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    actor bigint;
    existing_rec finance.cod_custody%ROWTYPE;
    ord commerce.orders%ROWTYPE;
    del fulfillment.deliveries%ROWTYPE;
    clearing_acc bigint;
    escrow_acc bigint;
    new_entry_id bigint;
    rec finance.cod_custody%ROWTYPE;
BEGIN
    IF subject IS NULL OR target_order IS NULL OR target_order < 1 OR request_key IS NULL THEN
        RETURN '400'::jsonb;
    END IF;

    SELECT c.person_id INTO actor
    FROM identity.identity_links l
    JOIN fulfillment.captains c ON c.person_id = l.person_id
    WHERE l.provider_subject = subject AND c.active = true
    FOR SHARE OF l, c;
    IF NOT FOUND THEN
        RETURN '404'::jsonb;
    END IF;

    SELECT * INTO existing_rec
    FROM finance.cod_custody
    WHERE collect_request_id = request_key;
    IF FOUND THEN
        IF existing_rec.order_id = target_order AND existing_rec.captain_person_id = actor THEN
            RETURN finance.cod_custody_json(existing_rec);
        END IF;
        RETURN '409'::jsonb;
    END IF;

    SELECT * INTO ord
    FROM commerce.orders
    WHERE id = target_order
    FOR UPDATE;
    IF NOT FOUND THEN
        RETURN '404'::jsonb;
    END IF;

    -- Another attempt may have committed while this transaction waited for
    -- the order lock. Return its original receipt for the same request.
    SELECT * INTO existing_rec FROM finance.cod_custody WHERE collect_request_id=request_key;
    IF FOUND THEN
        IF existing_rec.order_id=target_order AND existing_rec.captain_person_id=actor THEN
            RETURN finance.cod_custody_json(existing_rec);
        END IF;
        RETURN '409'::jsonb;
    END IF;

    SELECT * INTO del
    FROM fulfillment.deliveries
    WHERE order_id = target_order
    FOR UPDATE;
    IF NOT FOUND OR del.captain_id IS DISTINCT FROM actor THEN
        RETURN '404'::jsonb;
    END IF;

    -- Platform Captains retain cash against their reserved balance.
    -- Historical receipts are reconciled above without creating new postings.
    IF ord.delivery_source = 'bthwani' THEN
        RETURN finance.collect_platform_cod(actor, ord.id, request_key);
    END IF;
    IF del.stage <> 'delivered' OR ord.total_minor < 1 THEN
        RETURN '409'::jsonb;
    END IF;

    IF EXISTS (SELECT 1 FROM finance.cod_custody WHERE order_id = target_order) THEN
        RETURN '409'::jsonb;
    END IF;

    -- Do not allow COD cash collection on wallet-paid orders that already hold escrow.
    IF EXISTS (
        SELECT 1 FROM finance.journal_entries
        WHERE reference_type = 'order_hold' AND reference_id = target_order
    ) THEN
        RETURN '409'::jsonb;
    END IF;

    clearing_acc := finance.ensure_account('platform', 0, 'clearing', ord.currency);
    escrow_acc := finance.ensure_account('captain', actor, 'escrow', ord.currency);

    PERFORM id FROM finance.accounts WHERE id IN (clearing_acc, escrow_acc) ORDER BY id FOR UPDATE;

    new_entry_id := finance.next_entry(
        'cod_collect:' || request_key::text,
        'cod_collect',
        target_order,
        ord.currency,
        ord.total_minor
    );
    INSERT INTO finance.postings (entry_id, account_id, amount_minor) VALUES
        (new_entry_id, clearing_acc, -ord.total_minor),
        (new_entry_id, escrow_acc, ord.total_minor);

    UPDATE finance.accounts SET balance_minor = balance_minor - ord.total_minor WHERE id = clearing_acc;
    UPDATE finance.accounts SET balance_minor = balance_minor + ord.total_minor WHERE id = escrow_acc;

    INSERT INTO finance.cod_custody (
        order_id, captain_person_id, store_id, currency, amount_minor,
        status, collect_request_id, collect_entry_id
    ) VALUES (
        target_order, actor, ord.store_id, ord.currency, ord.total_minor,
        'collected', request_key, new_entry_id
    )
    RETURNING * INTO rec;

    RETURN finance.cod_custody_json(rec);
EXCEPTION WHEN unique_violation THEN
    RETURN '409'::jsonb;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.settle_completed_order(
    subject uuid,
    target_store bigint,
    target_order bigint,
    commission_bps integer
)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    ord commerce.orders%ROWTYPE;
    owner_merchant bigint;
    is_op boolean;
    idem_key text;
    existing_id bigint;
    existing_bps integer;
    fee bigint;
    merchant_net bigint;
    escrow_acc bigint;
    merch_acc bigint;
    rev_acc bigint;
    new_entry_id bigint;
    cash_handed_over boolean;
    platform_collected boolean;
BEGIN
    IF commission_bps IS NULL OR commission_bps < 0 OR commission_bps > 5000 THEN
        RETURN -3;
    END IF;

    SELECT o.* INTO ord
    FROM commerce.orders o
    WHERE o.id = target_order AND o.store_id = target_store
    FOR UPDATE OF o;
    IF NOT FOUND THEN RETURN 0; END IF;

    SELECT so.merchant_id INTO owner_merchant
    FROM merchants.store_owners so
    JOIN merchants.merchants m ON m.id = so.merchant_id AND m.state = 'active'
    WHERE so.store_id = target_store;
    IF NOT FOUND THEN RETURN 0; END IF;

    SELECT EXISTS (
        SELECT 1 FROM identity.identity_links l
        JOIN operators.operators op ON op.person_id = l.person_id
        WHERE l.provider_subject = subject AND op.state = 'active'
    ) INTO is_op;

    IF NOT is_op AND NOT EXISTS (
        SELECT 1 FROM merchants.store_owners so
        JOIN merchants.merchants m ON m.id = so.merchant_id AND m.state = 'active'
        JOIN identity.identity_links l ON l.person_id = m.person_id
        JOIN identity.store_access_grants g ON g.store_id = so.store_id AND g.person_id = m.person_id AND g.revoked_at IS NULL
        WHERE so.store_id = target_store AND l.provider_subject = subject
    ) THEN
        RETURN 0;
    END IF;

    idem_key := 'order_settle:' || target_order::text;
    SELECT id, settled_commission_bps INTO existing_id, existing_bps
    FROM finance.journal_entries WHERE idempotency_key = idem_key;
    IF FOUND THEN
        -- Legacy postings do not prove the exact requested rate; never infer it.
        IF existing_bps IS DISTINCT FROM commission_bps THEN RETURN -1; END IF;
        RETURN existing_id;
    END IF;

    -- A recorded handover is a distinct source of funds. Never infer it from
    -- delivery completion or substitute a wallet hold for cash evidence.
    SELECT EXISTS (
        SELECT FROM finance.cod_custody c
        JOIN finance.journal_entries collected ON collected.id=c.collect_entry_id
          AND collected.reference_type='cod_collect' AND collected.reference_id=target_order
          AND collected.currency=ord.currency AND collected.amount_minor=ord.total_minor
        JOIN finance.journal_entries handed ON handed.id=c.handover_entry_id
          AND handed.reference_type='cod_handover' AND handed.reference_id=target_order
          AND handed.currency=ord.currency AND handed.amount_minor=ord.total_minor
        WHERE c.order_id=target_order AND c.store_id=target_store
          AND c.status='handed_over' AND c.currency=ord.currency AND c.amount_minor=ord.total_minor
    ) INTO cash_handed_over;

    SELECT EXISTS (
        SELECT FROM finance.cod_custody c
        JOIN finance.cod_reservations r ON r.order_id=c.order_id AND r.captain_person_id=c.captain_person_id
          AND r.state='collected' AND r.currency=c.currency AND r.amount_minor=c.amount_minor
        JOIN finance.journal_entries e ON e.id=c.collect_entry_id AND e.reference_type='cod_collect'
          AND e.reference_id=c.order_id AND e.currency=c.currency AND e.amount_minor=c.amount_minor
        WHERE c.order_id=target_order AND c.store_id=target_store AND c.status='collected'
          AND c.currency=ord.currency AND c.amount_minor=ord.total_minor
          AND finance.platform_cash_selected(target_order)
    ) INTO platform_collected;

    IF (NOT cash_handed_over AND NOT platform_collected AND EXISTS (
           SELECT FROM finance.cod_custody WHERE order_id=target_order)) OR
       NOT EXISTS (SELECT FROM finance.order_commission_terms t
                   WHERE t.order_id = target_order AND t.commission_bps = settle_completed_order.commission_bps) OR
       ord.status <> 'completed' OR
       (NOT cash_handed_over AND NOT platform_collected AND NOT EXISTS (
           SELECT 1 FROM finance.journal_entries WHERE idempotency_key = 'order_hold:' || target_order::text)) OR
       ( (cash_handed_over OR platform_collected) AND EXISTS (
           SELECT 1 FROM finance.journal_entries WHERE idempotency_key = 'order_hold:' || target_order::text)) OR
       EXISTS (SELECT 1 FROM finance.journal_entries WHERE idempotency_key = 'order_release:' || target_order::text) THEN
        RETURN -1;
    END IF;

    fee := trunc((ord.total_minor::numeric * commission_bps::numeric) / 10000)::bigint;
    merchant_net := ord.total_minor - fee;

    IF cash_handed_over OR platform_collected THEN
        escrow_acc := finance.ensure_account('platform', 0, 'clearing', ord.currency);
    ELSE
        escrow_acc := finance.ensure_account('platform', 0, 'escrow', ord.currency);
    END IF;
    merch_acc := finance.ensure_account('merchant', owner_merchant, 'available', ord.currency);
    IF fee > 0 THEN
        rev_acc := finance.ensure_account('platform', 0, 'revenue', ord.currency);
    END IF;

    PERFORM id FROM finance.accounts WHERE id = ANY(ARRAY[escrow_acc, merch_acc, rev_acc]) ORDER BY id FOR UPDATE;

    new_entry_id := finance.next_entry(idem_key, 'order_settle', target_order, ord.currency, ord.total_minor);
    -- The receipt and its exact input are committed with the same postings.
    UPDATE finance.journal_entries SET settled_commission_bps = commission_bps
    WHERE id = new_entry_id;
    INSERT INTO finance.postings (entry_id, account_id, amount_minor) VALUES
        (new_entry_id, escrow_acc, -ord.total_minor),
        (new_entry_id, merch_acc, merchant_net);
    IF fee > 0 THEN
        INSERT INTO finance.postings (entry_id, account_id, amount_minor) VALUES
            (new_entry_id, rev_acc, fee);
        UPDATE finance.accounts SET balance_minor = balance_minor + fee WHERE id = rev_acc;
    END IF;

    UPDATE finance.accounts SET balance_minor = balance_minor - ord.total_minor WHERE id = escrow_acc;
    UPDATE finance.accounts SET balance_minor = balance_minor + merchant_net WHERE id = merch_acc;

    RETURN new_entry_id;
END;
$$;
-- +goose StatementEnd


-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.list_captain_cod_custody(subject uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    actor bigint;
    balances_json jsonb;
    coverage_json jsonb;
    pending_json jsonb;
    records_json jsonb;
BEGIN
    SELECT c.person_id INTO actor
    FROM identity.identity_links l
    JOIN fulfillment.captains c ON c.person_id = l.person_id
    WHERE l.provider_subject = subject AND c.active = true
    FOR SHARE OF l, c;
    IF NOT FOUND THEN
        RETURN '404'::jsonb;
    END IF;

    SELECT coalesce(jsonb_agg(
        jsonb_build_object(
            'currency', a.currency,
            'balanceMinor', a.balance_minor
        ) ORDER BY a.currency
    ), '[]'::jsonb)
    INTO balances_json
    FROM finance.accounts a
    WHERE a.owner_type = 'captain'
      AND a.owner_id = actor
      AND a.account_kind = 'escrow'
      AND a.balance_minor > 0;

    SELECT coalesce(jsonb_agg(jsonb_build_object(
        'currency', a.currency,
        'availableMinor', a.balance_minor - coalesce(r.amount,0),
        'reservedMinor', coalesce(r.amount,0)
    ) ORDER BY a.currency), '[]'::jsonb)
    INTO coverage_json
    FROM finance.accounts a
    LEFT JOIN (
        SELECT account_id, sum(amount_minor) AS amount
        FROM finance.cod_reservations WHERE state='reserved' AND captain_person_id=actor
        GROUP BY account_id
    ) r ON r.account_id=a.id
    WHERE a.owner_type='captain' AND a.owner_id=actor AND a.account_kind='available';

    SELECT coalesce(jsonb_agg(
        jsonb_build_object(
            'orderId', p.id,
            'storeId', p.store_id,
            'currency', p.currency,
            'totalMinor', p.total_minor
        ) ORDER BY p.id DESC
    ), '[]'::jsonb)
    INTO pending_json
    FROM (
        SELECT o.id, o.store_id, o.currency, o.total_minor
        FROM fulfillment.deliveries d
        JOIN commerce.orders o ON o.id = d.order_id
        WHERE d.captain_id = actor
          AND d.stage = 'delivered'
          AND (o.delivery_source IS DISTINCT FROM 'bthwani' OR
               (finance.platform_cash_selected(o.id) AND EXISTS (
                 SELECT FROM finance.cod_reservations r WHERE r.order_id=o.id
                 AND r.captain_person_id=actor AND r.state='reserved')))
          AND o.total_minor > 0
          AND NOT EXISTS (
              SELECT 1 FROM finance.journal_entries je
              WHERE je.reference_type = 'order_hold' AND je.reference_id = o.id
          )
          AND NOT EXISTS (
              SELECT 1 FROM finance.cod_custody cc
              WHERE cc.order_id = o.id
          )
        ORDER BY o.id DESC
        LIMIT 100
    ) p;

    SELECT coalesce(jsonb_agg(
        finance.cod_custody_json(r) ORDER BY r.collected_at DESC, r.order_id DESC
    ), '[]'::jsonb)
    INTO records_json
    FROM (
        SELECT * FROM finance.cod_custody
        WHERE captain_person_id = actor
        ORDER BY collected_at DESC, order_id DESC
        LIMIT 100
    ) r;

    RETURN jsonb_build_object(
        'balances', balances_json,
        'coverage', coverage_json,
        'pendingOrders', pending_json,
        'records', records_json
    );
END;
$$;
-- +goose StatementEnd


CREATE OR REPLACE VIEW finance.operator_unsettled_orders AS
SELECT o.id AS order_id, o.store_id, o.currency, o.total_minor, t.commission_bps
FROM commerce.orders o
LEFT JOIN finance.order_commission_terms t ON t.order_id=o.id
WHERE o.status='completed'
  AND (EXISTS (SELECT FROM finance.journal_entries e WHERE e.idempotency_key='order_hold:' || o.id::text)
       OR EXISTS (SELECT FROM finance.cod_custody c WHERE c.order_id=o.id
                  AND (c.status='handed_over' OR EXISTS (SELECT FROM finance.order_tenders s WHERE s.order_id=o.id AND s.mode='cash'))))
  AND NOT EXISTS (SELECT FROM finance.journal_entries e
      WHERE e.idempotency_key IN ('order_release:' || o.id::text,'order_settle:' || o.id::text));

-- +goose Down
-- Forward recovery preserves financial history.
