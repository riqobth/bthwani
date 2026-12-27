-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION finance.captain_order_cash_due(subject uuid, target_order bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
  SELECT jsonb_build_object('amountMinor',coalesce(s.cash_minor,o.total_minor),'currency',o.currency)
  FROM fulfillment.captain_board b JOIN commerce.orders o ON o.id=b.order_id
  LEFT JOIN finance.order_tender_splits s ON s.order_id=o.id
  WHERE b.provider_subject=subject AND b.order_id=target_order
    AND finance.platform_cash_selected(o.id);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.captain_order_cash_due(subject uuid, target_order bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.captain_order_cash_due(subject uuid, target_order bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.cod_custody_json(rec finance.cod_custody) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object(
        'orderId',rec.order_id,'captainPersonId',rec.captain_person_id,'storeId',rec.store_id,
        'currency',rec.currency,'amountMinor',rec.amount_minor,'status',rec.status,
        'collectEntryId',rec.collect_entry_id,'collectedAt',rec.collected_at,
        'handoverEntryId',rec.handover_entry_id,'handedOverAt',rec.handed_over_at
    ) || CASE WHEN EXISTS (SELECT FROM finance.order_tenders t WHERE t.order_id=rec.order_id)
              THEN jsonb_build_object('collectionMode','retain') ELSE '{}'::jsonb END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.cod_custody_json(rec finance.cod_custody) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.cod_reserved_minor(account bigint) RETURNS numeric
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT coalesce(sum(CASE WHEN a.account_kind='earned' THEN coalesce(s.earned_minor,0)
    ELSE coalesce(s.funded_minor,r.amount_minor) END),0)
 FROM finance.accounts a
 JOIN finance.cod_reservations r ON r.captain_person_id=a.owner_id AND r.currency=a.currency AND r.state='reserved'
 LEFT JOIN finance.cod_source_allocations s ON s.order_id=r.order_id AND s.assignment_revision=r.assignment_revision
 WHERE a.id=account AND a.owner_type='captain' AND a.account_kind IN ('available','earned');
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.cod_reserved_minor(account bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.cod_source_postings_evidence(target_order bigint) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT EXISTS (
   SELECT FROM finance.cod_custody c
   JOIN commerce.orders o ON o.id=c.order_id AND o.store_id=c.store_id AND o.currency=c.currency
   JOIN finance.journal_entries e ON e.id=c.collect_entry_id AND e.reference_type='cod_collect'
     AND e.reference_id=o.id AND e.currency=o.currency AND e.amount_minor=c.amount_minor
   WHERE c.order_id=target_order AND (
     (o.delivery_source='bthwani' AND c.status='collected'
       AND EXISTS (SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
         WHERE p.entry_id=e.id AND p.amount_minor=c.amount_minor AND a.owner_type='platform'
           AND a.owner_id=0 AND a.account_kind='clearing' AND a.currency=c.currency)
       AND (SELECT sum(p.amount_minor::numeric) FROM finance.postings p WHERE p.entry_id=e.id)=0
       AND NOT EXISTS (SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
         WHERE p.entry_id=e.id AND NOT (a.currency=c.currency AND
           ((a.owner_type='platform' AND a.owner_id=0 AND a.account_kind='clearing' AND p.amount_minor=c.amount_minor)
             OR (a.owner_type='captain' AND a.owner_id=c.captain_person_id
               AND a.account_kind IN ('available','earned') AND p.amount_minor<0)))))
     OR (o.delivery_source IS DISTINCT FROM 'bthwani' AND c.status='handed_over'
       AND (SELECT count(*) FROM finance.postings WHERE entry_id=e.id)=2
       AND EXISTS (SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
         WHERE p.entry_id=e.id AND p.amount_minor=-c.amount_minor AND a.owner_type='platform'
           AND a.owner_id=0 AND a.account_kind='clearing' AND a.currency=c.currency)
       AND EXISTS (SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
         WHERE p.entry_id=e.id AND p.amount_minor=c.amount_minor AND a.owner_type='captain'
           AND a.owner_id=c.captain_person_id AND a.account_kind='escrow' AND a.currency=c.currency)
       AND EXISTS (
         SELECT FROM finance.journal_entries h WHERE h.id=c.handover_entry_id
           AND h.reference_type='cod_handover' AND h.reference_id=o.id AND h.currency=c.currency
           AND h.amount_minor=c.amount_minor
           AND (SELECT count(*) FROM finance.postings WHERE entry_id=h.id)=2
           AND EXISTS (SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
             WHERE p.entry_id=h.id AND p.amount_minor=-c.amount_minor AND a.owner_type='captain'
               AND a.owner_id=c.captain_person_id AND a.account_kind='escrow' AND a.currency=c.currency)
           AND EXISTS (SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
             WHERE p.entry_id=h.id AND p.amount_minor=c.amount_minor AND a.owner_type='platform'
               AND a.owner_id=0 AND a.account_kind='clearing' AND a.currency=c.currency)
       ))
   )
 );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.cod_source_postings_evidence(target_order bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.collect_platform_cod(captain bigint, target_order bigint, request_key uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE ord commerce.orders%ROWTYPE; res finance.cod_reservations%ROWTYPE;
  rec finance.cod_custody%ROWTYPE; clearing bigint; earned bigint; expense bigint; entry bigint;
  fpart bigint; epart bigint; fbal bigint; ebal bigint; cbal bigint; cash_due bigint;
BEGIN
  IF NOT finance.platform_cash_selected(target_order) THEN RETURN '409'::jsonb; END IF;
  SELECT * INTO STRICT ord FROM commerce.orders WHERE id=target_order;
  SELECT cash_minor INTO cash_due FROM finance.order_tender_splits WHERE order_id=target_order;
  cash_due:=coalesce(cash_due,ord.total_minor);
  SELECT * INTO res FROM finance.cod_reservations WHERE order_id=target_order
    AND captain_person_id=captain AND state='reserved' FOR UPDATE;
  IF NOT FOUND OR res.currency<>ord.currency OR res.amount_minor<>cash_due THEN RETURN '409'::jsonb; END IF;
  IF NOT EXISTS (SELECT FROM fulfillment.deliveries WHERE order_id=target_order AND captain_id=captain AND stage='delivered')
     OR (EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key='order_hold:'||target_order::text)
         AND NOT EXISTS (SELECT FROM finance.order_tender_splits WHERE order_id=target_order))
     OR EXISTS (SELECT FROM finance.cod_custody WHERE order_id=target_order) THEN RETURN '409'::jsonb; END IF;
  SELECT funded_minor,earned_minor INTO fpart,epart FROM finance.cod_source_allocations
    WHERE order_id=target_order AND assignment_revision=res.assignment_revision;
  IF NOT FOUND THEN fpart:=res.amount_minor; epart:=0; END IF;
  IF fpart::numeric+epart<>res.amount_minor THEN RAISE EXCEPTION 'Invalid COD allocation' USING ERRCODE='23514'; END IF;
  earned:=finance.ensure_account('captain',captain,'earned',ord.currency);
  clearing:=finance.ensure_account('platform',0,'clearing',ord.currency);
  -- The custody trigger may accrue pay. Lock its expense account in the
  -- same ordered set to avoid a cycle with a concurrent wallet completion.
  IF EXISTS (SELECT FROM finance.synthetic_captain_pay_assignments a
             WHERE a.order_id=target_order AND a.captain_id=captain) THEN
    expense:=finance.ensure_account('platform',0,'expense',ord.currency);
  END IF;
  PERFORM id FROM finance.accounts WHERE id IN (res.account_id,earned,clearing,expense) ORDER BY id FOR UPDATE;
  SELECT balance_minor INTO fbal FROM finance.accounts WHERE id=res.account_id;
  SELECT balance_minor INTO ebal FROM finance.accounts WHERE id=earned;
  SELECT balance_minor INTO cbal FROM finance.accounts WHERE id=clearing;
  IF fbal<finance.cod_reserved_minor(res.account_id) OR ebal<finance.cod_reserved_minor(earned)
     OR cbal::numeric+cash_due>9007199254740991 THEN RETURN '409'::jsonb; END IF;
  entry:=finance.next_entry('cod_collect:'||request_key::text,'cod_collect',target_order,ord.currency,cash_due);
  INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(entry,clearing,cash_due);
  IF fpart>0 THEN
    INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(entry,res.account_id,-fpart);
    UPDATE finance.accounts SET balance_minor=balance_minor-fpart WHERE id=res.account_id;
  END IF;
  IF epart>0 THEN
    INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(entry,earned,-epart);
    UPDATE finance.accounts SET balance_minor=balance_minor-epart WHERE id=earned;
  END IF;
  UPDATE finance.accounts SET balance_minor=balance_minor+cash_due WHERE id=clearing;
  UPDATE finance.cod_reservations SET state='collected' WHERE order_id=target_order AND assignment_revision=res.assignment_revision;
  INSERT INTO finance.cod_custody(order_id,captain_person_id,store_id,currency,amount_minor,status,collect_request_id,collect_entry_id)
  VALUES(target_order,captain,ord.store_id,ord.currency,cash_due,'collected',request_key,entry) RETURNING * INTO rec;
  RETURN finance.cod_custody_json(rec);
EXCEPTION WHEN unique_violation THEN RETURN '409'::jsonb;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.collect_platform_cod(captain bigint, target_order bigint, request_key uuid) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.confirm_captain_pay_custody() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
  IF finance.platform_cash_selected(NEW.order_id) THEN
    PERFORM finance.confirm_captain_earnings(NEW.order_id);
  END IF;
  RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.confirm_captain_pay_custody() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.customer_checkout_cash_available(target_store bigint, curr text) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT CASE finance.customer_checkout_payment_readiness(target_store,curr)
      WHEN 'cash' THEN true WHEN 'wallet' THEN false ELSE NULL END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.customer_checkout_cash_available(target_store bigint, curr text) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.customer_checkout_cash_available(target_store bigint, curr text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.list_captain_cod_custody(subject uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
        SELECT o.id, o.store_id, o.currency, coalesce(s.cash_minor,o.total_minor) AS total_minor
        FROM fulfillment.deliveries d
        JOIN commerce.orders o ON o.id = d.order_id
        LEFT JOIN finance.order_tender_splits s ON s.order_id=o.id
        WHERE d.captain_id = actor
          AND d.stage = 'delivered'
          AND (o.delivery_source IS DISTINCT FROM 'bthwani' OR
               (finance.platform_cash_selected(o.id) AND EXISTS (
                 SELECT FROM finance.cod_reservations r WHERE r.order_id=o.id
                 AND r.captain_person_id=actor AND r.state='reserved')))
          AND o.total_minor > 0
          AND (s.order_id IS NOT NULL OR NOT EXISTS (
              SELECT 1 FROM finance.journal_entries je
              WHERE je.reference_type = 'order_hold' AND je.reference_id = o.id
          ))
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
REVOKE ALL ON FUNCTION finance.list_captain_cod_custody(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.list_captain_cod_custody(subject uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.list_operator_cod_custody(operator_subject uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    op_id bigint;
    records_json jsonb;
BEGIN
    SELECT o.id INTO op_id
    FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id
    WHERE l.provider_subject = operator_subject AND o.state = 'active'
    FOR SHARE OF l, o;
    IF NOT FOUND THEN
        RETURN '403'::jsonb;
    END IF;

    SELECT coalesce(jsonb_agg(
        finance.cod_custody_json(r)
        ORDER BY CASE WHEN r.status = 'collected' THEN 0 ELSE 1 END, r.collected_at DESC, r.order_id DESC
    ), '[]'::jsonb)
    INTO records_json
    FROM (
        SELECT * FROM finance.cod_custody
        ORDER BY CASE WHEN status = 'collected' THEN 0 ELSE 1 END, collected_at DESC, order_id DESC
        LIMIT 200
    ) r;

    RETURN records_json;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.list_operator_cod_custody(operator_subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.list_operator_cod_custody(operator_subject uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.platform_cash_selected(target_order bigint) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
  SELECT EXISTS (
    SELECT FROM finance.order_tenders s JOIN commerce.orders o ON o.id=s.order_id
    JOIN finance.order_commission_terms t ON t.order_id=o.id
    JOIN finance.store_agreement_versions v ON v.id=t.agreement_version_id
    WHERE s.order_id=target_order AND o.delivery_source='bthwani'
      AND o.handover_method='delivery' AND o.total_minor>0
      AND v.scope='synthetic_preview' AND v.currency=o.currency
      AND ((s.mode='cash' AND v.payment_mode='cash') OR
           (s.mode='mixed' AND v.payment_mode='mixed' AND finance.mixed_wallet_held(o.id)))
  );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.platform_cash_selected(target_order bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.record_cod_collection(subject uuid, target_order bigint, request_key uuid) RETURNS jsonb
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
REVOKE ALL ON FUNCTION finance.record_cod_collection(subject uuid, target_order bigint, request_key uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.record_cod_collection(subject uuid, target_order bigint, request_key uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.release_platform_cod(target_order bigint) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    PERFORM a.id FROM finance.accounts a JOIN finance.cod_reservations r ON r.account_id=a.id
      WHERE r.order_id=target_order AND r.state='reserved' ORDER BY a.id FOR UPDATE OF a;
    UPDATE finance.cod_reservations SET state='released' WHERE order_id=target_order AND state='reserved';
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.release_platform_cod(target_order bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.reserve_platform_cod(target_order bigint, captain bigint, revision bigint) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE ord commerce.orders%ROWTYPE; funded bigint; earned bigint; fbal bigint; ebal bigint;
  favail numeric; eavail numeric; fpart bigint; epart bigint; cash_due bigint;
BEGIN
  IF NOT finance.platform_cash_selected(target_order) THEN RETURN false; END IF;
  SELECT * INTO STRICT ord FROM commerce.orders WHERE id=target_order;
  SELECT cash_minor INTO cash_due FROM finance.order_tender_splits WHERE order_id=target_order;
  cash_due:=coalesce(cash_due,ord.total_minor);
  funded:=finance.ensure_account('captain',captain,'available',ord.currency);
  earned:=finance.ensure_account('captain',captain,'earned',ord.currency);
  PERFORM id FROM finance.accounts WHERE id IN (funded,earned) ORDER BY id FOR UPDATE;
  SELECT balance_minor INTO fbal FROM finance.accounts WHERE id=funded;
  SELECT balance_minor INTO ebal FROM finance.accounts WHERE id=earned;
  favail:=fbal-finance.cod_reserved_minor(funded);
  eavail:=ebal-finance.cod_reserved_minor(earned);
  IF favail<0 OR eavail<0 OR favail+eavail<cash_due THEN RETURN false; END IF;
  fpart:=least(favail,cash_due)::bigint;
  epart:=cash_due-fpart;
  INSERT INTO finance.cod_reservations VALUES(target_order,revision,captain,funded,ord.currency,cash_due,'reserved');
  INSERT INTO finance.cod_source_allocations VALUES(target_order,revision,fpart,epart);
  RETURN true;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.reserve_platform_cod(target_order bigint, captain bigint, revision bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.settle_cod_handover(operator_subject uuid, target_order bigint, request_key uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    op_person bigint;
    existing_rec finance.cod_custody%ROWTYPE;
    rec finance.cod_custody%ROWTYPE;
    escrow_acc bigint;
    clearing_acc bigint;
    new_entry_id bigint;
BEGIN
    IF operator_subject IS NULL OR target_order IS NULL OR target_order < 1 OR request_key IS NULL THEN
        RETURN '400'::jsonb;
    END IF;

    SELECT o.person_id INTO op_person
    FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id
    WHERE l.provider_subject = operator_subject AND o.state = 'active'
    FOR SHARE OF l, o;
    IF NOT FOUND THEN
        RETURN '403'::jsonb;
    END IF;

    SELECT * INTO existing_rec
    FROM finance.cod_custody
    WHERE handover_request_id = request_key;
    IF FOUND THEN
        IF existing_rec.order_id = target_order THEN
            RETURN finance.cod_custody_json(existing_rec);
        END IF;
        RETURN '409'::jsonb;
    END IF;

    SELECT * INTO rec
    FROM finance.cod_custody
    WHERE order_id = target_order
    FOR UPDATE;
    IF NOT FOUND THEN
        RETURN '404'::jsonb;
    END IF;

    -- A platform Captain does not physically hand cash to BTHWANI.
    -- Existing receipts above remain readable for reconciliation.
    IF EXISTS (SELECT FROM commerce.orders WHERE id=target_order AND delivery_source='bthwani') THEN
        RETURN '409'::jsonb;
    END IF;
    IF rec.status <> 'collected' THEN
        RETURN '409'::jsonb;
    END IF;

    escrow_acc := finance.ensure_account('captain', rec.captain_person_id, 'escrow', rec.currency);
    clearing_acc := finance.ensure_account('platform', 0, 'clearing', rec.currency);

    PERFORM id FROM finance.accounts WHERE id IN (escrow_acc, clearing_acc) ORDER BY id FOR UPDATE;

    new_entry_id := finance.next_entry(
        'cod_handover:' || request_key::text,
        'cod_handover',
        target_order,
        rec.currency,
        rec.amount_minor
    );
    INSERT INTO finance.postings (entry_id, account_id, amount_minor) VALUES
        (new_entry_id, escrow_acc, -rec.amount_minor),
        (new_entry_id, clearing_acc, rec.amount_minor);

    UPDATE finance.accounts SET balance_minor = balance_minor - rec.amount_minor WHERE id = escrow_acc;
    UPDATE finance.accounts SET balance_minor = balance_minor + rec.amount_minor WHERE id = clearing_acc;

    UPDATE finance.cod_custody
    SET status = 'handed_over',
        handover_request_id = request_key,
        handover_entry_id = new_entry_id,
        handed_over_by = op_person,
        handed_over_at = clock_timestamp()
    WHERE order_id = target_order
    RETURNING * INTO rec;

    RETURN finance.cod_custody_json(rec);
EXCEPTION WHEN unique_violation THEN
    RETURN '409'::jsonb;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.settle_cod_handover(operator_subject uuid, target_order bigint, request_key uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.settle_cod_handover(operator_subject uuid, target_order bigint, request_key uuid) TO scope_runtime;
