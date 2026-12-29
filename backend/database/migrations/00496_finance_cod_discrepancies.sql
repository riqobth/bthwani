-- +goose Up
-- A reported difference is evidence for review. It never creates a posting.
CREATE TABLE finance.cod_discrepancies (
 order_id bigint PRIMARY KEY REFERENCES commerce.orders(id),
 captain_person_id bigint NOT NULL REFERENCES fulfillment.captains(person_id),
 store_id bigint NOT NULL REFERENCES merchants.stores(id),
 currency text NOT NULL CHECK(currency ~ '^[A-Z]{3}$'),
 expected_minor bigint NOT NULL CHECK(expected_minor BETWEEN 1 AND 9007199254740991),
 net_cash_minor bigint NOT NULL CHECK(net_cash_minor BETWEEN 0 AND 9007199254740991),
 request_id uuid NOT NULL UNIQUE CHECK(request_id<>'00000000-0000-0000-0000-000000000000'),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK(net_cash_minor<>expected_minor)
);
-- +goose StatementBegin
CREATE FUNCTION finance.preserve_cod_discrepancy() RETURNS trigger
 LANGUAGE plpgsql SET search_path TO 'pg_catalog' AS $$
BEGIN RAISE EXCEPTION 'cash discrepancy evidence is immutable' USING ERRCODE='55000'; END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.preserve_cod_discrepancy() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.cod_discrepancy_json(r finance.cod_discrepancies) RETURNS jsonb
 LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $$
 SELECT jsonb_build_object('orderId',r.order_id,'captainPersonId',r.captain_person_id,
  'storeId',r.store_id,'currency',r.currency,'expectedMinor',r.expected_minor,
  'netCashMinor',r.net_cash_minor,'differenceMinor',r.net_cash_minor-r.expected_minor,
  'requestId',r.request_id,'createdAt',r.created_at,'status','under_review');
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.cod_discrepancy_json(r finance.cod_discrepancies) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.report_cod_discrepancy(subject uuid,target_order bigint,request_key uuid,net bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; o commerce.orders%ROWTYPE; d fulfillment.deliveries%ROWTYPE;
 r finance.cod_discrepancies%ROWTYPE; due bigint;
BEGIN
 IF target_order IS NULL OR target_order NOT BETWEEN 1 AND 9007199254740991 OR request_key IS NULL
  OR request_key='00000000-0000-0000-0000-000000000000' OR net IS NULL OR net NOT BETWEEN 0 AND 9007199254740991
 THEN RETURN '400'::jsonb; END IF;
 SELECT c.person_id INTO actor FROM identity.identity_links l
  JOIN fulfillment.captains c ON c.person_id=l.person_id AND c.active
  WHERE l.provider_subject=subject FOR SHARE OF l,c;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('finance:cod-collection:'||request_key::text,0));
 -- An active Captain may replay their own immutable receipt even if the
 -- assignment later changes. New reports still require the current assignment.
 SELECT * INTO r FROM finance.cod_discrepancies WHERE request_id=request_key;
 IF FOUND THEN
  IF (r.order_id,r.captain_person_id,r.net_cash_minor) IS DISTINCT FROM (target_order,actor,net)
  THEN RETURN '409'::jsonb; END IF;
  RETURN finance.cod_discrepancy_json(r);
 END IF;
 SELECT * INTO o FROM commerce.orders WHERE id=target_order FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO d FROM fulfillment.deliveries WHERE order_id=target_order FOR UPDATE;
 IF NOT FOUND OR d.captain_id IS DISTINCT FROM actor THEN RETURN '404'::jsonb; END IF;
 IF d.stage<>'delivered' OR EXISTS(SELECT FROM finance.cod_discrepancies WHERE order_id=target_order)
  OR EXISTS(SELECT FROM finance.cod_custody WHERE order_id=target_order OR collect_request_id=request_key)
  OR (o.delivery_source='bthwani' AND (NOT finance.platform_cash_selected(target_order)
    OR NOT EXISTS(SELECT FROM finance.cod_reservations WHERE order_id=target_order
       AND captain_person_id=actor AND state='reserved')))
  OR (EXISTS(SELECT FROM finance.journal_entries WHERE reference_type='order_hold' AND reference_id=target_order)
    AND NOT EXISTS(SELECT FROM finance.order_tender_splits WHERE order_id=target_order))
 THEN RETURN '409'::jsonb; END IF;
 SELECT cash_minor INTO due FROM finance.effective_order_tender(target_order);
 IF due IS NULL OR due<1 OR due=net THEN RETURN '409'::jsonb; END IF;
 IF o.delivery_source='bthwani' AND NOT EXISTS(SELECT FROM finance.cod_reservations
   WHERE order_id=target_order AND captain_person_id=actor AND state='reserved'
     AND amount_minor=due AND currency=o.currency) THEN RETURN '409'::jsonb; END IF;
 INSERT INTO finance.cod_discrepancies(order_id,captain_person_id,store_id,currency,expected_minor,net_cash_minor,request_id)
 VALUES(target_order,actor,o.store_id,o.currency,due,net,request_key) RETURNING * INTO r;
 RETURN finance.cod_discrepancy_json(r);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.report_cod_discrepancy(subject uuid,target_order bigint,request_key uuid,net bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.report_cod_discrepancy(subject uuid,target_order bigint,request_key uuid,net bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.record_cod_collection_actual(subject uuid, target_order bigint, request_key uuid, net bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    existing_rec finance.cod_custody%ROWTYPE;
    ord commerce.orders%ROWTYPE;
    del fulfillment.deliveries%ROWTYPE;
    clearing_acc bigint;
    escrow_acc bigint;
    new_entry_id bigint;
    cash_due bigint;
    rec finance.cod_custody%ROWTYPE;
    due bigint;
BEGIN
    IF subject IS NULL OR target_order IS NULL OR target_order < 1 OR request_key IS NULL OR net IS NULL OR net NOT BETWEEN 1 AND 9007199254740991 THEN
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

    PERFORM pg_advisory_xact_lock(hashtextextended('finance:cod-collection:'||request_key::text,0));
    IF EXISTS(SELECT FROM finance.cod_discrepancies WHERE request_id=request_key) THEN RETURN '409'::jsonb; END IF;

    SELECT * INTO existing_rec
    FROM finance.cod_custody
    WHERE collect_request_id = request_key;
    IF FOUND THEN
        IF existing_rec.order_id = target_order AND existing_rec.captain_person_id = actor AND existing_rec.amount_minor=net THEN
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

    IF EXISTS(SELECT FROM finance.cod_discrepancies WHERE order_id=target_order) THEN RETURN '409'::jsonb; END IF;
    SELECT cash_minor INTO due FROM finance.effective_order_tender(target_order);
    IF due IS DISTINCT FROM net THEN RETURN '409'::jsonb; END IF;

    -- Another attempt may have committed while this transaction waited for
    -- the order lock. Return its original receipt for the same request.
    SELECT * INTO existing_rec FROM finance.cod_custody WHERE collect_request_id=request_key;
    IF FOUND THEN
        IF existing_rec.order_id=target_order AND existing_rec.captain_person_id=actor AND existing_rec.amount_minor=net THEN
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
    IF del.stage <> 'delivered' THEN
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

    SELECT cash_minor INTO cash_due FROM finance.effective_order_tender(target_order);
    IF cash_due IS NULL OR cash_due<=0 THEN RETURN '409'::jsonb; END IF;
    clearing_acc := finance.ensure_account('platform', 0, 'clearing', ord.currency);
    escrow_acc := finance.ensure_account('captain', actor, 'escrow', ord.currency);

    PERFORM id FROM finance.accounts WHERE id IN (clearing_acc, escrow_acc) ORDER BY id FOR UPDATE;

    new_entry_id := finance.next_entry(
        'cod_collect:' || request_key::text,
        'cod_collect',
        target_order,
        ord.currency,
        cash_due
    );
    INSERT INTO finance.postings (entry_id, account_id, amount_minor) VALUES
        (new_entry_id, clearing_acc, -cash_due),
        (new_entry_id, escrow_acc, cash_due);

    UPDATE finance.accounts SET balance_minor = balance_minor - cash_due WHERE id = clearing_acc;
    UPDATE finance.accounts SET balance_minor = balance_minor + cash_due WHERE id = escrow_acc;

    INSERT INTO finance.cod_custody (
        order_id, captain_person_id, store_id, currency, amount_minor,
        status, collect_request_id, collect_entry_id
    ) VALUES (
        target_order, actor, ord.store_id, ord.currency, cash_due,
        'collected', request_key, new_entry_id
    )
    RETURNING * INTO rec;

    RETURN finance.cod_custody_json(rec);
EXCEPTION WHEN unique_violation THEN
    RETURN '409'::jsonb;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.record_cod_collection_actual(subject uuid, target_order bigint, request_key uuid, net bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.record_cod_collection_actual(subject uuid, target_order bigint, request_key uuid, net bigint) TO scope_runtime;

-- The former command assumed the expected amount was physically collected.
DROP FUNCTION finance.record_cod_collection(uuid,bigint,uuid);

-- +goose StatementBegin
CREATE FUNCTION finance.read_captain_cod_discrepancy(subject uuid,target_order bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; r finance.cod_discrepancies%ROWTYPE;
BEGIN
 SELECT c.person_id INTO actor FROM identity.identity_links l JOIN fulfillment.captains c
  ON c.person_id=l.person_id AND c.active WHERE l.provider_subject=subject FOR SHARE OF l,c;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT x.* INTO r FROM finance.cod_discrepancies x JOIN fulfillment.deliveries d
  ON d.order_id=x.order_id AND d.captain_id=actor AND d.stage='delivered'
 WHERE x.order_id=target_order AND x.captain_person_id=actor;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 RETURN finance.cod_discrepancy_json(r);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.read_captain_cod_discrepancy(subject uuid,target_order bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.read_captain_cod_discrepancy(subject uuid,target_order bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.list_captain_cod_discrepancies(subject uuid, before_order bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint;
BEGIN
 SELECT c.person_id INTO actor FROM identity.identity_links l JOIN fulfillment.captains c
  ON c.person_id=l.person_id AND c.active WHERE l.provider_subject=subject FOR SHARE OF l,c;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF before_order IS NOT NULL AND before_order NOT BETWEEN 1 AND 9007199254740991 THEN RETURN '400'::jsonb; END IF;
 RETURN coalesce((SELECT jsonb_agg(finance.cod_discrepancy_json(r) ORDER BY r.order_id DESC)
  FROM (SELECT x.* FROM finance.cod_discrepancies x JOIN fulfillment.deliveries d
    ON d.order_id=x.order_id AND d.captain_id=actor AND d.stage='delivered'
   WHERE x.captain_person_id=actor AND (before_order IS NULL OR x.order_id<before_order)
   ORDER BY x.order_id DESC LIMIT 100) r),'[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.list_captain_cod_discrepancies(subject uuid, before_order bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.list_captain_cod_discrepancies(subject uuid, before_order bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.list_operator_cod_discrepancies(subject uuid, before_order bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF support.actor(subject,true) IS NULL THEN RETURN '403'::jsonb; END IF;
 IF before_order IS NOT NULL AND before_order NOT BETWEEN 1 AND 9007199254740991 THEN RETURN '400'::jsonb; END IF;
 RETURN coalesce((SELECT jsonb_agg(finance.cod_discrepancy_json(r) ORDER BY r.order_id DESC)
  FROM (SELECT d.* FROM finance.cod_discrepancies d
   WHERE before_order IS NULL OR d.order_id<before_order ORDER BY d.order_id DESC LIMIT 200) r),'[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.list_operator_cod_discrepancies(subject uuid, before_order bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.list_operator_cod_discrepancies(subject uuid, before_order bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.list_captain_cod_custody(subject uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    balances_json jsonb;
    coverage_json jsonb;
    pending_json jsonb;
    records_json jsonb;
    discrepancies_json jsonb;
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
        'currency', q.currency, 'availableMinor', q.balance - q.reserved,
        'reservedMinor', q.reserved
    ) ORDER BY q.currency), '[]'::jsonb) INTO coverage_json
    FROM (
        SELECT a.currency, sum(a.balance_minor) AS balance, sum(finance.cod_reserved_minor(a.id)) AS reserved
        FROM finance.accounts a WHERE a.owner_type='captain' AND a.owner_id=actor
          AND a.account_kind IN ('available','earned') GROUP BY a.currency
    ) q;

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
        SELECT o.id, o.store_id, o.currency, t.cash_minor AS total_minor
        FROM fulfillment.deliveries d
        JOIN commerce.orders o ON o.id = d.order_id
        CROSS JOIN LATERAL finance.effective_order_tender(o.id) t
        WHERE d.captain_id = actor
          AND d.stage = 'delivered'
          AND (o.delivery_source IS DISTINCT FROM 'bthwani' OR
               (finance.platform_cash_selected(o.id) AND EXISTS (
                 SELECT FROM finance.cod_reservations r WHERE r.order_id=o.id
                 AND r.captain_person_id=actor AND r.state='reserved'
                 AND r.amount_minor=t.cash_minor AND r.currency=o.currency)))
          AND t.cash_minor > 0
          AND (t.mode='mixed' OR NOT EXISTS (
              SELECT 1 FROM finance.journal_entries je
              WHERE je.reference_type = 'order_hold' AND je.reference_id = o.id
          ))
          AND NOT EXISTS (SELECT 1 FROM finance.cod_discrepancies x WHERE x.order_id=o.id)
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

    SELECT coalesce(jsonb_agg(finance.cod_discrepancy_json(r) ORDER BY r.order_id DESC),'[]'::jsonb)
    INTO discrepancies_json FROM (SELECT x.* FROM finance.cod_discrepancies x JOIN fulfillment.deliveries d
      ON d.order_id=x.order_id AND d.captain_id=actor AND d.stage='delivered' WHERE x.captain_person_id=actor
      ORDER BY x.order_id DESC LIMIT 100) r;
    RETURN jsonb_build_object(
        'discrepancies',discrepancies_json,
        'balances', balances_json,
        'coverage', coverage_json,
        'pendingOrders', pending_json,
        'records', records_json
    );
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.list_captain_cod_custody(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.list_captain_cod_custody(subject uuid) TO scope_runtime;
