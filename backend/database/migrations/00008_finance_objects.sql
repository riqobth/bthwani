-- +goose Up
SET LOCAL check_function_bodies = off;
-- +goose StatementBegin
CREATE FUNCTION finance.apply_captain_synthetic_payout_result(operator_subject uuid, request_id uuid, provider text, wallet_ref uuid, owner_subject uuid, currency text, amount bigint, status text) RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
  SELECT finance.apply_payout_result_for_role($1,$2,$3,$4,$5,$6,$7,$8,'captain');
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.apply_payout_result_for_role(operator_subject uuid, request_id uuid, provider text, wallet_ref uuid, owner_subject uuid, currency text, amount bigint, status text, role_name text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE reviewer bigint; p finance.synthetic_all_payouts%ROWTYPE; current_status text; entry bigint;
BEGIN
  reviewer:=finance.synthetic_payout_reviewer_person($1);
  IF $2 IS NULL OR $2='00000000-0000-0000-0000-000000000000' OR $3 IS NULL OR $3 NOT IN ('synthetic-a','synthetic-b')
     OR $4 IS NULL OR $5 IS NULL OR $6 IS NULL OR $6 !~ '^[A-Z]{3}$'
     OR $7 IS NULL OR $7 NOT BETWEEN 1 AND 9007199254740991 OR $8 IS NULL OR $8 NOT IN ('pending','confirmed','failed') THEN
    RAISE EXCEPTION 'invalid payout evidence' USING ERRCODE='22023'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('finance:synthetic-payout:'||$2::text,0));
  SELECT x.* INTO p FROM finance.synthetic_all_payouts x WHERE x.request_id=$2 AND x.role=$9;
  IF NOT FOUND THEN RETURN NULL; END IF;
  IF reviewer=p.person_id THEN RAISE EXCEPTION 'self review forbidden' USING ERRCODE='42501'; END IF;
  IF p.provider<>$3 OR p.wallet_ref<>$4 OR p.owner_subject<>$5 OR p.currency<>$6 OR p.amount<>$7 THEN
    RAISE EXCEPTION 'conflicting payout evidence' USING ERRCODE='23505'; END IF;
  SELECT r.status INTO current_status FROM finance.synthetic_all_payout_receipts r WHERE r.request_id=$2;
  IF current_status IN ('confirmed','failed') THEN
    IF current_status<>$8 THEN RAISE EXCEPTION 'conflicting terminal payout' USING ERRCODE='23505'; END IF;
    RETURN finance.synthetic_payout_json($2);
  END IF;
  IF current_status<>'approved' THEN RAISE EXCEPTION 'payout is not approved' USING ERRCODE='23505'; END IF;
  PERFORM 1 FROM identity.people WHERE id=p.person_id FOR NO KEY UPDATE;
  IF $8='confirmed' THEN entry:=finance.payout_post($2,p.role,(CASE WHEN p.role='merchant' THEN p.merchant_id ELSE p.captain_id END),p.currency,p.amount,'settle');
  ELSIF $8='failed' THEN entry:=finance.payout_post($2,p.role,(CASE WHEN p.role='merchant' THEN p.merchant_id ELSE p.captain_id END),p.currency,p.amount,'release');
  END IF;
  INSERT INTO finance.synthetic_payout_results(request_id,status,reviewer_person_id,settlement_entry_id)
    VALUES($2,$8,reviewer,entry) ON CONFLICT DO NOTHING;
  RETURN finance.synthetic_payout_json($2);
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.apply_synthetic_payout_result(operator_subject uuid, request_id uuid, provider text, wallet_ref uuid, owner_subject uuid, currency text, amount bigint, status text) RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
  SELECT finance.apply_payout_result_for_role($1,$2,$3,$4,$5,$6,$7,$8,'merchant');
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.approve_captain_pay_policy(subject uuid, request_id uuid, currency text, amount_minor bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE actor bigint; p finance.synthetic_captain_pay_policies%ROWTYPE;
BEGIN
  actor:=finance.captain_pay_approver(subject);
  IF request_id IS NULL OR request_id='00000000-0000-0000-0000-000000000000' OR currency IS NULL
     OR currency !~ '^[A-Z]{3}$' OR amount_minor IS NULL OR amount_minor NOT BETWEEN 1 AND 9007199254740991
  THEN RAISE EXCEPTION 'invalid synthetic pay policy' USING ERRCODE='22023'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('captain-pay-request:'||request_id::text,0));
  SELECT * INTO p FROM finance.synthetic_captain_pay_policies x WHERE x.request_id=$2;
  IF FOUND THEN
    IF p.currency<>$3 OR p.amount_minor<>$4 OR p.approved_by<>actor THEN
      RAISE EXCEPTION 'conflicting synthetic pay policy' USING ERRCODE='23505'; END IF;
    RETURN finance.captain_pay_policy_json(p);
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('captain-pay-currency:'||currency,0));
  INSERT INTO finance.synthetic_captain_pay_policies(request_id,currency,amount_minor,funding,approved_by)
    VALUES($2,$3,$4,'platform',actor) RETURNING * INTO p;
  RETURN finance.captain_pay_policy_json(p);
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.attest_return_coupon_evidence(subject uuid, target_order bigint, target_item bigint, expected_version text, coupon_reviewed boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
BEGIN
 IF expected_version IS NULL OR expected_version !~ '^[a-f0-9]{64}$' THEN RETURN '400'::jsonb; END IF;
 -- Scope the caller before checking which kind of order exists.
 PERFORM 1 FROM identity.identity_links l JOIN operators.operators op ON op.person_id=l.person_id AND op.state='active'
 WHERE l.provider_subject=subject FOR SHARE OF l,op;
 IF NOT FOUND THEN RETURN '403'::jsonb; END IF;
 IF EXISTS(SELECT FROM commerce.order_measured_quantities WHERE order_id=target_order)
 THEN RETURN '409'::jsonb; END IF;
 RETURN finance.attest_return_coupon_evidence_legacy(subject,target_order,target_item,expected_version,coupon_reviewed);
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.attest_return_coupon_evidence_legacy(subject uuid, target_order bigint, target_item bigint, expected_version text, coupon_reviewed boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE actor bigint; snapshot jsonb; current_version text;
BEGIN
    IF expected_version IS NULL OR expected_version !~ '^[a-f0-9]{64}$' THEN RETURN '400'::jsonb; END IF;

    SELECT op.id INTO actor FROM identity.identity_links l
    JOIN operators.operators op ON op.person_id=l.person_id AND op.state='active'
    WHERE l.provider_subject=subject FOR SHARE OF op,l;
    IF NOT FOUND THEN RETURN '403'::jsonb; END IF;

    -- Payment hold, release and settlement serialize on this same order.
    PERFORM 1 FROM commerce.orders WHERE id=target_order FOR UPDATE;
    IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
    -- The legacy writer cannot attest coupon terms it did not display.
    IF (EXISTS (SELECT FROM promotions.order_redemptions WHERE order_id=target_order))
       IS DISTINCT FROM coupon_reviewed THEN RETURN '409'::jsonb; END IF;
    PERFORM 1 FROM promotions.order_redemptions WHERE order_id=target_order FOR SHARE;
    PERFORM 1 FROM commerce.order_items WHERE order_id=target_order ORDER BY item_id FOR SHARE;
    snapshot:=finance.return_evidence_snapshot(target_order,target_item);
    IF snapshot IS NULL THEN RETURN '404'::jsonb; END IF;
    current_version:=finance.return_evidence_version(snapshot);
    IF current_version<>expected_version THEN RETURN '409'::jsonb; END IF;
    INSERT INTO finance.return_evidence_attestations(order_id,item_id,evidence_version,snapshot,attested_by)
    VALUES(target_order,target_item,current_version,snapshot,actor)
    ON CONFLICT(order_id,item_id,evidence_version) DO NOTHING;
    RETURN finance.return_evidence_attestation(target_order,target_item,current_version);
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.attest_return_evidence(subject uuid, target_order bigint, target_item bigint, expected_version text) RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT finance.attest_return_coupon_evidence(subject,target_order,target_item,expected_version,false);
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.attest_return_measured_evidence(subject uuid, target_order bigint, target_item bigint, expected_version text, reviewed_quantity jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 PERFORM 1 FROM identity.identity_links l JOIN operators.operators op ON op.person_id=l.person_id AND op.state='active'
 WHERE l.provider_subject=subject FOR SHARE OF l,op;
 IF NOT FOUND THEN RETURN '403'::jsonb; END IF;
 IF reviewed_quantity IS NULL OR reviewed_quantity IS DISTINCT FROM
   commerce.measured_quantity_projection(target_order,target_item)
 THEN RETURN '409'::jsonb; END IF;
 RETURN finance.attest_return_coupon_evidence_legacy(subject,target_order,target_item,expected_version,false);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.authorize_synthetic_wallet_reviewer(subject uuid) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
BEGIN
    PERFORM finance.synthetic_wallet_reviewer_person($1);
    RETURN true;
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.cancel_captain_synthetic_payout(subject uuid, request_id uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE actor bigint; p finance.synthetic_captain_payouts%ROWTYPE; c finance.synthetic_captain_payout_cancellations%ROWTYPE;
BEGIN
  IF $2 IS NULL OR $2='00000000-0000-0000-0000-000000000000' THEN
    RAISE EXCEPTION 'invalid payout request' USING ERRCODE='22023'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('finance:synthetic-payout:'||$2::text,0));
  actor:=finance.synthetic_captain_wallet_actor($1,true);
  SELECT * INTO p FROM finance.synthetic_captain_payouts x WHERE x.request_id=$2;
  IF FOUND THEN
    IF p.owner_subject<>$1 OR p.person_id<>actor THEN RAISE EXCEPTION 'payout request unavailable' USING ERRCODE='42501'; END IF;
    RETURN finance.synthetic_payout_json($2);
  END IF;
  SELECT * INTO c FROM finance.synthetic_captain_payout_cancellations x WHERE x.request_id=$2;
  IF FOUND THEN
    IF c.owner_subject<>$1 OR c.person_id<>actor THEN RAISE EXCEPTION 'payout request unavailable' USING ERRCODE='42501'; END IF;
    RETURN 'null'::jsonb;
  END IF;
  IF EXISTS(SELECT FROM finance.synthetic_payout_identities i WHERE i.request_id=$2) THEN
    RAISE EXCEPTION 'payout request unavailable' USING ERRCODE='42501'; END IF;
  INSERT INTO finance.synthetic_captain_payout_cancellations(request_id,owner_subject,person_id) VALUES($2,$1,actor);
  RETURN 'null'::jsonb;
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.cancel_merchant_synthetic_payout(subject uuid, request_id uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE actor record; p finance.synthetic_merchant_payouts%ROWTYPE;
  c finance.synthetic_merchant_payout_cancellations%ROWTYPE;
BEGIN
  IF $2 IS NULL OR $2='00000000-0000-0000-0000-000000000000' THEN
    RAISE EXCEPTION 'invalid payout request' USING ERRCODE='22023'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('finance:synthetic-payout:'||$2::text,0));
  SELECT * INTO actor FROM finance.lock_synthetic_merchant_wallet_actor($1);
  SELECT x.* INTO p FROM finance.synthetic_merchant_payouts x WHERE x.request_id=$2;
  IF FOUND THEN
    IF p.owner_subject<>$1 OR p.merchant_id<>actor.merchant_id OR p.person_id<>actor.person_id THEN
      RAISE EXCEPTION 'payout request unavailable' USING ERRCODE='42501'; END IF;
    RETURN finance.synthetic_payout_json($2);
  END IF;
  SELECT x.* INTO c FROM finance.synthetic_merchant_payout_cancellations x WHERE x.request_id=$2;
  IF FOUND THEN
    IF c.owner_subject<>$1 OR c.merchant_id<>actor.merchant_id OR c.person_id<>actor.person_id THEN
      RAISE EXCEPTION 'payout request unavailable' USING ERRCODE='42501'; END IF;
    RETURN 'null'::jsonb;
  END IF;
  INSERT INTO finance.synthetic_merchant_payout_cancellations(request_id,owner_subject,merchant_id,person_id)
    VALUES($2,$1,actor.merchant_id,actor.person_id);
  RETURN 'null'::jsonb;
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.captain_earning(subject uuid, target_order bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint;
BEGIN
  SELECT c.person_id INTO actor FROM identity.identity_links l
    JOIN fulfillment.captains c ON c.person_id=l.person_id AND c.active
    WHERE l.provider_subject=subject FOR SHARE OF l,c;
  IF NOT FOUND THEN RETURN NULL; END IF;
  RETURN (SELECT finance.captain_earning_json(e) FROM finance.synthetic_captain_earnings e
    WHERE e.order_id=target_order AND e.captain_id=actor);
END;
$$;
-- +goose StatementEnd

CREATE TABLE finance.synthetic_captain_earnings (
    order_id bigint NOT NULL,
    assignment_revision bigint NOT NULL,
    captain_id bigint NOT NULL,
    entry_id bigint NOT NULL,
    confirmed_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL
);

-- +goose StatementBegin
CREATE FUNCTION finance.captain_earning_json(e finance.synthetic_captain_earnings) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
  SELECT jsonb_build_object('orderId',e.order_id,'assignmentRevision',e.assignment_revision,
    'currency',p.currency,'amountMinor',p.amount_minor,'policyVersion',p.version,
    'entryId',e.entry_id,'confirmedAt',e.confirmed_at)
  FROM finance.synthetic_captain_pay_assignments a
  JOIN finance.synthetic_captain_pay_policies p ON p.version=a.policy_version
  WHERE a.order_id=e.order_id AND a.assignment_revision=e.assignment_revision;
$$;
-- +goose StatementEnd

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

-- +goose StatementBegin
CREATE FUNCTION finance.captain_pay_approver(subject uuid) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint;
BEGIN
  SELECT o.person_id INTO actor FROM identity.identity_links l
  JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active'
  JOIN finance.synthetic_captain_pay_approvers g ON g.person_id=o.person_id AND g.enabled
  WHERE l.provider_subject=subject FOR SHARE OF l,o,g;
  IF NOT FOUND THEN RAISE EXCEPTION 'Captain pay approval authority required' USING ERRCODE='42501'; END IF;
  RETURN actor;
END;
$$;
-- +goose StatementEnd

CREATE TABLE finance.synthetic_captain_pay_policies (
    version bigint NOT NULL,
    request_id uuid NOT NULL,
    currency text NOT NULL,
    amount_minor bigint NOT NULL,
    funding text NOT NULL,
    approved_by bigint NOT NULL,
    approved_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT synthetic_captain_pay_policies_amount_minor_check CHECK (((amount_minor >= 1) AND (amount_minor <= '9007199254740991'::bigint))),
    CONSTRAINT synthetic_captain_pay_policies_currency_check CHECK ((currency ~ '^[A-Z]{3}$'::text)),
    CONSTRAINT synthetic_captain_pay_policies_funding_check CHECK ((funding = 'platform'::text)),
    CONSTRAINT synthetic_captain_pay_policies_request_id_check CHECK ((request_id <> '00000000-0000-0000-0000-000000000000'::uuid)),
    CONSTRAINT synthetic_captain_pay_policies_version_check CHECK (((version >= 1) AND (version <= '9007199254740991'::bigint)))
);

-- +goose StatementBegin
CREATE FUNCTION finance.captain_pay_policy_json(p finance.synthetic_captain_pay_policies) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
  SELECT jsonb_build_object('requestId',p.request_id,'version',p.version,'currency',p.currency,
    'amountMinor',p.amount_minor,'funding',p.funding,'approvedAt',p.approved_at);
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.captain_synthetic_payout(subject uuid, request_id uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE actor bigint;
BEGIN
  actor:=finance.synthetic_captain_wallet_actor($1,false);
  RETURN (SELECT finance.synthetic_payout_json(p.request_id) FROM finance.synthetic_captain_payouts p
    WHERE p.request_id=$2 AND p.owner_subject=$1 AND p.person_id=actor);
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.captain_synthetic_payout_destinations(subject uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE actor bigint; result jsonb;
BEGIN
  actor:=finance.synthetic_captain_wallet_actor($1,false);
  SELECT coalesce(jsonb_agg(jsonb_build_object('provider',v.provider,'walletReference',v.wallet_ref,
    'bindingVersion',v.version) ORDER BY v.provider),'[]'::jsonb) INTO result FROM (
    SELECT DISTINCT ON (w.provider) w.provider,w.wallet_ref,w.version
    FROM finance.synthetic_captain_wallet_versions w WHERE w.person_id=actor
    ORDER BY w.provider,w.version DESC) v;
  RETURN result;
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.captain_synthetic_payout_dispatch(operator_subject uuid, request_id uuid) RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
  SELECT finance.payout_dispatch_for_role($1,$2,'captain');
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.captain_synthetic_payouts(subject uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE actor bigint; result jsonb;
BEGIN
  actor:=finance.synthetic_captain_wallet_actor($1,false);
  SELECT coalesce(jsonb_agg(finance.synthetic_payout_json(q.request_id) ORDER BY q.created_at DESC,q.request_id DESC),
    '[]'::jsonb) INTO result FROM (
    SELECT request_id,created_at FROM finance.synthetic_all_payout_receipts
    WHERE owner_subject=$1 AND role='captain' AND person_id=actor AND status IN ('pending','approved')
    UNION ALL
    (SELECT request_id,created_at FROM finance.synthetic_all_payout_receipts
     WHERE owner_subject=$1 AND role='captain' AND person_id=actor AND status IN ('confirmed','failed','rejected')
     ORDER BY created_at DESC,request_id DESC LIMIT 50)
  ) q;
  RETURN result;
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.captain_synthetic_wallet_change(subject uuid, request_id uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE actor bigint;
BEGIN
    actor:=finance.synthetic_captain_wallet_actor($1,false);
    RETURN (SELECT finance.synthetic_captain_wallet_change_json(r.request_id)
      FROM finance.synthetic_captain_wallet_change_requests r
      WHERE r.request_id=$2 AND r.subject=$1 AND r.person_id=actor);
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.captain_synthetic_wallet_changes(subject uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE actor bigint; result jsonb;
BEGIN
    actor:=finance.synthetic_captain_wallet_actor($1,false);
    SELECT coalesce(jsonb_agg(finance.synthetic_captain_wallet_change_json(latest.request_id)
      ORDER BY latest.provider),'[]'::jsonb) INTO result FROM (
      SELECT DISTINCT ON (r.provider) r.provider,r.request_id
      FROM finance.synthetic_captain_wallet_change_requests r
      LEFT JOIN finance.synthetic_captain_wallet_change_decisions d ON d.request_id=r.request_id
      WHERE r.subject=$1 AND r.person_id=actor
      ORDER BY r.provider,(d.request_id IS NULL) DESC,r.created_at DESC,r.request_id DESC
    ) latest;
    RETURN result;
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.capture_captain_pay_event() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE policy bigint;
BEGIN
  IF NEW.action='claim' THEN
    SELECT p.version INTO policy FROM commerce.orders o
      JOIN finance.order_commission_terms t ON t.order_id=o.id
      JOIN finance.store_agreement_versions v ON v.id=t.agreement_version_id AND v.scope='synthetic_preview'
      JOIN fulfillment.deliveries d ON d.order_id=o.id AND d.captain_id=NEW.actor_id AND d.stage='assigned'
      JOIN finance.synthetic_captain_pay_policies p ON p.currency=o.currency
      WHERE o.id=NEW.order_id AND o.delivery_source='bthwani'
      ORDER BY p.version DESC LIMIT 1;
    IF FOUND THEN
      INSERT INTO finance.synthetic_captain_pay_assignments(order_id,assignment_revision,captain_id,policy_version)
        VALUES(NEW.order_id,NEW.revision,NEW.actor_id,policy);
    END IF;
  ELSIF NEW.action='receive' THEN
    PERFORM finance.confirm_captain_earnings(NEW.order_id);
  END IF;
  RETURN NEW;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.capture_preview_order_terms(target_order bigint) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE captured timestamptz := clock_timestamp();
BEGIN
    INSERT INTO finance.order_commission_terms
        (order_id, commission_bps, source, captured_at, agreement_version_id)
    SELECT o.id, coalesce(v.commission_bps,sc.commission_bps,500),
           CASE WHEN v.id IS NOT NULL THEN 'preview_agreement'
                WHEN sc.store_id IS NOT NULL THEN 'preview_configured'
                ELSE 'preview_default' END,
           captured, v.id
    FROM commerce.orders o
    CROSS JOIN LATERAL finance.checkout_agreement_at(o.store_id,o.currency,captured) selected
    LEFT JOIN finance.store_agreement_versions v ON v.id=selected.version_id
    LEFT JOIN finance.store_commissions sc ON sc.store_id=o.store_id
    WHERE o.id=target_order AND selected.payment_mode IS NOT NULL;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'No eligible agreement terms' USING ERRCODE='BT001';
    END IF;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.check_synthetic_wallet_proof_freshness() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    IF NEW.decision='approved' AND
       (NEW.proof_expires IS NULL OR NEW.proof_expires<=clock_timestamp()
        OR NEW.proof_expires>clock_timestamp()+interval '15 minutes') THEN
      RAISE EXCEPTION 'verified unexpired wallet proof required' USING ERRCODE='22023';
    END IF;
    RETURN NEW;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.checkout_agreement_at(target_store bigint, curr text, at_time timestamp with time zone) RETURNS TABLE(version_id uuid, payment_mode text, scheduled boolean)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT v.id, CASE WHEN v.id IS NOT NULL THEN v.payment_mode
                      WHEN s.scheduled THEN NULL ELSE 'wallet'::text END, s.scheduled
    FROM (SELECT EXISTS (
        SELECT FROM finance.agreement_activations a
        WHERE a.store_id=target_store AND a.currency=curr
    ) AS scheduled) s
    LEFT JOIN finance.agreement_activations a
      ON a.store_id=target_store AND a.currency=curr AND a.effective @> at_time
    LEFT JOIN finance.store_agreement_versions v ON v.id=a.version_id;
$$;
-- +goose StatementEnd

CREATE TABLE finance.cod_custody (
    order_id bigint NOT NULL,
    captain_person_id bigint NOT NULL,
    store_id bigint NOT NULL,
    currency text NOT NULL,
    amount_minor bigint NOT NULL,
    status text NOT NULL,
    collect_request_id uuid NOT NULL,
    collect_entry_id bigint NOT NULL,
    collected_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    handover_request_id uuid,
    handover_entry_id bigint,
    handed_over_by bigint,
    handed_over_at timestamp with time zone,
    CONSTRAINT cod_custody_amount_minor_check CHECK (((amount_minor >= 1) AND (amount_minor <= '9007199254740991'::bigint))),
    CONSTRAINT cod_custody_check CHECK (((status = 'handed_over'::text) = ((handover_request_id IS NOT NULL) AND (handover_entry_id IS NOT NULL) AND (handed_over_by IS NOT NULL) AND (handed_over_at IS NOT NULL)))),
    CONSTRAINT cod_custody_currency_check CHECK ((currency ~ '^[A-Z]{3}$'::text)),
    CONSTRAINT cod_custody_status_check CHECK ((status = ANY (ARRAY['collected'::text, 'handed_over'::text])))
);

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

-- +goose StatementBegin
CREATE FUNCTION finance.confirm_captain_earnings(target bigint) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE a finance.synthetic_captain_pay_assignments%ROWTYPE; p finance.synthetic_captain_pay_policies%ROWTYPE;
  src bigint; dst bigint; entry bigint; src_balance bigint; dst_balance bigint; ord commerce.orders%ROWTYPE;
BEGIN
  SELECT * INTO ord FROM commerce.orders WHERE id=target FOR UPDATE;
  IF NOT FOUND OR ord.status<>'completed' OR ord.delivery_source IS DISTINCT FROM 'bthwani'
    OR NOT EXISTS(SELECT FROM fulfillment.deliveries d WHERE d.order_id=target AND d.stage='delivered')
    OR finance.order_payment_source(target) IS NULL
    OR EXISTS(SELECT FROM finance.synthetic_captain_earnings WHERE order_id=target)
  THEN RETURN; END IF;
  SELECT x.* INTO a FROM finance.synthetic_captain_pay_assignments x
    JOIN fulfillment.deliveries d ON d.order_id=x.order_id AND d.captain_id=x.captain_id
    WHERE x.order_id=target ORDER BY x.assignment_revision DESC LIMIT 1;
  IF NOT FOUND THEN RETURN; END IF;
  SELECT * INTO STRICT p FROM finance.synthetic_captain_pay_policies WHERE version=a.policy_version;
  IF p.currency<>ord.currency THEN RAISE EXCEPTION 'captain pay currency mismatch' USING ERRCODE='23514'; END IF;
  src:=finance.ensure_account('platform',0,'expense',p.currency);
  dst:=finance.ensure_account('captain',a.captain_id,'earned',p.currency);
  PERFORM id FROM finance.accounts WHERE id IN (src,dst) ORDER BY id FOR UPDATE;
  SELECT balance_minor INTO src_balance FROM finance.accounts WHERE id=src;
  SELECT balance_minor INTO dst_balance FROM finance.accounts WHERE id=dst;
  IF src_balance::numeric-p.amount_minor < -9007199254740991 OR dst_balance::numeric+p.amount_minor > 9007199254740991
  THEN RAISE EXCEPTION 'captain pay exceeds supported range' USING ERRCODE='22003'; END IF;
  entry:=finance.next_entry('captain_earn:'||target::text,'captain_earn',target,p.currency,p.amount_minor);
  INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES
    (entry,src,-p.amount_minor),(entry,dst,p.amount_minor);
  UPDATE finance.accounts SET balance_minor=balance_minor-p.amount_minor WHERE id=src;
  UPDATE finance.accounts SET balance_minor=balance_minor+p.amount_minor WHERE id=dst;
  INSERT INTO finance.synthetic_captain_earnings(order_id,assignment_revision,captain_id,entry_id)
    VALUES(target,a.assignment_revision,a.captain_id,entry);
END;
$$;
-- +goose StatementEnd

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

-- +goose StatementBegin
CREATE FUNCTION finance.consent_merchant_agreement_version(subject uuid, target_store bigint, target_version uuid) RETURNS uuid
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    expiry timestamptz;
    prior_actor bigint;
    receipt uuid;
BEGIN
    -- Recheck live scope before readback or write. Version locking serializes
    -- identical attempts; owner/grant locks coordinate revocation.
    SELECT m.person_id, upper(v.effective) INTO actor, expiry
    FROM finance.store_agreement_versions v
    JOIN merchants.store_owners o ON o.store_id=v.store_id
    JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
    JOIN identity.identity_links l ON l.person_id=m.person_id AND l.provider_subject=subject
    JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=v.store_id AND g.revoked_at IS NULL
    WHERE v.id=target_version AND v.store_id=target_store AND v.scope='synthetic_preview'
    FOR UPDATE OF v FOR SHARE OF o,m,l,g;
    IF NOT FOUND THEN RETURN NULL; END IF;
    SELECT c.person_id,c.evidence_ref INTO prior_actor,receipt
    FROM finance.agreement_consents c WHERE c.version_id=target_version;
    IF FOUND THEN
        IF prior_actor<>actor THEN RETURN '00000000-0000-0000-0000-000000000000'::uuid; END IF;
        RETURN receipt;
    END IF;
    IF expiry<=clock_timestamp() THEN RETURN '00000000-0000-0000-0000-000000000000'::uuid; END IF;
    INSERT INTO finance.agreement_consents(version_id,person_id,evidence_ref)
    VALUES(target_version,actor,gen_random_uuid()) RETURNING evidence_ref INTO receipt;
    RETURN receipt;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.credit_customer_wallet(operator_subject uuid, target_person bigint, request_key uuid, credit_amount bigint, curr text) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE
    op_id bigint;
    existing_entry finance.journal_entries%ROWTYPE;
    idem_key text;
    clearing_acc bigint;
    cust_acc bigint;
    new_entry_id bigint;
BEGIN
    SELECT o.id INTO op_id
    FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id
    WHERE l.provider_subject = operator_subject AND o.state = 'active'
    FOR SHARE OF o, l;
    IF NOT FOUND THEN RETURN -2; END IF;

    IF credit_amount IS NULL OR credit_amount < 1 OR credit_amount > 9007199254740991 OR
       curr IS NULL OR curr !~ '^[A-Z]{3}$' THEN
        RETURN -3;
    END IF;

    PERFORM 1 FROM identity.people WHERE id = target_person FOR UPDATE;
    IF NOT FOUND THEN RETURN 0; END IF;

    idem_key := 'topup:' || request_key::text;
    SELECT * INTO existing_entry FROM finance.journal_entries WHERE idempotency_key = idem_key;
    IF FOUND THEN
        IF existing_entry.reference_type = 'topup' AND
           existing_entry.reference_id = target_person AND
           existing_entry.currency = curr AND
           existing_entry.amount_minor = credit_amount THEN
            RETURN existing_entry.id;
        END IF;
        RETURN -1;
    END IF;

    clearing_acc := finance.ensure_account('platform', 0, 'clearing', curr);
    cust_acc := finance.ensure_account('customer', target_person, 'available', curr);

    PERFORM id FROM finance.accounts WHERE id IN (clearing_acc, cust_acc) ORDER BY id FOR UPDATE;

    new_entry_id := finance.next_entry(idem_key, 'topup', target_person, curr, credit_amount);
    INSERT INTO finance.postings (entry_id, account_id, amount_minor) VALUES
        (new_entry_id, clearing_acc, -credit_amount),
        (new_entry_id, cust_acc, credit_amount);

    UPDATE finance.accounts SET balance_minor = balance_minor - credit_amount WHERE id = clearing_acc;
    UPDATE finance.accounts SET balance_minor = balance_minor + credit_amount WHERE id = cust_acc;

    RETURN new_entry_id;
EXCEPTION WHEN unique_violation THEN
    RETURN -1;
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.customer_checkout_cash_available(target_store bigint, curr text) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT CASE finance.customer_checkout_payment_readiness(target_store,curr)
      WHEN 'cash' THEN true WHEN 'wallet' THEN false ELSE NULL END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.customer_checkout_payment_readiness(target_store bigint, curr text) RETURNS text
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
    SELECT CASE
      WHEN curr IS NULL OR curr !~ '^[A-Z]{3}$' OR NOT EXISTS (
        SELECT FROM merchants.direct_stores WHERE id=target_store
      ) THEN NULL
      ELSE coalesce((SELECT payment_mode FROM finance.checkout_agreement_at(
        target_store,curr,statement_timestamp()
      )),'agreement_gap')
    END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.customer_inspected_wallet_refund(subject uuid, target_order bigint, target_item bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
  IF NOT EXISTS (SELECT FROM commerce.orders o JOIN identity.identity_links l ON l.person_id=o.customer_person_id
    WHERE o.id=target_order AND l.provider_subject=subject) THEN RETURN '404'::jsonb; END IF;
  RETURN coalesce(finance.inspected_wallet_refund_json(target_order,target_item)
    - ARRAY['requestId','reason','evidenceVersion','holdEntryId','settlementEntryId','walletMinor','cashMinor','merchantMinor','platformMinor'],'404'::jsonb);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.customer_partial_inspected_wallet_refund(subject uuid, target_order bigint, target_item bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
  IF NOT EXISTS (SELECT FROM commerce.orders o JOIN identity.identity_links l ON l.person_id=o.customer_person_id
    WHERE o.id=target_order AND l.provider_subject=subject) THEN RETURN '404'::jsonb; END IF;
  RETURN coalesce(finance.partial_inspected_wallet_refund_json(target_order,target_item)
    - ARRAY['requestId','reason','evidenceVersion','holdEntryId','settlementEntryId','walletMinor','cashMinor','merchantMinor','platformMinor'],'404'::jsonb);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.customer_synthetic_topup(subject uuid, provider text, transfer_ref uuid) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
    SELECT jsonb_build_object('provider',t.provider,'reference',t.transfer_ref,'status',t.status,
      'personId',t.person_id,'currency',t.currency,'grossMinor',t.gross,'feeMinor',t.fee,
      'netMinor',t.net,'entryId',t.entry_id)
    FROM finance.synthetic_topups t JOIN identity.identity_links l ON l.person_id=t.person_id
    WHERE l.provider_subject=$1 AND t.provider=$2 AND t.transfer_ref=$3;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.customer_synthetic_wallet_change(subject uuid, request_id uuid) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
    SELECT finance.synthetic_wallet_change_json(r.request_id)
    FROM finance.synthetic_wallet_change_requests r JOIN identity.identity_links l ON l.person_id=r.person_id
    WHERE l.provider_subject=$1 AND r.request_id=$2 AND r.subject=$1;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.customer_synthetic_wallet_changes(subject uuid) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
    SELECT coalesce(jsonb_agg(finance.synthetic_wallet_change_json(latest.request_id)
      ORDER BY latest.provider),'[]'::jsonb)
    FROM (
      SELECT DISTINCT ON (r.provider) r.provider,r.request_id
      FROM finance.synthetic_wallet_change_requests r
      JOIN identity.identity_links l ON l.person_id=r.person_id
      LEFT JOIN finance.synthetic_wallet_change_decisions d ON d.request_id=r.request_id
      WHERE l.provider_subject=$1 AND r.subject=$1
      ORDER BY r.provider,(d.request_id IS NULL) DESC,r.created_at DESC,r.request_id DESC
    ) latest;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.ensure_account(o_type text, o_id bigint, a_kind text, curr text) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    acc_id bigint;
BEGIN
    SELECT id INTO acc_id
    FROM finance.accounts
    WHERE owner_type = o_type AND owner_id = o_id AND account_kind = a_kind AND currency = curr;
    IF FOUND THEN RETURN acc_id; END IF;

    LOOP
        INSERT INTO finance.accounts (id, owner_type, owner_id, account_kind, currency)
        VALUES (nextval('finance.account_ids'), o_type, o_id, a_kind, curr)
        ON CONFLICT DO NOTHING
        RETURNING id INTO acc_id;
        IF FOUND THEN RETURN acc_id; END IF;

        SELECT id INTO acc_id
        FROM finance.accounts
        WHERE owner_type = o_type AND owner_id = o_id AND account_kind = a_kind AND currency = curr;
        IF FOUND THEN RETURN acc_id; END IF;
    END LOOP;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.has_verified_order_payment(target_order bigint) RETURNS boolean
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT EXISTS (
        SELECT FROM commerce.orders o
        JOIN finance.journal_entries s ON s.idempotency_key='order_settle:' || o.id::text
          AND s.reference_type='order_settle' AND s.reference_id=o.id
          AND s.currency=o.currency AND s.amount_minor=o.total_minor
        WHERE o.id=target_order AND finance.order_payment_source(o.id) IS NOT NULL
    );
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.hold_mixed_order_payment(subject uuid, target_order bigint, request_key uuid, expected_revision bigint, expected_amount bigint, expected_currency text) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE ord commerce.orders%ROWTYPE; split finance.order_tender_splits%ROWTYPE;
  attempt finance.order_payment_attempts%ROWTYPE; person bigint; customer_acc bigint; escrow_acc bigint;
  balance bigint; entry bigint;
BEGIN
  IF subject IS NULL OR request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid
    OR target_order IS NULL OR expected_revision IS NULL OR expected_revision<1
    OR expected_amount IS NULL OR expected_amount NOT BETWEEN 1 AND 9007199254740991
    OR expected_currency IS NULL OR expected_currency !~ '^[A-Z]{3}$' THEN RETURN -1; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('finance:order-payment:'||request_key::text,0));
  SELECT p.id INTO person FROM identity.people p JOIN identity.identity_links l ON l.person_id=p.id
    WHERE l.provider_subject=subject FOR KEY SHARE OF p;
  IF NOT FOUND THEN RETURN 0; END IF;
  SELECT * INTO ord FROM commerce.orders WHERE id=target_order AND customer_person_id=person FOR UPDATE;
  IF NOT FOUND THEN RETURN 0; END IF;
  PERFORM 1 FROM identity.identity_links WHERE provider_subject=subject AND person_id=person FOR SHARE;
  IF NOT FOUND THEN RETURN 0; END IF;
  SELECT * INTO split FROM finance.order_tender_splits WHERE order_id=target_order;
  IF NOT FOUND OR split.currency<>ord.currency OR split.wallet_minor::numeric+split.cash_minor<>ord.total_minor
    OR ord.total_minor<>expected_amount OR ord.currency<>expected_currency
    OR ord.status IN ('cancelled','rejected') THEN RETURN -1; END IF;
  SELECT * INTO attempt FROM finance.order_payment_attempts WHERE request_id=hold_mixed_order_payment.request_key;
  IF FOUND THEN
    IF attempt.order_id<>target_order OR attempt.customer_person_id<>person
      OR attempt.order_revision<>expected_revision OR attempt.amount_minor<>expected_amount
      OR attempt.currency<>expected_currency OR NOT finance.mixed_wallet_held(target_order)
      OR EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key='order_settle:'||target_order::text)
    THEN RETURN -1; END IF;
    RETURN attempt.hold_entry_id;
  END IF;
  IF ord.revision<>expected_revision OR ord.status NOT IN ('pending','accepted','ready')
    OR EXISTS (SELECT FROM finance.order_payment_attempts WHERE order_id=target_order)
    OR EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key IN
      ('order_hold:'||target_order::text,'order_release:'||target_order::text,'order_settle:'||target_order::text))
  THEN RETURN -1; END IF;
  customer_acc:=finance.ensure_account('customer',person,'available',ord.currency);
  escrow_acc:=finance.ensure_account('platform',0,'escrow',ord.currency);
  PERFORM id FROM finance.accounts WHERE id IN (customer_acc,escrow_acc) ORDER BY id FOR UPDATE;
  SELECT balance_minor INTO balance FROM finance.accounts WHERE id=customer_acc;
  IF balance<split.wallet_minor THEN RETURN -3; END IF;
  entry:=finance.next_entry('order_hold:'||target_order::text,'order_hold',target_order,ord.currency,split.wallet_minor);
  INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES
    (entry,customer_acc,-split.wallet_minor),(entry,escrow_acc,split.wallet_minor);
  UPDATE finance.accounts SET balance_minor=balance_minor-split.wallet_minor WHERE id=customer_acc;
  UPDATE finance.accounts SET balance_minor=balance_minor+split.wallet_minor WHERE id=escrow_acc;
  INSERT INTO finance.order_payment_attempts(request_id,order_id,customer_person_id,order_revision,amount_minor,currency,hold_entry_id)
    VALUES(request_key,target_order,person,expected_revision,expected_amount,expected_currency,entry);
  RETURN entry;
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.hold_order_payment(subject uuid, target_order bigint, request_key uuid) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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

    IF EXISTS (SELECT FROM finance.order_tenders WHERE order_id=target_order AND mode='mixed')
    THEN RETURN -1; END IF;

    idem_key := 'order_hold:' || target_order::text;
    SELECT id INTO existing_id FROM finance.journal_entries WHERE idempotency_key = idem_key;
    IF FOUND THEN
        -- A historical hold is not an active hold after release or settlement.
        -- The order lock serializes this decision with cancellation and settlement.
        IF ord.status IN ('cancelled','rejected') OR EXISTS (
            SELECT FROM finance.journal_entries
            WHERE idempotency_key IN ('order_release:' || target_order::text,
                                      'order_settle:' || target_order::text)
        ) THEN RETURN -1; END IF;
        RETURN existing_id;
    END IF;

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
CREATE FUNCTION finance.hold_order_payment_fenced(subject uuid, target_order bigint, request_key uuid, expected_revision bigint, expected_amount bigint, expected_currency text) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE o commerce.orders%ROWTYPE; a finance.order_payment_attempts%ROWTYPE; h finance.journal_entries%ROWTYPE;
  linked_person bigint; entry_id bigint;
BEGIN
  IF subject IS NULL OR request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid
    OR target_order IS NULL OR target_order NOT BETWEEN 1 AND 9007199254740991
    OR expected_revision IS NULL OR expected_revision<1 OR expected_amount IS NULL
    OR expected_amount NOT BETWEEN 1 AND 9007199254740991 OR expected_currency IS NULL
    OR expected_currency !~ '^[A-Z]{3}$' THEN RETURN -1; END IF;
  -- Serialize the identity across orders before taking the order lock.
  PERFORM pg_advisory_xact_lock(hashtextextended('finance:order-payment:'||request_key::text,0));
  -- Checkout locks the Person before reading an existing order. The attempt's
  -- foreign key also needs a Person KEY SHARE lock. Take it before the order
  -- to prevent a checkout replay and payment from waiting on each other.
  SELECT p.id INTO linked_person FROM identity.people p JOIN identity.identity_links l ON l.person_id=p.id
    WHERE l.provider_subject=subject FOR KEY SHARE OF p;
  IF NOT FOUND THEN RETURN 0; END IF;
  SELECT ord.* INTO o FROM commerce.orders ord JOIN identity.identity_links l
    ON l.person_id=ord.customer_person_id AND l.provider_subject=subject
    WHERE ord.id=target_order AND ord.customer_person_id=linked_person FOR UPDATE OF ord;
  IF NOT FOUND THEN RETURN 0; END IF;
  -- Match the order-then-identity lock order used by settlement. Recheck
  -- ownership after locking, so a concurrent revocation cannot authorize a debit.
  PERFORM 1 FROM identity.identity_links l WHERE l.provider_subject=subject
    AND l.person_id=o.customer_person_id FOR SHARE OF l;
  IF NOT FOUND THEN RETURN 0; END IF;
  IF EXISTS (SELECT FROM finance.order_tender_splits WHERE order_id=target_order) THEN
    RETURN finance.hold_mixed_order_payment(subject,target_order,request_key,expected_revision,expected_amount,expected_currency);
  END IF;
  SELECT * INTO a FROM finance.order_payment_attempts WHERE request_id=request_key;
  IF FOUND THEN
    IF a.order_id<>o.id OR a.customer_person_id<>o.customer_person_id OR a.order_revision<>expected_revision
      OR a.amount_minor<>expected_amount OR a.currency<>expected_currency OR o.total_minor<>a.amount_minor
      OR o.currency<>a.currency OR o.status IN ('cancelled','rejected') THEN RETURN -1; END IF;
    SELECT * INTO h FROM finance.journal_entries WHERE id=a.hold_entry_id;
    IF NOT FOUND OR h.idempotency_key<>'order_hold:'||o.id::text OR h.reference_type<>'order_hold'
      OR h.reference_id<>o.id OR h.currency<>a.currency OR h.amount_minor<>a.amount_minor OR EXISTS (
        SELECT FROM finance.journal_entries WHERE idempotency_key IN ('order_release:'||o.id::text,'order_settle:'||o.id::text))
    THEN RETURN -1; END IF;
    RETURN h.id;
  END IF;
  IF o.revision<>expected_revision OR o.total_minor<>expected_amount OR o.currency<>expected_currency
    OR EXISTS (SELECT FROM finance.order_payment_attempts WHERE order_id=o.id)
    OR EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key IN
      ('order_hold:'||o.id::text,'order_release:'||o.id::text,'order_settle:'||o.id::text)) THEN RETURN -1; END IF;
  -- The existing owner-only implementation preserves tender, account lock,
  -- balance and posting rules. It is inaccessible to the runtime role.
  entry_id:=finance.hold_order_payment(subject,o.id,request_key);
  IF entry_id<=0 THEN RETURN entry_id; END IF;
  INSERT INTO finance.order_payment_attempts(request_id,order_id,customer_person_id,order_revision,amount_minor,currency,hold_entry_id)
    VALUES (request_key,o.id,o.customer_person_id,expected_revision,expected_amount,expected_currency,entry_id);
  RETURN entry_id;
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.inspected_wallet_refund_candidate(target_order bigint, target_item bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    SET "TimeZone" TO 'UTC'
    AS $$
DECLARE
  o commerce.orders%ROWTYPE; i commerce.order_items%ROWTYPE; r commerce.return_inspections%ROWTYPE;
  coupon promotions.order_redemptions%ROWTYPE; has_coupon boolean;
  h finance.journal_entries%ROWTYPE; s finance.journal_entries%ROWTYPE;
  t finance.order_commission_terms%ROWTYPE; return_snapshot jsonb; ver text; posting_snapshot jsonb;
  customer_acc bigint; merchant_acc bigint; revenue_acc bigint; escrow_acc bigint;
  merchant_id bigint; merchant_person bigint; fee bigint; net bigint; n bigint;
BEGIN
  SELECT * INTO o FROM commerce.orders WHERE id=target_order;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  SELECT * INTO i FROM commerce.order_items WHERE order_id=target_order AND item_id=target_item;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  SELECT * INTO r FROM commerce.return_inspections WHERE order_id=target_order AND item_id=target_item;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  SELECT * INTO coupon FROM promotions.order_redemptions WHERE order_id=target_order;
  has_coupon:=FOUND;
  IF o.status<>'completed' OR o.total_minor<=0 OR r.condition IS DISTINCT FROM 'apparently_intact'
    OR r.inspected_at IS NULL OR r.quantity<>i.quantity
    OR (NOT has_coupon AND i.line_total_minor<>o.total_minor)
    OR EXISTS (SELECT FROM commerce.order_items WHERE order_id=target_order
      AND (unit_price_minor::numeric*quantity<>line_total_minor OR (item_id<>target_item AND line_total_minor<>0)))
    OR finance.order_payment_source(target_order) IS DISTINCT FROM 'wallet'
  THEN RETURN '409'::jsonb; END IF;
  -- A full return of one line requires no allocation across items. Refund
  -- only the original net payment. Coupon eligibility today is irrelevant.
  IF has_coupon AND (
    (SELECT count(*) FROM commerce.order_items WHERE order_id=target_order)<>1
    OR coupon.store_id IS DISTINCT FROM o.store_id OR coupon.currency IS DISTINCT FROM o.currency
    OR NOT EXISTS (SELECT FROM promotions.coupons c WHERE c.id=coupon.coupon_id
      AND c.store_id=o.store_id AND c.code=coupon.code)
    OR coupon.funding_source IS DISTINCT FROM 'merchant' OR coupon.released_at IS NOT NULL
    OR coupon.subtotal_minor IS DISTINCT FROM i.line_total_minor
    OR coupon.final_total_minor IS DISTINCT FROM o.total_minor
    OR coupon.discount_minor::numeric IS DISTINCT FROM coupon.subtotal_minor::numeric-o.total_minor
    OR coupon.discount_minor IS DISTINCT FROM CASE
      WHEN coupon.discount_type='fixed_minor' THEN least(coupon.discount_value,coupon.subtotal_minor)
      WHEN coupon.discount_type='percent_bps' AND coupon.discount_value BETWEEN 1 AND 10000
        THEN least(promotions.percent_discount_minor(coupon.subtotal_minor,coupon.discount_value),coupon.subtotal_minor)
      ELSE NULL END
  ) THEN RETURN '409'::jsonb; END IF;
  return_snapshot:=finance.return_evidence_snapshot(target_order,target_item);
  IF return_snapshot IS NULL OR NOT EXISTS (SELECT FROM finance.return_evidence_attestations a
    WHERE a.order_id=target_order AND a.item_id=target_item
      AND a.evidence_version=finance.return_evidence_version(return_snapshot) AND a.snapshot=return_snapshot)
  THEN RETURN '409'::jsonb; END IF;
  SELECT * INTO t FROM finance.order_commission_terms WHERE order_id=target_order;
  IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
  IF t.source<>'preview_agreement' OR NOT EXISTS (
    SELECT FROM finance.store_agreement_versions v
    JOIN finance.agreement_activations a ON a.version_id=v.id
    WHERE v.id=t.agreement_version_id AND v.scope='synthetic_preview'
      AND v.store_id=o.store_id AND v.currency=o.currency AND v.commission_bps=t.commission_bps
      AND v.payment_mode='wallet' AND v.collector='platform' AND v.rounding='truncate_minor'
      AND v.commission_basis='order_total' AND a.effective @> t.captured_at
  ) THEN RETURN '409'::jsonb; END IF;
  SELECT * INTO h FROM finance.journal_entries WHERE idempotency_key='order_hold:'||target_order::text;
  IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
  SELECT * INTO s FROM finance.journal_entries WHERE idempotency_key='order_settle:'||target_order::text;
  IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
  IF h.reference_type<>'order_hold' OR h.reference_id<>target_order OR h.currency<>o.currency
    OR h.amount_minor<>o.total_minor OR s.reference_type<>'order_settle' OR s.reference_id<>target_order
    OR s.currency<>o.currency OR s.amount_minor<>o.total_minor
    OR s.settled_commission_bps IS DISTINCT FROM t.commission_bps
    OR EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key='order_release:'||target_order::text)
  THEN RETURN '409'::jsonb; END IF;
  fee:=trunc(o.total_minor::numeric*t.commission_bps::numeric/10000)::bigint;
  net:=o.total_minor-fee;
  SELECT id INTO customer_acc FROM finance.accounts WHERE owner_type='customer'
    AND owner_id=o.customer_person_id AND account_kind='available' AND currency=o.currency;
  SELECT id INTO escrow_acc FROM finance.accounts WHERE owner_type='platform'
    AND owner_id=0 AND account_kind='escrow' AND currency=o.currency;
  -- Debit the beneficiary actually credited by the original settlement.
  SELECT a.id,a.owner_id INTO merchant_acc,merchant_id FROM finance.postings p
    JOIN finance.accounts a ON a.id=p.account_id
    WHERE p.entry_id=s.id AND p.amount_minor=net AND a.owner_type='merchant'
      AND a.account_kind='available' AND a.currency=o.currency
      AND a.owner_id=(SELECT so.merchant_id FROM merchants.store_owners so WHERE so.store_id=o.store_id);
  SELECT person_id INTO merchant_person FROM merchants.merchants WHERE id=merchant_id;
  IF merchant_person IS NULL THEN RETURN '409'::jsonb; END IF;
  IF fee>0 THEN
    SELECT id INTO revenue_acc FROM finance.accounts WHERE owner_type='platform'
      AND owner_id=0 AND account_kind='revenue' AND currency=o.currency;
  END IF;
  IF customer_acc IS NULL OR escrow_acc IS NULL OR merchant_acc IS NULL OR (fee>0 AND revenue_acc IS NULL)
    OR (SELECT count(*) FROM finance.postings WHERE entry_id=h.id)<>2
    OR NOT EXISTS (SELECT FROM finance.postings WHERE entry_id=h.id AND account_id=customer_acc AND amount_minor=-o.total_minor)
    OR NOT EXISTS (SELECT FROM finance.postings WHERE entry_id=h.id AND account_id=escrow_acc AND amount_minor=o.total_minor)
    OR (SELECT count(*) FROM finance.postings WHERE entry_id=s.id)<>(2+(CASE WHEN fee>0 THEN 1 ELSE 0 END))
    OR NOT EXISTS (SELECT FROM finance.postings WHERE entry_id=s.id AND account_id=escrow_acc AND amount_minor=-o.total_minor)
    OR NOT EXISTS (SELECT FROM finance.postings WHERE entry_id=s.id AND account_id=merchant_acc AND amount_minor=net)
    OR (fee>0 AND NOT EXISTS (SELECT FROM finance.postings WHERE entry_id=s.id AND account_id=revenue_acc AND amount_minor=fee))
  THEN RETURN '409'::jsonb; END IF;
  SELECT jsonb_agg(jsonb_build_array(p.entry_id,p.account_id,p.amount_minor,a.owner_type,a.owner_id,a.account_kind,a.currency)
                   ORDER BY p.entry_id,p.account_id)
    INTO posting_snapshot FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
    WHERE p.entry_id IN(h.id,s.id);
  ver:=finance.return_evidence_version(jsonb_build_object('return',return_snapshot,'terms',to_jsonb(t),
       'hold',to_jsonb(h),'settlement',to_jsonb(s),'postings',posting_snapshot,
       'merchantId',merchant_id,'merchantPerson',merchant_person,'customerPerson',o.customer_person_id)
       || CASE WHEN has_coupon THEN jsonb_build_object('coupon',to_jsonb(coupon),
            'line',jsonb_build_array(i.item_id,i.unit_price_minor,i.quantity,i.line_total_minor))
          ELSE '{}'::jsonb END);
  IF (SELECT balance_minor::numeric+o.total_minor FROM finance.accounts WHERE id=customer_acc)>9007199254740991
    OR (SELECT balance_minor FROM finance.accounts WHERE id=merchant_acc)<net
    OR (fee>0 AND (SELECT balance_minor FROM finance.accounts WHERE id=revenue_acc)<fee)
  THEN RETURN '409'::jsonb; END IF;
  RETURN jsonb_build_object('status','eligible','orderId',o.id,'itemId',i.item_id,'currency',o.currency,
    'amountMinor',o.total_minor,'walletMinor',o.total_minor,'cashMinor',0,'merchantMinor',net,'platformMinor',fee,'holdEntryId',h.id,
    'settlementEntryId',s.id,'evidenceVersion',ver,'customerAccount',customer_acc,
    'merchantAccount',merchant_acc,'revenueAccount',revenue_acc,'merchantNet',net,'fee',fee,
    'customerPerson',o.customer_person_id,'merchantPerson',merchant_person);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.inspected_wallet_refund_json(target_order bigint, target_item bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    SET "TimeZone" TO 'UTC'
    AS $$
  SELECT jsonb_build_object('status','recorded','requestId',r.request_id,'orderId',r.order_id,
    'itemId',r.item_id,'currency',r.currency,'amountMinor',r.amount_minor,
    'walletMinor',r.amount_minor,'cashMinor',0,'merchantMinor',r.merchant_minor,'platformMinor',r.platform_minor,'holdEntryId',r.hold_entry_id,
    'settlementEntryId',r.settlement_entry_id,'refundEntryId',r.refund_entry_id,
    'evidenceVersion',r.evidence_version,'reason',r.reason,'recordedAt',r.recorded_at)
  FROM finance.inspected_wallet_refunds r WHERE r.order_id=target_order AND r.item_id=target_item;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.legacy_captain_pay_candidates(target_order bigint DEFAULT NULL::bigint) RETURNS TABLE(order_id bigint, assignment_revision bigint, captain_id bigint, currency text, stage text)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
  SELECT o.id,e.revision,d.captain_id,o.currency,d.stage
  FROM commerce.orders o JOIN fulfillment.deliveries d ON d.order_id=o.id
  JOIN LATERAL (
    SELECT f.revision,f.recorded_at FROM fulfillment.events f
    WHERE f.order_id=o.id AND f.actor_id=d.captain_id AND f.action='claim'
    ORDER BY f.revision DESC LIMIT 1
  ) e ON true
  JOIN finance.order_commission_terms t ON t.order_id=o.id
  JOIN finance.store_agreement_versions v ON v.id=t.agreement_version_id AND v.scope='synthetic_preview'
  CROSS JOIN finance.captain_pay_cutover c
  WHERE ($1 IS NULL OR o.id=$1) AND o.delivery_source='bthwani' AND o.status IN ('ready','completed')
    AND d.stage IN ('assigned','authorized','picked_up','delivered') AND e.recorded_at<c.installed_at
    AND NOT EXISTS(SELECT FROM finance.synthetic_captain_pay_assignments a
                   WHERE a.order_id=o.id AND a.assignment_revision=e.revision);
$_$;
-- +goose StatementEnd

CREATE TABLE finance.legacy_captain_pay_resolutions (
    request_id uuid NOT NULL,
    order_id bigint NOT NULL,
    assignment_revision bigint NOT NULL,
    captain_id bigint NOT NULL,
    policy_version bigint NOT NULL,
    reviewer_id bigint NOT NULL,
    reason text NOT NULL,
    resolved_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT legacy_captain_pay_resolutions_reason_check CHECK (((char_length(reason) >= 1) AND (char_length(reason) <= 500) AND (reason = btrim(reason)) AND (reason !~ '[[:cntrl:]]'::text))),
    CONSTRAINT legacy_captain_pay_resolutions_request_id_check CHECK ((request_id <> '00000000-0000-0000-0000-000000000000'::uuid))
);

-- +goose StatementBegin
CREATE FUNCTION finance.legacy_captain_pay_resolution_json(r finance.legacy_captain_pay_resolutions) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
  SELECT jsonb_build_object('requestId',r.request_id,'orderId',r.order_id,
    'assignmentRevision',r.assignment_revision,'captainId',r.captain_id,
    'policyVersion',r.policy_version,'reason',r.reason,'resolvedAt',r.resolved_at);
$$;
-- +goose StatementEnd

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

-- +goose StatementBegin
CREATE FUNCTION finance.list_captain_earnings(subject uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; balances jsonb; receipts jsonb; pending jsonb;
BEGIN
  SELECT c.person_id INTO actor FROM identity.identity_links l
    JOIN fulfillment.captains c ON c.person_id=l.person_id AND c.active
    WHERE l.provider_subject=subject FOR SHARE OF l,c;
  IF NOT FOUND THEN RETURN NULL; END IF;
  SELECT coalesce(jsonb_agg(jsonb_build_object('currency',q.currency,'confirmedMinor',q.balance_minor,
    'codReservedMinor',finance.cod_reserved_minor(q.id),'availableMinor',q.balance_minor-finance.cod_reserved_minor(q.id))
    ORDER BY q.currency),'[]'::jsonb) INTO balances
    FROM finance.accounts q WHERE q.owner_type='captain' AND q.owner_id=actor AND q.account_kind='earned';
  SELECT coalesce(jsonb_agg(finance.captain_earning_json(q) ORDER BY q.confirmed_at DESC,q.order_id DESC),'[]'::jsonb)
    INTO receipts FROM (SELECT * FROM finance.synthetic_captain_earnings WHERE captain_id=actor
      ORDER BY confirmed_at DESC,order_id DESC LIMIT 100) q;
  SELECT coalesce(jsonb_agg(jsonb_build_object('orderId',q.order_id,'assignmentRevision',q.assignment_revision,
    'currency',p.currency,'amountMinor',p.amount_minor,'policyVersion',p.version) ORDER BY q.order_id DESC),'[]'::jsonb)
    INTO pending FROM (
      SELECT a.* FROM finance.synthetic_captain_pay_assignments a
      JOIN fulfillment.deliveries d ON d.order_id=a.order_id AND d.captain_id=a.captain_id
      JOIN commerce.orders o ON o.id=a.order_id AND o.status IN ('ready','completed')
      WHERE a.captain_id=actor AND NOT EXISTS(SELECT FROM finance.synthetic_captain_earnings e WHERE e.order_id=a.order_id)
      AND d.stage IN ('assigned','authorized','picked_up','delivered')
      AND a.assignment_revision=(SELECT max(b.assignment_revision) FROM finance.synthetic_captain_pay_assignments b WHERE b.order_id=a.order_id)
      ORDER BY a.order_id DESC LIMIT 100
    ) q JOIN finance.synthetic_captain_pay_policies p ON p.version=q.policy_version;
  RETURN jsonb_build_object('balances',balances,'receipts',receipts,'pending',pending);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.list_captain_synthetic_payouts(operator_subject uuid) RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
  SELECT finance.payouts_for_role($1,'captain');
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.list_captain_synthetic_wallet_changes(subject uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE result jsonb;
BEGIN
    PERFORM finance.synthetic_wallet_reviewer_person($1);
    SELECT coalesce(jsonb_agg(finance.synthetic_captain_wallet_change_json(r.request_id)
      ORDER BY r.created_at,r.request_id),'[]'::jsonb) INTO result
    FROM finance.synthetic_captain_wallet_change_requests r WHERE NOT EXISTS
      (SELECT FROM finance.synthetic_captain_wallet_change_decisions d WHERE d.request_id=r.request_id);
    RETURN result;
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.list_merchant_agreement_versions(subject uuid, target_store bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'versionId', v.id, 'storeId', v.store_id, 'currency', v.currency,
           'commissionBps', v.commission_bps, 'commissionBasis', v.commission_basis,
           'collector', v.collector, 'paymentMode', v.payment_mode, 'rounding', v.rounding,
           'effectiveFrom', lower(v.effective), 'effectiveUntil', upper(v.effective),
           'scope', v.scope, 'consented', c.version_id IS NOT NULL,
           'reviewed', r.version_id IS NOT NULL, 'scheduled', a.version_id IS NOT NULL
           ) ORDER BY lower(v.effective), v.id), '[]'::jsonb)
    FROM finance.store_agreement_versions v
    JOIN merchants.store_owners o ON o.store_id=v.store_id
    JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
    JOIN identity.identity_links l ON l.person_id=m.person_id AND l.provider_subject=subject
    JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=v.store_id AND g.revoked_at IS NULL
    LEFT JOIN finance.agreement_consents c ON c.version_id=v.id
    LEFT JOIN finance.agreement_reviews r ON r.version_id=v.id
    LEFT JOIN finance.agreement_activations a ON a.version_id=v.id
    WHERE v.store_id=target_store AND v.scope='synthetic_preview'
    ;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.list_merchant_synthetic_wallet_changes(subject uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE result jsonb;
BEGIN
    PERFORM finance.synthetic_wallet_reviewer_person($1);
    SELECT coalesce(jsonb_agg(finance.synthetic_merchant_wallet_change_json(r.request_id)
      ORDER BY r.created_at,r.request_id),'[]'::jsonb) INTO result
    FROM finance.synthetic_merchant_wallet_change_requests r WHERE NOT EXISTS
      (SELECT FROM finance.synthetic_merchant_wallet_change_decisions d WHERE d.request_id=r.request_id);
    RETURN result;
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.list_operator_captain_earnings(subject uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
  PERFORM finance.captain_pay_approver(subject);
  RETURN (SELECT coalesce(jsonb_agg(finance.captain_earning_json(q)||jsonb_build_object('captainId',q.captain_id)
    ORDER BY q.confirmed_at DESC,q.order_id DESC),'[]'::jsonb)
    FROM (SELECT * FROM finance.synthetic_captain_earnings ORDER BY confirmed_at DESC,order_id DESC LIMIT 100) q);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.list_operator_captain_pay_policies(subject uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
  PERFORM finance.captain_pay_approver(subject);
  RETURN (SELECT coalesce(jsonb_agg(finance.captain_pay_policy_json(p) ORDER BY p.version DESC),'[]'::jsonb)
    FROM finance.synthetic_captain_pay_policies p);
END;
$$;
-- +goose StatementEnd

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

-- +goose StatementBegin
CREATE FUNCTION finance.list_operator_legacy_captain_pay(subject uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
  PERFORM finance.captain_pay_approver(subject);
  RETURN (SELECT coalesce(jsonb_agg(jsonb_build_object('orderId',q.order_id,
    'assignmentRevision',q.assignment_revision,'captainId',q.captain_id,
    'currency',q.currency,'stage',q.stage) ORDER BY q.order_id DESC),'[]'::jsonb)
    FROM (SELECT * FROM finance.legacy_captain_pay_candidates()
          WHERE captain_id<>finance.captain_pay_approver(subject) ORDER BY order_id DESC LIMIT 100) q);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.list_operator_shopping_evidence(subject uuid, before_id bigint DEFAULT NULL::bigint) RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT finance.list_operator_shopping_evidence_filtered(subject,before_id,false);
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.list_operator_shopping_evidence_filtered(subject uuid, before_id bigint, policy_only boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result jsonb; next_id bigint;
BEGIN
 PERFORM 1 FROM identity.identity_links l
 JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active'
 WHERE l.provider_subject=subject FOR SHARE OF l,o;
 IF NOT FOUND THEN RAISE EXCEPTION 'Finance access denied' USING ERRCODE='42501'; END IF;
 IF policy_only IS NULL OR (before_id IS NOT NULL AND (before_id<1 OR before_id>9007199254740991)) THEN
  RAISE EXCEPTION 'Invalid evidence filter or cursor' USING ERRCODE='22023'; END IF;
 WITH candidates AS (
  SELECT e.id,shopping.finance_custody_evidence(e.id) AS evidence
  FROM fulfillment.shopping_group_events e
  WHERE e.action IN ('confirm_delivery','receive_return') AND (before_id IS NULL OR e.id<before_id)
    AND (NOT policy_only OR e.action='confirm_delivery')
 ), page AS (
  SELECT id,evidence,row_number() OVER (ORDER BY id DESC) AS n
  FROM candidates WHERE evidence IS NOT NULL ORDER BY id DESC LIMIT 51
 )
 SELECT coalesce(jsonb_agg(evidence ORDER BY id DESC) FILTER (WHERE n<=50),'[]'::jsonb),
  CASE WHEN count(*)>50 THEN min(id) FILTER (WHERE n<=50) END
 INTO result,next_id FROM page;
 RETURN jsonb_build_object('items',result,'next',next_id);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.list_operator_store_commission_policies(subject uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; result jsonb;
BEGIN
  SELECT o.person_id INTO actor FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active'
    WHERE l.provider_subject=subject FOR SHARE OF l,o;
  IF NOT FOUND THEN RETURN '403'::jsonb; END IF;
  SELECT coalesce(jsonb_agg(finance.store_commission_policy_json(
      s.id,s.name,coalesce(c.commission_bps,500),coalesce(c.revision,0),
      EXISTS(SELECT FROM finance.store_commission_publishers g
        WHERE g.person_id=actor AND g.store_id=s.id AND g.enabled))
      ORDER BY s.id),'[]'::jsonb)
    INTO result FROM merchants.stores s
    LEFT JOIN finance.store_commissions c ON c.store_id=s.id;
  RETURN result;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.list_synthetic_payouts(operator_subject uuid) RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
  SELECT finance.payouts_for_role($1,'merchant');
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.list_synthetic_wallet_changes(operator_subject uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE result jsonb;
BEGIN
    PERFORM finance.synthetic_wallet_reviewer_person($1);
    SELECT coalesce(jsonb_agg(finance.synthetic_wallet_change_json(r.request_id) ORDER BY r.created_at,r.request_id),'[]'::jsonb)
    INTO result FROM finance.synthetic_wallet_change_requests r
    WHERE NOT EXISTS (SELECT FROM finance.synthetic_wallet_change_decisions d WHERE d.request_id=r.request_id);
    RETURN result;
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.lock_synthetic_merchant_wallet_actor(subject uuid) RETURNS TABLE(merchant_id bigint, person_id bigint)
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE target_person bigint; actor record;
BEGIN
    SELECT l.person_id INTO target_person FROM identity.identity_links l WHERE l.provider_subject=$1;
    IF NOT FOUND THEN RAISE EXCEPTION 'active merchant owner required' USING ERRCODE='42501'; END IF;
    PERFORM 1 FROM identity.people WHERE id=target_person FOR NO KEY UPDATE;
    SELECT * INTO actor FROM finance.synthetic_merchant_wallet_actor($1);
    IF actor.person_id IS DISTINCT FROM target_person THEN
      RAISE EXCEPTION 'merchant ownership changed' USING ERRCODE='23505';
    END IF;
    RETURN QUERY SELECT actor.merchant_id::bigint,actor.person_id::bigint;
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.merchant_inspected_wallet_refund(subject uuid, target_order bigint, target_item bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
  IF NOT EXISTS (SELECT FROM commerce.orders o JOIN merchants.store_owners so ON so.store_id=o.store_id
    JOIN merchants.merchants m ON m.id=so.merchant_id AND m.state='active'
    JOIN identity.identity_links l ON l.person_id=m.person_id AND l.provider_subject=subject
    JOIN identity.store_access_grants g ON g.store_id=o.store_id AND g.person_id=m.person_id AND g.revoked_at IS NULL
    WHERE o.id=target_order) THEN RETURN '404'::jsonb; END IF;
  RETURN coalesce(finance.inspected_wallet_refund_json(target_order,target_item)
    - ARRAY['requestId','reason','evidenceVersion','holdEntryId','settlementEntryId','walletMinor','cashMinor','merchantMinor','platformMinor'],'404'::jsonb);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.merchant_partial_inspected_wallet_refund(subject uuid, target_order bigint, target_item bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
  IF NOT EXISTS (SELECT FROM commerce.orders o JOIN merchants.store_owners so ON so.store_id=o.store_id
    JOIN merchants.merchants m ON m.id=so.merchant_id AND m.state='active'
    JOIN identity.identity_links l ON l.person_id=m.person_id AND l.provider_subject=subject
    JOIN identity.store_access_grants g ON g.store_id=o.store_id AND g.person_id=m.person_id AND g.revoked_at IS NULL
    WHERE o.id=target_order) THEN RETURN '404'::jsonb; END IF;
  RETURN coalesce(finance.partial_inspected_wallet_refund_json(target_order,target_item)
    - ARRAY['requestId','reason','evidenceVersion','holdEntryId','settlementEntryId','walletMinor','cashMinor','merchantMinor','platformMinor'],'404'::jsonb);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.merchant_store_payment_readiness(subject uuid, target_store bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object(
      'storeId',target_store,
      'gapCurrencies',coalesce((
        SELECT jsonb_agg(s.currency ORDER BY s.currency COLLATE "C")
        FROM (
          SELECT DISTINCT a.currency FROM finance.agreement_activations a
          WHERE a.store_id=target_store
        ) s
        WHERE finance.customer_checkout_payment_readiness(target_store,s.currency)='agreement_gap'
      ),'[]'::jsonb)
    )
    WHERE EXISTS (
      SELECT FROM merchants.store_owners o
      JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
      JOIN identity.identity_links l ON l.person_id=m.person_id AND l.provider_subject=subject
      JOIN identity.store_access_grants g ON g.person_id=m.person_id
        AND g.store_id=o.store_id AND g.revoked_at IS NULL
      WHERE o.store_id=target_store
    ) AND EXISTS (SELECT FROM merchants.direct_stores WHERE id=target_store);
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.merchant_synthetic_payout(subject uuid, request_id uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE actor record;
BEGIN
  SELECT * INTO actor FROM finance.synthetic_merchant_wallet_actor($1);
  RETURN (SELECT finance.synthetic_payout_json(p.request_id) FROM finance.synthetic_merchant_payouts p
    WHERE p.request_id=$2 AND p.owner_subject=$1 AND p.merchant_id=actor.merchant_id AND p.person_id=actor.person_id);
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.merchant_synthetic_payout_destinations(subject uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE actor record; result jsonb;
BEGIN
  SELECT * INTO actor FROM finance.synthetic_merchant_wallet_actor($1);
  SELECT coalesce(jsonb_agg(jsonb_build_object('provider',v.provider,'walletReference',v.wallet_ref,
      'bindingVersion',v.version) ORDER BY v.provider),'[]'::jsonb) INTO result
  FROM (
    SELECT DISTINCT ON (w.provider) w.provider,w.wallet_ref,w.version
    FROM finance.synthetic_merchant_wallet_versions w
    WHERE w.merchant_id=actor.merchant_id AND w.person_id=actor.person_id
    ORDER BY w.provider,w.version DESC
  ) v;
  RETURN result;
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.merchant_synthetic_payouts(subject uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE actor record; result jsonb;
BEGIN
  SELECT * INTO actor FROM finance.synthetic_merchant_wallet_actor($1);
  SELECT coalesce(jsonb_agg(finance.synthetic_payout_json(q.request_id) ORDER BY q.created_at DESC,q.request_id DESC),'[]'::jsonb)
    INTO result FROM (
      SELECT request_id,created_at FROM finance.synthetic_payout_receipt_data
      WHERE owner_subject=$1 AND merchant_id=actor.merchant_id AND person_id=actor.person_id
        AND status IN ('pending','approved')
      UNION ALL
      (SELECT request_id,created_at FROM finance.synthetic_payout_receipt_data
       WHERE owner_subject=$1 AND merchant_id=actor.merchant_id AND person_id=actor.person_id
         AND status IN ('confirmed','failed','rejected') ORDER BY created_at DESC,request_id DESC LIMIT 50)
    ) q;
  RETURN result;
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.merchant_synthetic_wallet_change(subject uuid, request_id uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE actor record;
BEGIN
    SELECT * INTO actor FROM finance.synthetic_merchant_wallet_actor($1);
    RETURN (SELECT finance.synthetic_merchant_wallet_change_json(r.request_id)
      FROM finance.synthetic_merchant_wallet_change_requests r
      WHERE r.request_id=$2 AND r.subject=$1 AND r.person_id=actor.person_id AND r.merchant_id=actor.merchant_id);
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.merchant_synthetic_wallet_changes(subject uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE actor record; result jsonb;
BEGIN
    SELECT * INTO actor FROM finance.synthetic_merchant_wallet_actor($1);
    SELECT coalesce(jsonb_agg(finance.synthetic_merchant_wallet_change_json(latest.request_id)
      ORDER BY latest.provider),'[]'::jsonb) INTO result
    FROM (
      SELECT DISTINCT ON (r.provider) r.provider,r.request_id
      FROM finance.synthetic_merchant_wallet_change_requests r
      LEFT JOIN finance.synthetic_merchant_wallet_change_decisions d ON d.request_id=r.request_id
      WHERE r.subject=$1 AND r.person_id=actor.person_id AND r.merchant_id=actor.merchant_id
      ORDER BY r.provider,(d.request_id IS NULL) DESC,r.created_at DESC,r.request_id DESC
    ) latest;
    RETURN result;
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.mixed_wallet_held(target_order bigint) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
  SELECT finance.mixed_wallet_hold_evidence(target_order) AND NOT EXISTS (
    SELECT FROM finance.journal_entries WHERE idempotency_key='order_release:'||target_order::text);
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.mixed_wallet_hold_evidence(target_order bigint) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
  SELECT EXISTS (
    SELECT FROM finance.order_tender_splits s
    JOIN commerce.orders o ON o.id=s.order_id
    JOIN finance.journal_entries h ON h.idempotency_key='order_hold:'||o.id::text
      AND h.reference_type='order_hold' AND h.reference_id=o.id
      AND h.currency=s.currency AND h.amount_minor=s.wallet_minor
    WHERE s.order_id=target_order AND s.currency=o.currency
      AND s.wallet_minor::numeric+s.cash_minor=o.total_minor
      AND (SELECT count(*) FROM finance.postings p WHERE p.entry_id=h.id)=2
      AND EXISTS (SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
        WHERE p.entry_id=h.id AND p.amount_minor=-s.wallet_minor AND a.owner_type='customer'
          AND a.owner_id=o.customer_person_id AND a.account_kind='available' AND a.currency=o.currency)
      AND EXISTS (SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
        WHERE p.entry_id=h.id AND p.amount_minor=s.wallet_minor AND a.owner_type='platform'
          AND a.owner_id=0 AND a.account_kind='escrow' AND a.currency=o.currency)
  );
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.mixed_wallet_release_evidence(target_order bigint) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
  SELECT finance.mixed_wallet_hold_evidence(target_order) AND EXISTS (
    SELECT FROM finance.order_tender_splits t JOIN commerce.orders o ON o.id=t.order_id
    JOIN finance.journal_entries e ON e.idempotency_key='order_release:'||o.id::text
      AND e.reference_type='order_release' AND e.reference_id=o.id AND e.currency=o.currency
      AND e.amount_minor=t.wallet_minor
    WHERE t.order_id=target_order AND (SELECT count(*) FROM finance.postings WHERE entry_id=e.id)=2
      AND EXISTS (SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
        WHERE p.entry_id=e.id AND p.amount_minor=t.wallet_minor AND a.owner_type='customer'
          AND a.owner_id=o.customer_person_id AND a.account_kind='available' AND a.currency=o.currency)
      AND EXISTS (SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
        WHERE p.entry_id=e.id AND p.amount_minor=-t.wallet_minor AND a.owner_type='platform'
          AND a.owner_id=0 AND a.account_kind='escrow' AND a.currency=o.currency)
  );
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.next_entry(idem_key text, ref_type text, ref_id bigint, curr text, amt bigint) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    entry_id bigint;
BEGIN
    LOOP
        INSERT INTO finance.journal_entries (id, idempotency_key, reference_type, reference_id, currency, amount_minor)
        VALUES (nextval('finance.entry_ids'), idem_key, ref_type, ref_id, curr, amt)
        ON CONFLICT (id) DO NOTHING
        RETURNING id INTO entry_id;
        EXIT WHEN FOUND;
    END LOOP;
    RETURN entry_id;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.operator_account_reconciliation(subject uuid, target_account bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object(
      'accountId',a.id,'currency',a.currency,'recordedMinor',a.balance_minor::text,
      'postedMinor',p.posted::text,'differenceMinor',(a.balance_minor::numeric-p.posted)::text,
      'currencyMismatchCount',p.mismatches::text,
      'status',CASE WHEN p.mismatches>0 THEN 'currency_mismatch'
                    WHEN a.balance_minor::numeric<>p.posted THEN 'balance_mismatch' ELSE 'matched' END)
    FROM finance.accounts a
    CROSS JOIN LATERAL (
      SELECT coalesce(sum(x.amount_minor) FILTER (WHERE j.currency=a.currency),0)::numeric AS posted,
             count(*) FILTER (WHERE j.currency<>a.currency) AS mismatches
      FROM finance.postings x JOIN finance.journal_entries j ON j.id=x.entry_id
      WHERE x.account_id=a.id
    ) p
    WHERE a.id=target_account AND EXISTS (
      SELECT FROM identity.identity_links l JOIN operators.operators o ON o.person_id=l.person_id
      WHERE l.provider_subject=subject AND o.state='active'
    );
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.operator_captain_earning(subject uuid, target_order bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
  PERFORM finance.captain_pay_approver(subject);
  RETURN (SELECT finance.captain_earning_json(e)||jsonb_build_object('captainId',e.captain_id)
    FROM finance.synthetic_captain_earnings e WHERE e.order_id=target_order);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.operator_captain_synthetic_payout(operator_subject uuid, request_id uuid) RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
  SELECT finance.payout_for_role($1,$2,'captain');
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.operator_captain_synthetic_wallet_change(subject uuid, request_id uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
BEGIN
    PERFORM finance.synthetic_wallet_reviewer_person($1);
    RETURN finance.synthetic_captain_wallet_change_json($2);
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.operator_entry_reconciliation(subject uuid, target_entry bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('entryId',j.id,'currency',j.currency,
  'debitMinor',p.debits::text,'creditMinor',p.credits::text,'postingCount',p.count::text,
  'currencyMismatchCount',p.mismatches::text,
  'status',CASE WHEN p.mismatches>0 THEN 'currency_mismatch'
                WHEN p.count<2 THEN 'missing_postings'
                WHEN p.debits<>p.credits OR p.debits=0 THEN 'unbalanced' ELSE 'balanced' END)
 FROM finance.journal_entries j
 CROSS JOIN LATERAL (
  SELECT coalesce(sum(-x.amount_minor::numeric) FILTER(WHERE a.currency=j.currency AND x.amount_minor<0),0) AS debits,
   coalesce(sum(x.amount_minor::numeric) FILTER(WHERE a.currency=j.currency AND x.amount_minor>0),0) AS credits,
   count(*) AS count,count(*) FILTER(WHERE a.currency<>j.currency) AS mismatches
  FROM finance.postings x JOIN finance.accounts a ON a.id=x.account_id WHERE x.entry_id=j.id
 ) p
 WHERE j.id=target_entry AND EXISTS(
  SELECT FROM identity.identity_links l JOIN operators.operators o ON o.person_id=l.person_id
  WHERE l.provider_subject=subject AND o.state='active');
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.operator_legacy_captain_pay(subject uuid, target_order bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint;
BEGIN
  actor:=finance.captain_pay_approver(subject);
  IF target_order IS NULL OR target_order NOT BETWEEN 1 AND 9007199254740991 THEN RETURN NULL; END IF;
  RETURN (SELECT jsonb_build_object('orderId',q.order_id,'assignmentRevision',q.assignment_revision,
    'captainId',q.captain_id,'currency',q.currency,'stage',q.stage)
    FROM finance.legacy_captain_pay_candidates(target_order) q WHERE q.captain_id<>actor);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.operator_merchant_synthetic_wallet_change(subject uuid, request_id uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
BEGIN
    PERFORM finance.synthetic_wallet_reviewer_person($1);
    RETURN finance.synthetic_merchant_wallet_change_json($2);
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.operator_synthetic_payout(operator_subject uuid, request_id uuid) RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
  SELECT finance.payout_for_role($1,$2,'merchant');
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.operator_synthetic_topup(subject uuid, provider text, transfer_ref uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE result jsonb;
BEGIN
    PERFORM 1 FROM identity.identity_links l JOIN operators.operators o ON o.person_id=l.person_id
    WHERE l.provider_subject=$1 AND o.state='active' FOR SHARE OF l,o;
    IF NOT FOUND THEN RAISE EXCEPTION 'operator authorization required' USING ERRCODE='42501'; END IF;
    SELECT jsonb_build_object('provider',t.provider,'reference',t.transfer_ref,'status',t.status,
      'personId',t.person_id,'currency',t.currency,'grossMinor',t.gross,'feeMinor',t.fee,
      'netMinor',t.net,'entryId',t.entry_id) INTO result
    FROM finance.synthetic_topups t WHERE t.provider=$2 AND t.transfer_ref=$3 AND t.status IN ('confirmed','failed');
    RETURN result;
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.operator_synthetic_wallet_change(subject uuid, request_id uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
BEGIN
    PERFORM finance.synthetic_wallet_reviewer_person($1);
    RETURN finance.synthetic_wallet_change_json($2);
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.order_payment_source(target_order bigint) RETURNS text
    LANGUAGE plpgsql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    ord commerce.orders%ROWTYPE;
    cash_handed_over boolean;
    platform_collected boolean;
    has_hold boolean;
BEGIN
    SELECT * INTO ord FROM commerce.orders WHERE id=target_order;
    IF NOT FOUND OR ord.total_minor<=0 THEN RETURN NULL; END IF;
    IF EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key='order_release:' || target_order::text)
    THEN RETURN NULL; END IF;

    IF EXISTS (SELECT FROM finance.order_tender_splits WHERE order_id=target_order) THEN
        IF NOT finance.mixed_wallet_held(target_order) THEN RETURN NULL; END IF;
        IF EXISTS (
          SELECT FROM finance.order_tender_splits s
          JOIN finance.cod_custody c ON c.order_id=s.order_id AND c.store_id=ord.store_id
            AND c.currency=s.currency AND c.amount_minor=s.cash_minor AND c.status='collected'
          JOIN finance.cod_reservations r ON r.order_id=c.order_id AND r.captain_person_id=c.captain_person_id
            AND r.currency=c.currency AND r.amount_minor=c.amount_minor AND r.state='collected'
          JOIN finance.journal_entries e ON e.id=c.collect_entry_id AND e.reference_type='cod_collect'
            AND e.reference_id=c.order_id AND e.currency=c.currency AND e.amount_minor=c.amount_minor
          WHERE s.order_id=target_order AND finance.platform_cash_selected(target_order)
            AND EXISTS (SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
              WHERE p.entry_id=e.id AND p.amount_minor=s.cash_minor AND a.owner_type='platform'
                AND a.owner_id=0 AND a.account_kind='clearing' AND a.currency=s.currency)
            AND (SELECT coalesce(sum(p.amount_minor),0) FROM finance.postings p WHERE p.entry_id=e.id)=0
            AND NOT EXISTS (SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
              WHERE p.entry_id=e.id AND NOT (
                a.currency=s.currency AND
                ((a.owner_type='platform' AND a.owner_id=0 AND a.account_kind='clearing' AND p.amount_minor=s.cash_minor)
                 OR (a.owner_type='captain' AND a.owner_id=c.captain_person_id
                     AND a.account_kind IN ('available','earned') AND p.amount_minor<0))))
        ) THEN RETURN 'mixed'; END IF;
        RETURN NULL;
    END IF;

    SELECT EXISTS (
        SELECT FROM finance.cod_custody c
        JOIN finance.journal_entries collected ON collected.id=c.collect_entry_id
          AND collected.reference_type='cod_collect' AND collected.reference_id=target_order
          AND collected.currency=ord.currency AND collected.amount_minor=ord.total_minor
        JOIN finance.journal_entries handed ON handed.id=c.handover_entry_id
          AND handed.reference_type='cod_handover' AND handed.reference_id=target_order
          AND handed.currency=ord.currency AND handed.amount_minor=ord.total_minor
        WHERE c.order_id=target_order AND c.store_id=ord.store_id
          AND c.status='handed_over' AND c.currency=ord.currency AND c.amount_minor=ord.total_minor
    ) INTO cash_handed_over;

    SELECT EXISTS (
        SELECT FROM finance.cod_custody c
        JOIN finance.cod_reservations r ON r.order_id=c.order_id AND r.captain_person_id=c.captain_person_id
          AND r.state='collected' AND r.currency=c.currency AND r.amount_minor=c.amount_minor
        JOIN finance.journal_entries e ON e.id=c.collect_entry_id AND e.reference_type='cod_collect'
          AND e.reference_id=c.order_id AND e.currency=c.currency AND e.amount_minor=c.amount_minor
        WHERE c.order_id=target_order AND c.store_id=ord.store_id AND c.status='collected'
          AND c.currency=ord.currency AND c.amount_minor=ord.total_minor
          AND finance.platform_cash_selected(target_order)
    ) INTO platform_collected;

    SELECT EXISTS (SELECT FROM finance.journal_entries
                   WHERE idempotency_key='order_hold:' || target_order::text) INTO has_hold;
    IF cash_handed_over OR platform_collected THEN
        IF has_hold THEN RETURN NULL; END IF;
        RETURN 'cash';
    END IF;
    IF EXISTS (SELECT FROM finance.cod_custody WHERE order_id=target_order)
       OR EXISTS (SELECT FROM finance.order_tenders WHERE order_id=target_order) THEN RETURN NULL; END IF;
    IF EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key='order_hold:' || target_order::text
               AND reference_type='order_hold' AND reference_id=target_order
               AND currency=ord.currency AND amount_minor=ord.total_minor) THEN
        RETURN 'wallet';
    END IF;
    RETURN NULL;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.order_tender_for_party(subject uuid, target_order bigint, target_store bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE s finance.order_tender_splits%ROWTYPE; state text;
BEGIN
  IF target_store IS NULL THEN
    IF NOT EXISTS (SELECT FROM commerce.customer_orders o WHERE o.provider_subject=subject AND o.id=target_order)
      AND NOT EXISTS (SELECT FROM identity.identity_links l JOIN operators.operators op
        ON op.person_id=l.person_id AND op.state='active' WHERE l.provider_subject=subject)
    THEN RETURN NULL; END IF;
  ELSE
    IF NOT EXISTS (SELECT FROM commerce.store_orders o WHERE o.provider_subject=subject
      AND o.id=target_order AND o.store_id=target_store) THEN RETURN NULL; END IF;
  END IF;
  SELECT * INTO s FROM finance.order_tender_splits WHERE order_id=target_order;
  IF NOT FOUND THEN RETURN NULL; END IF;
  IF EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key='order_release:'||target_order::text) THEN
    IF NOT finance.mixed_wallet_release_evidence(target_order) OR EXISTS (
      SELECT FROM finance.journal_entries WHERE idempotency_key='order_settle:'||target_order::text
    ) THEN RAISE EXCEPTION 'Invalid mixed release evidence' USING ERRCODE='23514'; END IF;
    state:='released';
  ELSIF EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key='order_settle:'||target_order::text) THEN
    IF NOT finance.has_verified_order_payment(target_order) THEN
      RAISE EXCEPTION 'Invalid mixed settlement evidence' USING ERRCODE='23514'; END IF;
    state:='settled';
  ELSIF EXISTS (SELECT FROM finance.cod_custody WHERE order_id=target_order) THEN
    IF finance.order_payment_source(target_order) IS DISTINCT FROM 'mixed' THEN
      RAISE EXCEPTION 'Invalid mixed cash evidence' USING ERRCODE='23514'; END IF;
    state:='cash_collected';
  ELSIF finance.mixed_wallet_held(target_order) THEN state:='wallet_held';
  ELSIF EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key='order_hold:'||target_order::text) THEN
    RAISE EXCEPTION 'Invalid mixed payment evidence' USING ERRCODE='23514';
  ELSE state:='unpaid'; END IF;
  RETURN jsonb_build_object('walletMinor',s.wallet_minor,'cashMinor',s.cash_minor,'currency',s.currency,'state',state);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.partial_inspected_wallet_refund_candidate(target_order bigint, target_item bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF EXISTS(SELECT FROM commerce.order_measured_quantities WHERE order_id=target_order)
 THEN RETURN '409'::jsonb; END IF;
 RETURN finance.partial_inspected_wallet_refund_candidate_legacy(target_order,target_item);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.partial_inspected_wallet_refund_candidate_legacy(target_order bigint, target_item bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    SET "TimeZone" TO 'UTC'
    AS $$
DECLARE
  o commerce.orders%ROWTYPE; i commerce.order_items%ROWTYPE; r commerce.return_inspections%ROWTYPE;
  h finance.journal_entries%ROWTYPE; s finance.journal_entries%ROWTYPE;
  t finance.order_commission_terms%ROWTYPE; return_snapshot jsonb; ver text; posting_snapshot jsonb;
  customer_acc bigint; merchant_acc bigint; revenue_acc bigint; escrow_acc bigint;
  merchant_id bigint; merchant_person bigint; fee bigint; net bigint; amount bigint;
  line_count bigint; line_sum numeric; line_offset numeric; line_snapshot jsonb; original_fee bigint; exact_lines boolean;
BEGIN
  SELECT * INTO o FROM commerce.orders WHERE id=target_order;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  SELECT * INTO i FROM commerce.order_items WHERE order_id=target_order AND item_id=target_item;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  SELECT * INTO r FROM commerce.return_inspections WHERE order_id=target_order AND item_id=target_item;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  SELECT count(*),coalesce(sum(line_total_minor::numeric),0),
    coalesce(sum(line_total_minor::numeric) FILTER (WHERE item_id<target_item),0),
    jsonb_agg(jsonb_build_array(item_id,unit_price_minor,quantity,line_total_minor) ORDER BY item_id),
    bool_and(unit_price_minor::numeric*quantity=line_total_minor)
    INTO line_count,line_sum,line_offset,line_snapshot,exact_lines FROM commerce.order_items WHERE order_id=target_order;
  IF o.status<>'completed' OR o.total_minor<=0 OR r.condition IS DISTINCT FROM 'apparently_intact'
    OR r.inspected_at IS NULL OR r.quantity>i.quantity OR i.line_total_minor<=0
    OR line_sum<>o.total_minor OR exact_lines IS DISTINCT FROM true
    OR EXISTS (SELECT FROM promotions.order_redemptions WHERE order_id=target_order)
    OR (r.quantity=i.quantity AND i.line_total_minor=o.total_minor)
    OR finance.order_payment_source(target_order) IS DISTINCT FROM 'wallet'
  THEN RETURN '409'::jsonb; END IF;
  return_snapshot:=finance.return_evidence_snapshot(target_order,target_item);
  IF return_snapshot IS NULL OR NOT EXISTS (SELECT FROM finance.return_evidence_attestations a
    WHERE a.order_id=target_order AND a.item_id=target_item
      AND a.evidence_version=finance.return_evidence_version(return_snapshot) AND a.snapshot=return_snapshot)
  THEN RETURN '409'::jsonb; END IF;
  SELECT * INTO t FROM finance.order_commission_terms WHERE order_id=target_order;
  IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
  IF t.source<>'preview_agreement' OR NOT EXISTS (
    SELECT FROM finance.store_agreement_versions v
    JOIN finance.agreement_activations a ON a.version_id=v.id
    WHERE v.id=t.agreement_version_id AND v.scope='synthetic_preview'
      AND v.store_id=o.store_id AND v.currency=o.currency AND v.commission_bps=t.commission_bps
      AND v.payment_mode='wallet' AND v.collector='platform' AND v.rounding='truncate_minor'
      AND v.commission_basis='order_total' AND a.effective @> t.captured_at
  ) THEN RETURN '409'::jsonb; END IF;
  SELECT * INTO h FROM finance.journal_entries WHERE idempotency_key='order_hold:'||target_order::text;
  IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
  SELECT * INTO s FROM finance.journal_entries WHERE idempotency_key='order_settle:'||target_order::text;
  IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
  IF h.reference_type<>'order_hold' OR h.reference_id<>target_order OR h.currency<>o.currency
    OR h.amount_minor<>o.total_minor OR s.reference_type<>'order_settle' OR s.reference_id<>target_order
    OR s.currency<>o.currency OR s.amount_minor<>o.total_minor
    OR s.settled_commission_bps IS DISTINCT FROM t.commission_bps
    OR EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key='order_release:'||target_order::text)
  THEN RETURN '409'::jsonb; END IF;
  original_fee:=trunc(o.total_minor::numeric*t.commission_bps::numeric/10000)::bigint;
  fee:=original_fee;
  net:=o.total_minor-fee;
  SELECT id INTO customer_acc FROM finance.accounts WHERE owner_type='customer'
    AND owner_id=o.customer_person_id AND account_kind='available' AND currency=o.currency;
  SELECT id INTO escrow_acc FROM finance.accounts WHERE owner_type='platform'
    AND owner_id=0 AND account_kind='escrow' AND currency=o.currency;
  -- Debit the beneficiary actually credited by the original settlement.
  SELECT a.id,a.owner_id INTO merchant_acc,merchant_id FROM finance.postings p
    JOIN finance.accounts a ON a.id=p.account_id
    WHERE p.entry_id=s.id AND p.amount_minor=net AND a.owner_type='merchant'
      AND a.account_kind='available' AND a.currency=o.currency;
  SELECT person_id INTO merchant_person FROM merchants.merchants WHERE id=merchant_id;
  IF merchant_person IS NULL THEN RETURN '409'::jsonb; END IF;
  IF fee>0 THEN
    SELECT id INTO revenue_acc FROM finance.accounts WHERE owner_type='platform'
      AND owner_id=0 AND account_kind='revenue' AND currency=o.currency;
  END IF;
  IF customer_acc IS NULL OR escrow_acc IS NULL OR merchant_acc IS NULL OR (fee>0 AND revenue_acc IS NULL)
    OR (SELECT count(*) FROM finance.postings WHERE entry_id=h.id)<>2
    OR NOT EXISTS (SELECT FROM finance.postings WHERE entry_id=h.id AND account_id=customer_acc AND amount_minor=-o.total_minor)
    OR NOT EXISTS (SELECT FROM finance.postings WHERE entry_id=h.id AND account_id=escrow_acc AND amount_minor=o.total_minor)
    OR (SELECT count(*) FROM finance.postings WHERE entry_id=s.id)<>(2+(CASE WHEN fee>0 THEN 1 ELSE 0 END))
    OR NOT EXISTS (SELECT FROM finance.postings WHERE entry_id=s.id AND account_id=escrow_acc AND amount_minor=-o.total_minor)
    OR NOT EXISTS (SELECT FROM finance.postings WHERE entry_id=s.id AND account_id=merchant_acc AND amount_minor=net)
    OR (fee>0 AND NOT EXISTS (SELECT FROM finance.postings WHERE entry_id=s.id AND account_id=revenue_acc AND amount_minor=fee))
  THEN RETURN '409'::jsonb; END IF;
  SELECT jsonb_agg(jsonb_build_array(p.entry_id,p.account_id,p.amount_minor,a.owner_type,a.owner_id,a.account_kind,a.currency)
                   ORDER BY p.entry_id,p.account_id)
    INTO posting_snapshot FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
    WHERE p.entry_id IN(h.id,s.id);
  ver:=finance.return_evidence_version(jsonb_build_object('return',return_snapshot,'terms',to_jsonb(t),
       'hold',to_jsonb(h),'settlement',to_jsonb(s),'postings',posting_snapshot,
       'merchantId',merchant_id,'merchantPerson',merchant_person,'customerPerson',o.customer_person_id)
       || CASE WHEN line_count>1 THEN jsonb_build_object('lines',line_snapshot) ELSE '{}'::jsonb END);
  -- Require an exact unit price. Allocate the original settled commission
  -- using integer division, rounding down. The remainder
  -- stays with the unreturned units, preserving the original total and fee.
  amount:=i.unit_price_minor*r.quantity;
  fee:=(div(original_fee::numeric*(line_offset+amount),o.total_minor::numeric)
       -div(original_fee::numeric*line_offset,o.total_minor::numeric))::bigint;
  net:=amount-fee;
  IF amount<=0 OR net<0 OR fee<0 OR fee>amount THEN RETURN '409'::jsonb; END IF;
  IF (SELECT balance_minor::numeric+amount FROM finance.accounts WHERE id=customer_acc)>9007199254740991
    OR (SELECT balance_minor FROM finance.accounts WHERE id=merchant_acc)<net
    OR (fee>0 AND (SELECT balance_minor FROM finance.accounts WHERE id=revenue_acc)<fee)
  THEN RETURN '409'::jsonb; END IF;
  RETURN jsonb_build_object('status','eligible','orderId',o.id,'itemId',i.item_id,'currency',o.currency,
    'soldQuantity',i.quantity,'returnedQuantity',r.quantity,'amountMinor',amount,'walletMinor',amount,'cashMinor',0,'merchantMinor',net,'platformMinor',fee,'holdEntryId',h.id,
    'settlementEntryId',s.id,'evidenceVersion',ver,'customerAccount',customer_acc,
    'merchantAccount',merchant_acc,'revenueAccount',revenue_acc,'merchantNet',net,'fee',fee,
    'customerPerson',o.customer_person_id,'merchantPerson',merchant_person);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.partial_inspected_wallet_refund_json(target_order bigint, target_item bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    SET "TimeZone" TO 'UTC'
    AS $$
  SELECT jsonb_build_object('status','recorded','soldQuantity',r.sold_quantity,'returnedQuantity',r.returned_quantity,'requestId',r.request_id,'orderId',r.order_id,
    'itemId',r.item_id,'currency',r.currency,'amountMinor',r.amount_minor,
    'walletMinor',r.amount_minor,'cashMinor',0,'merchantMinor',r.merchant_minor,'platformMinor',r.platform_minor,'holdEntryId',r.hold_entry_id,
    'settlementEntryId',r.settlement_entry_id,'refundEntryId',r.refund_entry_id,
    'evidenceVersion',r.evidence_version,'reason',r.reason,'recordedAt',r.recorded_at)
  FROM finance.partial_inspected_wallet_refunds r WHERE r.order_id=target_order AND r.item_id=target_item;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.payout_dispatch_for_role(operator_subject uuid, request_id uuid, role_name text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE result jsonb; reviewer bigint; beneficiary bigint;
BEGIN
  reviewer:=finance.synthetic_payout_reviewer_person($1);
  SELECT p.person_id INTO beneficiary FROM finance.synthetic_all_payouts p WHERE p.request_id=$2 AND p.role=$3;
  IF FOUND AND reviewer=beneficiary THEN RAISE EXCEPTION 'self review forbidden' USING ERRCODE='42501'; END IF;
  SELECT jsonb_build_object('requestId',p.request_id,'ownerSubject',p.owner_subject,'provider',p.provider,
    'walletReference',p.wallet_ref,'currency',p.currency,'amountMinor',p.amount,'status',p.status)
    INTO result FROM finance.synthetic_all_payout_receipts p WHERE p.request_id=$2 AND p.role=$3;
  RETURN result;
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.payout_for_role(operator_subject uuid, request_id uuid, role_name text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
BEGIN
  PERFORM finance.synthetic_payout_reviewer_person($1);
  RETURN (SELECT finance.synthetic_payout_json(p.request_id) FROM finance.synthetic_all_payouts p WHERE p.request_id=$2 AND p.role=$3);
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.payout_post(request_id uuid, role text, owner_id bigint, currency text, amount bigint, phase text) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE src bigint; dst bigint; entry bigint; balance bigint; dest_balance bigint; source_kind text;
BEGIN
  IF $2 NOT IN ('merchant','captain') OR $2 IS NULL OR $3 IS NULL OR $3<1
     OR $5 IS NULL OR $5 NOT BETWEEN 1 AND 9007199254740991 THEN
    RAISE EXCEPTION 'invalid payout posting' USING ERRCODE='22023'; END IF;
  source_kind:=CASE WHEN $2='captain' THEN 'earned' ELSE 'available' END;
  IF $6='hold' THEN
    src:=finance.ensure_account($2,$3,source_kind,$4);
    dst:=finance.ensure_account($2,$3,'payout_escrow',$4);
  ELSIF $6='release' THEN
    src:=finance.ensure_account($2,$3,'payout_escrow',$4);
    dst:=finance.ensure_account($2,$3,source_kind,$4);
  ELSIF $6='settle' THEN
    src:=finance.ensure_account($2,$3,'payout_escrow',$4);
    dst:=finance.ensure_account('platform',0,'clearing',$4);
  ELSE RAISE EXCEPTION 'invalid payout phase' USING ERRCODE='22023'; END IF;
  PERFORM id FROM finance.accounts WHERE id IN (src,dst) ORDER BY id FOR UPDATE;
  SELECT balance_minor INTO balance FROM finance.accounts WHERE id=src;
  SELECT balance_minor INTO dest_balance FROM finance.accounts WHERE id=dst;
  IF $2='captain' AND $6='hold' THEN balance:=balance-finance.cod_reserved_minor(src); END IF;
  IF balance<$5 THEN RAISE EXCEPTION 'insufficient payout balance' USING ERRCODE='23505'; END IF;
  IF dest_balance::numeric+$5>9007199254740991 THEN
    RAISE EXCEPTION 'payout balance exceeds supported range' USING ERRCODE='22003'; END IF;
  entry:=finance.next_entry('synthetic_payout:'||$1::text||':'||$6,'payout_'||$6,$3,$4,$5);
  INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(entry,src,-$5),(entry,dst,$5);
  UPDATE finance.accounts SET balance_minor=balance_minor-$5 WHERE id=src;
  UPDATE finance.accounts SET balance_minor=balance_minor+$5 WHERE id=dst;
  RETURN entry;
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.payouts_for_role(operator_subject uuid, role_name text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE result jsonb;
BEGIN
  PERFORM finance.synthetic_payout_reviewer_person($1);
  SELECT coalesce(jsonb_agg(finance.synthetic_payout_json(q.request_id) ORDER BY q.created_at DESC,q.request_id DESC),'[]'::jsonb)
    INTO result FROM (
      SELECT request_id,created_at FROM finance.synthetic_all_payout_receipts WHERE role=$2 AND status IN ('pending','approved')
      UNION ALL
      (SELECT request_id,created_at FROM finance.synthetic_all_payout_receipts
       WHERE role=$2 AND status IN ('confirmed','failed','rejected') ORDER BY created_at DESC,request_id DESC LIMIT 50)
    ) q;
  RETURN result;
END;
$_$;
-- +goose StatementEnd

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

-- +goose StatementBegin
CREATE FUNCTION finance.preserve_agreement_evidence() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    RAISE EXCEPTION 'Agreement evidence is append-only' USING ERRCODE = '23514';
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.preserve_synthetic_wallet_change() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    RAISE EXCEPTION 'wallet change evidence is append-only' USING ERRCODE='23514';
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.preview_operator_agreements(subject uuid, target_store bigint, sample_minor bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result jsonb;
BEGIN
    IF sample_minor IS NULL OR sample_minor NOT BETWEEN 0 AND 9007199254740991 OR
       NOT EXISTS (SELECT FROM identity.identity_links l JOIN operators.operators op
                   ON op.person_id=l.person_id AND op.state='active' WHERE l.provider_subject=subject) OR
       NOT EXISTS (SELECT FROM merchants.stores WHERE id=target_store) THEN
        RETURN NULL;
    END IF;
    SELECT coalesce(jsonb_agg(jsonb_build_object(
        'version',jsonb_build_object('versionId',v.id,'storeId',v.store_id,'currency',v.currency,
          'commissionBps',v.commission_bps,'commissionBasis',v.commission_basis,'collector',v.collector,
          'paymentMode',v.payment_mode,'rounding',v.rounding,'effectiveFrom',lower(v.effective),
          'effectiveUntil',upper(v.effective),'scope',v.scope,'consented',c.version_id IS NOT NULL,
          'reviewed',r.version_id IS NOT NULL,'scheduled',a.version_id IS NOT NULL),
        'totalMinor',sample_minor,
        'commissionMinor',div(sample_minor::numeric*v.commission_bps::numeric,10000)::bigint,
        'merchantMinor',sample_minor-div(sample_minor::numeric*v.commission_bps::numeric,10000)::bigint
    ) ORDER BY lower(v.effective) DESC,v.id), '[]'::jsonb) INTO result
    FROM finance.store_agreement_versions v
    LEFT JOIN finance.agreement_consents c ON c.version_id=v.id
    LEFT JOIN finance.agreement_reviews r ON r.version_id=v.id
    LEFT JOIN finance.agreement_activations a ON a.version_id=v.id
    WHERE v.store_id=target_store AND v.scope='synthetic_preview';
    RETURN result;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.read_active_order_payment(subject uuid, target_order bigint, request_key uuid) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE o commerce.orders%ROWTYPE; h finance.journal_entries%ROWTYPE;
BEGIN
  IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid THEN RETURN -1; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('finance:order-payment:'||request_key::text,0));
  SELECT x.* INTO o FROM commerce.orders x JOIN identity.identity_links l
    ON l.person_id=x.customer_person_id AND l.provider_subject=subject
    WHERE x.id=target_order FOR SHARE OF x;
  IF NOT FOUND THEN RETURN 0; END IF;
  PERFORM 1 FROM identity.identity_links l WHERE l.provider_subject=subject
    AND l.person_id=o.customer_person_id FOR SHARE OF l;
  IF NOT FOUND THEN RETURN 0; END IF;
  IF EXISTS (SELECT FROM finance.order_payment_attempts WHERE request_id=request_key AND order_id<>o.id)
    OR EXISTS (SELECT FROM finance.order_payment_attempts WHERE order_id=o.id AND request_id<>request_key)
  THEN RETURN -1; END IF;
  SELECT * INTO h FROM finance.journal_entries WHERE idempotency_key='order_hold:'||o.id::text;
  IF NOT FOUND OR h.reference_type<>'order_hold' OR h.reference_id<>o.id OR h.currency<>o.currency
    OR h.amount_minor<>o.total_minor OR o.status IN ('cancelled','rejected') OR EXISTS (
      SELECT FROM finance.journal_entries WHERE idempotency_key IN ('order_release:'||o.id::text,'order_settle:'||o.id::text))
  THEN RETURN -1; END IF;
  RETURN h.id;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.read_inspected_wallet_refund(subject uuid, target_order bigint, target_item bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result jsonb; actor bigint;
BEGIN
  actor:=finance.synthetic_refund_approver(subject);
  IF actor IS NULL THEN RETURN '403'::jsonb; END IF;
  result:=finance.inspected_wallet_refund_json(target_order,target_item);
  IF result IS NOT NULL THEN RETURN result; END IF;
  result:=finance.inspected_wallet_refund_candidate(target_order,target_item);
  IF jsonb_typeof(result)='object' THEN
    IF actor IN ((result->>'customerPerson')::bigint,(result->>'merchantPerson')::bigint) THEN RETURN '403'::jsonb; END IF;
    RETURN result-ARRAY['customerAccount','merchantAccount','revenueAccount','merchantNet','fee','customerPerson','merchantPerson'];
  END IF;
  RETURN result;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.read_order_payment_attempt(subject uuid, target_order bigint, request_key uuid) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE o commerce.orders%ROWTYPE; a finance.order_payment_attempts%ROWTYPE;
  h finance.journal_entries%ROWTYPE; x finance.journal_entries%ROWTYPE; s finance.journal_entries%ROWTYPE; state text;
BEGIN
  IF subject IS NULL OR target_order IS NULL OR target_order NOT BETWEEN 1 AND 9007199254740991
    OR request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid THEN RETURN '400'::jsonb; END IF;
  SELECT x0.* INTO o FROM commerce.orders x0 JOIN identity.identity_links l
    ON l.person_id=x0.customer_person_id AND l.provider_subject=subject WHERE x0.id=target_order;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  SELECT * INTO a FROM finance.order_payment_attempts WHERE order_id=o.id AND request_id=request_key
    AND customer_person_id=o.customer_person_id;
  IF NOT FOUND THEN RETURN jsonb_build_object('orderId',o.id,'requestId',request_key,'state','absent',
    'terms',NULL,'holdEntryId',NULL,'releaseEntryId',NULL,'settlementEntryId',NULL); END IF;
  SELECT * INTO h FROM finance.journal_entries WHERE id=a.hold_entry_id;
  SELECT * INTO x FROM finance.journal_entries WHERE idempotency_key='order_release:'||o.id::text;
  SELECT * INTO s FROM finance.journal_entries WHERE idempotency_key='order_settle:'||o.id::text;
  IF EXISTS (SELECT FROM finance.order_tender_splits WHERE order_id=o.id) THEN
    IF h.id IS NULL OR h.idempotency_key<>'order_hold:'||o.id::text OR a.amount_minor<>o.total_minor OR a.currency<>o.currency OR NOT finance.mixed_wallet_hold_evidence(o.id)
      OR (x.id IS NOT NULL AND (x.reference_type<>'order_release' OR x.reference_id<>o.id OR x.currency<>o.currency
        OR NOT finance.mixed_wallet_release_evidence(o.id)))
      OR (s.id IS NOT NULL AND NOT finance.has_verified_order_payment(o.id))
      OR (x.id IS NOT NULL AND s.id IS NOT NULL) THEN RETURN '503'::jsonb; END IF;
    state:=CASE WHEN x.id IS NOT NULL THEN 'released' WHEN s.id IS NOT NULL THEN 'settled' ELSE 'held' END;
    RETURN jsonb_build_object('orderId',o.id,'requestId',a.request_id,'state',state,
      'terms',jsonb_build_object('revision',a.order_revision::text,'totalMinor',a.amount_minor,'currency',a.currency),
      'holdEntryId',h.id,'releaseEntryId',x.id,'settlementEntryId',s.id);
  END IF;
  IF h.id IS NULL OR h.idempotency_key<>'order_hold:'||o.id::text OR h.reference_type<>'order_hold'
    OR h.reference_id<>o.id OR h.currency<>a.currency OR h.amount_minor<>a.amount_minor
    OR x.id IS NOT NULL AND (x.reference_type<>'order_release' OR x.reference_id<>o.id OR x.currency<>a.currency OR x.amount_minor<>a.amount_minor)
    OR s.id IS NOT NULL AND (s.reference_type<>'order_settle' OR s.reference_id<>o.id OR s.currency<>a.currency OR s.amount_minor<>a.amount_minor)
    OR x.id IS NOT NULL AND s.id IS NOT NULL
  THEN RETURN '503'::jsonb; END IF;
  state:=CASE WHEN x.id IS NOT NULL THEN 'released' WHEN s.id IS NOT NULL THEN 'settled' ELSE 'held' END;
  RETURN jsonb_build_object('orderId',o.id,'requestId',a.request_id,'state',state,
    'terms',jsonb_build_object('revision',a.order_revision::text,'totalMinor',a.amount_minor,'currency',a.currency),
    'holdEntryId',h.id,'releaseEntryId',x.id,'settlementEntryId',s.id);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.read_order_settlement(operator_subject uuid, target_order bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object('entryId',e.id,'referenceType',e.reference_type,
                             'referenceId',e.reference_id,'currency',e.currency,'amountMinor',e.amount_minor)
    FROM finance.journal_entries e
    WHERE e.idempotency_key='order_settle:' || target_order::text
      AND e.reference_type='order_settle' AND e.reference_id=target_order
      AND EXISTS (
        SELECT 1 FROM identity.identity_links l
        JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active'
        WHERE l.provider_subject=operator_subject
      );
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.read_partial_inspected_wallet_refund(subject uuid, target_order bigint, target_item bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result jsonb; actor bigint;
BEGIN
  actor:=finance.synthetic_refund_approver(subject);
  IF actor IS NULL THEN RETURN '403'::jsonb; END IF;
  result:=finance.partial_inspected_wallet_refund_json(target_order,target_item);
  IF result IS NOT NULL THEN RETURN result; END IF;
  result:=finance.partial_inspected_wallet_refund_candidate(target_order,target_item);
  IF jsonb_typeof(result)='object' THEN
    IF actor IN ((result->>'customerPerson')::bigint,(result->>'merchantPerson')::bigint) THEN RETURN '403'::jsonb; END IF;
    RETURN result-ARRAY['customerAccount','merchantAccount','revenueAccount','merchantNet','fee','customerPerson','merchantPerson'];
  END IF;
  RETURN result;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.read_return_payment_evidence(subject uuid, before_order bigint, before_item bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT finance.read_return_payment_evidence_page(subject,before_order,before_item,false);
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.read_return_payment_evidence_page(subject uuid, before_order bigint, before_item bigint, include_attestation boolean) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE cutoff timestamptz;
BEGIN
    IF NOT EXISTS (SELECT FROM identity.identity_links l
        JOIN operators.operators op ON op.person_id=l.person_id AND op.state='active'
        WHERE l.provider_subject=subject) THEN RETURN '403'::jsonb; END IF;
    IF (before_order IS NULL)<>(before_item IS NULL) THEN RETURN '400'::jsonb; END IF;
    IF before_order IS NOT NULL THEN
        SELECT inspected_at INTO cutoff FROM commerce.return_inspections
        WHERE order_id=before_order AND item_id=before_item AND inspected_at IS NOT NULL;
        IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
    END IF;

    RETURN (
        WITH selected AS MATERIALIZED (
            SELECT r.order_id,r.item_id,r.quantity,r.condition,r.inspected_at
            FROM commerce.return_inspections r
            WHERE r.inspected_at IS NOT NULL AND (cutoff IS NULL OR
                (r.inspected_at,r.order_id,r.item_id)<(cutoff,before_order,before_item))
            ORDER BY r.inspected_at DESC,r.order_id DESC,r.item_id DESC LIMIT 21
        ),
        page AS (
            SELECT * FROM selected ORDER BY inspected_at DESC,order_id DESC,item_id DESC LIMIT 20
        ),
        snapshots AS MATERIALIZED (
            SELECT p.order_id,p.item_id,p.inspected_at,finance.return_evidence_snapshot(p.order_id,p.item_id) AS snapshot
            FROM page p
        ),
        evidence AS (
            SELECT e.order_id,e.item_id,e.inspected_at,(e.snapshot->'detail') ||
              CASE WHEN include_attestation THEN jsonb_build_object('attestation',
                  finance.return_evidence_attestation(e.order_id,e.item_id,finance.return_evidence_version(e.snapshot)))
              ELSE '{}'::jsonb END AS detail
            FROM snapshots e
        )
        SELECT jsonb_build_object('items',coalesce(jsonb_agg(detail ORDER BY inspected_at DESC,order_id DESC,item_id DESC),'[]'::jsonb),
          'more',(SELECT count(*)>20 FROM selected)) FROM evidence
    );
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.read_return_payment_evidence_with_coupons(subject uuid, before_order bigint, before_item bigint, include_attestation boolean) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE page jsonb; detail jsonb; coupon jsonb; items jsonb:='[]'::jsonb;
BEGIN
    page:=finance.read_return_payment_evidence_page(subject,before_order,before_item,include_attestation);
    IF jsonb_typeof(page) IS DISTINCT FROM 'object' THEN RETURN page; END IF;
    FOR detail IN SELECT value FROM jsonb_array_elements(page->'items') LOOP
        coupon:=finance.return_captured_coupon_snapshot((detail->>'orderId')::bigint);
        IF coupon IS NOT NULL THEN
            detail:=detail||jsonb_build_object('coupon',coupon->'projection');
        END IF;
        items:=items||jsonb_build_array(detail);
    END LOOP;
    RETURN jsonb_build_object('items',items,'more',page->'more','couponEvidenceIncluded',true);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.reconcile_synthetic_topup(operator_subject uuid, provider text, transfer_ref uuid, wallet_ref uuid, outcome text, currency text, gross bigint, fee bigint, net bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE
    p_subject ALIAS FOR $1;
    p_provider ALIAS FOR $2;
    p_transfer ALIAS FOR $3;
    p_wallet ALIAS FOR $4;
    p_outcome ALIAS FOR $5;
    p_currency ALIAS FOR $6;
    p_gross ALIAS FOR $7;
    p_fee ALIAS FOR $8;
    p_net ALIAS FOR $9;
    target bigint;
    row_data finance.synthetic_topups%ROWTYPE;
    clearing_id bigint;
    customer_id bigint;
    expense_id bigint;
    posted_id bigint;
BEGIN
    PERFORM 1 FROM identity.identity_links l JOIN operators.operators o ON o.person_id=l.person_id
    WHERE l.provider_subject=p_subject AND o.state='active' FOR SHARE OF l,o;
    IF NOT FOUND THEN RAISE EXCEPTION 'operator authorization required' USING ERRCODE='42501'; END IF;
    IF p_provider IS NULL OR p_provider NOT IN ('synthetic-a','synthetic-b')
       OR p_transfer IS NULL OR p_transfer='00000000-0000-0000-0000-000000000000'
       OR p_wallet IS NULL OR p_wallet='00000000-0000-0000-0000-000000000000'
       OR p_outcome IS NULL OR p_outcome NOT IN ('pending','confirmed','failed')
       OR p_currency IS NULL OR p_currency !~ '^[A-Z]{3}$'
       OR p_gross IS NULL OR p_gross NOT BETWEEN 1 AND 9007199254740991
       OR p_fee IS NULL OR p_fee < 0 OR p_fee >= p_gross
       OR p_net IS NULL OR p_net <> p_gross-p_fee THEN
        RAISE EXCEPTION 'invalid synthetic evidence' USING ERRCODE='22023';
    END IF;
    -- Serialize an original provider reference before looking up its immutable intent.
    PERFORM pg_advisory_xact_lock(hashtextextended('finance:synthetic:'||p_provider||':'||p_transfer::text,0));
    SELECT b.person_id INTO target FROM finance.synthetic_customer_wallet_bindings b
    WHERE b.provider=p_provider AND b.wallet_ref=p_wallet;
    IF NOT FOUND THEN RAISE EXCEPTION 'unbound synthetic wallet' USING ERRCODE='22023'; END IF;
    PERFORM 1 FROM identity.people WHERE id=target FOR UPDATE;
    -- Recheck the immutable binding after locking the person. All wallet
    -- changes and new transfers serialize on this person.
    PERFORM 1 FROM finance.synthetic_customer_wallet_bindings b
      WHERE b.provider=p_provider AND b.wallet_ref=p_wallet AND b.person_id=target FOR SHARE;
    IF NOT FOUND THEN RAISE EXCEPTION 'wallet binding changed' USING ERRCODE='23505'; END IF;
    SELECT t.* INTO row_data FROM finance.synthetic_topups t
    WHERE t.provider=p_provider AND t.transfer_ref=p_transfer FOR UPDATE;
    IF FOUND THEN
        IF row_data.wallet_ref<>p_wallet OR row_data.person_id<>target OR row_data.currency<>p_currency
           OR row_data.gross<>p_gross OR row_data.fee<>p_fee OR row_data.net<>p_net
           OR (row_data.status<>'pending' AND row_data.status<>p_outcome) THEN
            RAISE EXCEPTION 'conflicting synthetic transfer' USING ERRCODE='23505';
        END IF;
        IF row_data.status=p_outcome THEN
            RETURN jsonb_build_object('provider',p_provider,'reference',p_transfer,'status',row_data.status,
              'personId',target,'currency',p_currency,'grossMinor',p_gross,'feeMinor',p_fee,
              'netMinor',p_net,'entryId',row_data.entry_id);
        END IF;
    ELSE
        -- Once a replacement is approved, new transfers must use the latest
        -- wallet. Previously recorded transfers retain their original owner.
        IF EXISTS (SELECT FROM finance.synthetic_customer_wallet_versions v
          WHERE v.person_id=target AND v.provider=p_provider)
          AND NOT EXISTS (SELECT FROM finance.synthetic_customer_wallet_versions v
            WHERE v.person_id=target AND v.provider=p_provider AND v.wallet_ref=p_wallet
              AND v.version=(SELECT max(x.version) FROM finance.synthetic_customer_wallet_versions x
                WHERE x.person_id=target AND x.provider=p_provider)) THEN
            RAISE EXCEPTION 'retired wallet cannot receive new transfers' USING ERRCODE='23505';
        END IF;
        INSERT INTO finance.synthetic_topups(provider,transfer_ref,wallet_ref,person_id,currency,gross,fee,net,status)
        VALUES(p_provider,p_transfer,p_wallet,target,p_currency,p_gross,p_fee,p_net,'pending');
    END IF;
    IF p_outcome='confirmed' THEN
        clearing_id:=finance.ensure_account('platform',0,'clearing',p_currency);
        customer_id:=finance.ensure_account('customer',target,'available',p_currency);
        IF p_fee>0 THEN expense_id:=finance.ensure_account('platform',0,'expense',p_currency); END IF;
        PERFORM id FROM finance.accounts WHERE id IN (clearing_id,customer_id,expense_id) ORDER BY id FOR UPDATE;
        -- All amounts are exposed as safe JSON integers. Check the resulting
        -- balances while the affected accounts are locked, before any posting.
        IF EXISTS (SELECT FROM finance.accounts WHERE
            (id=customer_id AND balance_minor::numeric+p_gross>9007199254740991) OR
            (id=clearing_id AND balance_minor::numeric-p_net < -9007199254740991) OR
            (id=expense_id AND balance_minor::numeric-p_fee < -9007199254740991)) THEN
            RAISE EXCEPTION 'synthetic balance exceeds supported range' USING ERRCODE='22003';
        END IF;
        posted_id:=finance.next_entry('synthetic_topup:'||p_provider||':'||p_transfer::text,'topup',target,p_currency,p_gross);
        INSERT INTO finance.postings(entry_id,account_id,amount_minor)
        VALUES(posted_id,clearing_id,-p_net),(posted_id,customer_id,p_gross);
        IF p_fee>0 THEN
            INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(posted_id,expense_id,-p_fee);
            UPDATE finance.accounts SET balance_minor=balance_minor-p_fee WHERE id=expense_id;
        END IF;
        UPDATE finance.accounts SET balance_minor=balance_minor-p_net WHERE id=clearing_id;
        UPDATE finance.accounts SET balance_minor=balance_minor+p_gross WHERE id=customer_id;
    END IF;
    UPDATE finance.synthetic_topups t SET status=p_outcome,entry_id=posted_id
    WHERE t.provider=p_provider AND t.transfer_ref=p_transfer;
    RETURN jsonb_build_object('provider',p_provider,'reference',p_transfer,'status',p_outcome,
      'personId',target,'currency',p_currency,'grossMinor',p_gross,'feeMinor',p_fee,
      'netMinor',p_net,'entryId',posted_id);
END;
$_$;
-- +goose StatementEnd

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

-- +goose StatementBegin
CREATE FUNCTION finance.refund_inspected_wallet_order(subject uuid, target_order bigint, target_item bigint, request_key uuid, expected_version text, reason text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE actor bigint; previous finance.inspected_wallet_refunds%ROWTYPE; candidate jsonb;
  cust bigint; merch bigint; rev bigint; net bigint; fee bigint; amount bigint; entry bigint; curr text; merchant_person bigint;
BEGIN
  actor:=finance.synthetic_refund_approver(subject);
  IF actor IS NULL THEN RETURN '403'::jsonb; END IF;
  IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'
    OR expected_version IS NULL OR expected_version !~ '^[a-f0-9]{64}$'
    OR reason IS DISTINCT FROM 'full_return_verified' THEN RETURN '400'::jsonb; END IF;
  -- Global request identity fences reuse across orders, including concurrent requests.
  PERFORM pg_advisory_xact_lock(hashtextextended('finance:inspected-refund:'||request_key::text,0));
  PERFORM 1 FROM commerce.orders WHERE id=target_order FOR UPDATE;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  -- Order cancellation releases a coupon under the same order lock. Keep
  -- its captured evidence stable through the financial posting as well.
  PERFORM 1 FROM promotions.order_redemptions WHERE order_id=target_order FOR SHARE;
  IF EXISTS (SELECT FROM finance.partial_inspected_wallet_refunds WHERE request_id=request_key OR order_id=target_order)
  THEN RETURN '409'::jsonb; END IF;
  SELECT * INTO previous FROM finance.inspected_wallet_refunds WHERE request_id=request_key OR order_id=target_order LIMIT 1;
  IF FOUND THEN
    IF previous.order_id=target_order AND previous.item_id=target_item AND previous.request_id=request_key
      AND previous.evidence_version=expected_version AND previous.reason=reason AND previous.approved_by=actor
    THEN RETURN finance.inspected_wallet_refund_json(target_order,target_item); END IF;
    RETURN '409'::jsonb;
  END IF;
  -- Settlement credits the Store owner. Serialize any ownership or Person
  -- changes with the new posting, using the same mapping as settlement.
  PERFORM 1 FROM merchants.store_owners so
    JOIN merchants.merchants m ON m.id=so.merchant_id
    JOIN commerce.orders o ON o.store_id=so.store_id
    WHERE o.id=target_order FOR SHARE OF so,m;
  IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
  candidate:=finance.inspected_wallet_refund_candidate(target_order,target_item);
  IF jsonb_typeof(candidate)<>'object' THEN RETURN candidate; END IF;
  SELECT m.person_id INTO merchant_person FROM merchants.merchants m
    JOIN finance.accounts a ON a.owner_type='merchant' AND a.owner_id=m.id
    WHERE a.id=(candidate->>'merchantAccount')::bigint FOR SHARE OF m;
  IF NOT FOUND OR merchant_person IS DISTINCT FROM (candidate->>'merchantPerson')::bigint THEN RETURN '409'::jsonb; END IF;
  IF actor IN ((candidate->>'customerPerson')::bigint,merchant_person) THEN RETURN '403'::jsonb; END IF;
  IF candidate->>'evidenceVersion' IS DISTINCT FROM expected_version THEN RETURN '409'::jsonb; END IF;
  cust:=(candidate->>'customerAccount')::bigint; merch:=(candidate->>'merchantAccount')::bigint;
  rev:=(candidate->>'revenueAccount')::bigint; net:=(candidate->>'merchantNet')::bigint;
  fee:=(candidate->>'fee')::bigint; amount:=(candidate->>'amountMinor')::bigint; curr:=candidate->>'currency';
  PERFORM id FROM finance.accounts WHERE id IN(cust,merch,rev) ORDER BY id FOR UPDATE;
  -- Recheck balances after waiting for competing payouts or transfers.
  IF (SELECT balance_minor::numeric+amount FROM finance.accounts WHERE id=cust)>9007199254740991
    OR (SELECT balance_minor FROM finance.accounts WHERE id=merch)<net
    OR (fee>0 AND (SELECT balance_minor FROM finance.accounts WHERE id=rev)<fee)
  THEN RETURN '409'::jsonb; END IF;
  entry:=finance.next_entry('order_refund:'||target_order::text,'order_refund',target_order,curr,amount);
  INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(entry,cust,amount),(entry,merch,-net);
  IF fee>0 THEN INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(entry,rev,-fee); END IF;
  UPDATE finance.accounts SET balance_minor=balance_minor+amount WHERE id=cust;
  UPDATE finance.accounts SET balance_minor=balance_minor-net WHERE id=merch;
  IF fee>0 THEN UPDATE finance.accounts SET balance_minor=balance_minor-fee WHERE id=rev; END IF;
  INSERT INTO finance.inspected_wallet_refunds(order_id,item_id,request_id,evidence_version,reason,approved_by,
    hold_entry_id,settlement_entry_id,refund_entry_id,currency,amount_minor,merchant_minor,platform_minor)
    VALUES(target_order,target_item,request_key,expected_version,reason,actor,(candidate->>'holdEntryId')::bigint,
      (candidate->>'settlementEntryId')::bigint,entry,curr,amount,net,fee);
  RETURN finance.inspected_wallet_refund_json(target_order,target_item);
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.refund_partial_inspected_wallet_order(subject uuid, target_order bigint, target_item bigint, request_key uuid, expected_version text, reason text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE actor bigint; previous finance.partial_inspected_wallet_refunds%ROWTYPE; candidate jsonb;
  cust bigint; merch bigint; rev bigint; net bigint; fee bigint; amount bigint; entry bigint; curr text; merchant_person bigint;
BEGIN
  actor:=finance.synthetic_refund_approver(subject);
  IF actor IS NULL THEN RETURN '403'::jsonb; END IF;
  IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'
    OR expected_version IS NULL OR expected_version !~ '^[a-f0-9]{64}$'
    OR reason IS DISTINCT FROM 'partial_return_verified' THEN RETURN '400'::jsonb; END IF;
  -- Global request identity fences reuse across orders, including concurrent requests.
  PERFORM pg_advisory_xact_lock(hashtextextended('finance:inspected-refund:'||request_key::text,0));
  PERFORM 1 FROM commerce.orders WHERE id=target_order FOR UPDATE;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  IF EXISTS (SELECT FROM finance.inspected_wallet_refunds WHERE request_id=request_key OR order_id=target_order)
  THEN RETURN '409'::jsonb; END IF;
  SELECT * INTO previous FROM finance.partial_inspected_wallet_refunds WHERE request_id=request_key OR (order_id=target_order AND item_id=target_item) LIMIT 1;
  IF FOUND THEN
    IF previous.order_id=target_order AND previous.item_id=target_item AND previous.request_id=request_key
      AND previous.evidence_version=expected_version AND previous.reason=reason AND previous.approved_by=actor
    THEN RETURN finance.partial_inspected_wallet_refund_json(target_order,target_item); END IF;
    RETURN '409'::jsonb;
  END IF;
  candidate:=finance.partial_inspected_wallet_refund_candidate(target_order,target_item);
  IF jsonb_typeof(candidate)<>'object' THEN RETURN candidate; END IF;
  SELECT m.person_id INTO merchant_person FROM merchants.merchants m
    JOIN finance.accounts a ON a.owner_type='merchant' AND a.owner_id=m.id
    WHERE a.id=(candidate->>'merchantAccount')::bigint FOR SHARE OF m;
  IF NOT FOUND OR merchant_person IS DISTINCT FROM (candidate->>'merchantPerson')::bigint THEN RETURN '409'::jsonb; END IF;
  IF actor IN ((candidate->>'customerPerson')::bigint,merchant_person) THEN RETURN '403'::jsonb; END IF;
  IF candidate->>'evidenceVersion' IS DISTINCT FROM expected_version THEN RETURN '409'::jsonb; END IF;
  cust:=(candidate->>'customerAccount')::bigint; merch:=(candidate->>'merchantAccount')::bigint;
  rev:=(candidate->>'revenueAccount')::bigint; net:=(candidate->>'merchantNet')::bigint;
  fee:=(candidate->>'fee')::bigint; amount:=(candidate->>'amountMinor')::bigint; curr:=candidate->>'currency';
  PERFORM id FROM finance.accounts WHERE id IN(cust,merch,rev) ORDER BY id FOR UPDATE;
  -- Recheck balances after waiting for competing payouts or transfers.
  IF (SELECT balance_minor::numeric+amount FROM finance.accounts WHERE id=cust)>9007199254740991
    OR (SELECT balance_minor FROM finance.accounts WHERE id=merch)<net
    OR (fee>0 AND (SELECT balance_minor FROM finance.accounts WHERE id=rev)<fee)
  THEN RETURN '409'::jsonb; END IF;
  entry:=finance.next_entry('partial_order_refund:'||target_order::text||
    CASE WHEN (SELECT count(*) FROM commerce.order_items WHERE order_id=target_order)>1
      THEN ':'||target_item::text ELSE '' END,'order_refund',target_order,curr,amount);
  INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(entry,cust,amount);
  IF net>0 THEN INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(entry,merch,-net); END IF;
  IF fee>0 THEN INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(entry,rev,-fee); END IF;
  UPDATE finance.accounts SET balance_minor=balance_minor+amount WHERE id=cust;
  UPDATE finance.accounts SET balance_minor=balance_minor-net WHERE id=merch;
  IF fee>0 THEN UPDATE finance.accounts SET balance_minor=balance_minor-fee WHERE id=rev; END IF;
  INSERT INTO finance.partial_inspected_wallet_refunds(order_id,item_id,request_id,evidence_version,reason,approved_by,
    hold_entry_id,settlement_entry_id,refund_entry_id,currency,sold_quantity,returned_quantity,amount_minor,merchant_minor,platform_minor)
    VALUES(target_order,target_item,request_key,expected_version,reason,actor,(candidate->>'holdEntryId')::bigint,
      (candidate->>'settlementEntryId')::bigint,entry,curr,(candidate->>'soldQuantity')::integer,
      (candidate->>'returnedQuantity')::integer,amount,net,fee);
  RETURN finance.partial_inspected_wallet_refund_json(target_order,target_item);
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.register_captain_wallet_request() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    INSERT INTO finance.synthetic_wallet_request_ids(request_id,role,person_id)
      VALUES(NEW.request_id,'captain',NEW.person_id);
    RETURN NEW;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.register_payout_identity() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
  INSERT INTO finance.synthetic_payout_identities(request_id,role) VALUES(NEW.request_id,TG_ARGV[0]);
  RETURN NEW;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.register_synthetic_wallet_owner() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE owner_id bigint; owner_role text;
BEGIN
    INSERT INTO finance.synthetic_wallet_owners(provider,wallet_ref,person_id,role)
      VALUES(NEW.provider,NEW.wallet_ref,NEW.person_id,TG_ARGV[0]) ON CONFLICT(provider,wallet_ref) DO NOTHING;
    SELECT person_id,role INTO owner_id,owner_role FROM finance.synthetic_wallet_owners
      WHERE provider=NEW.provider AND wallet_ref=NEW.wallet_ref;
    IF owner_id IS DISTINCT FROM NEW.person_id OR owner_role IS DISTINCT FROM TG_ARGV[0] THEN
      RAISE EXCEPTION 'wallet ownership conflict' USING ERRCODE='23505';
    END IF;
    RETURN NEW;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.register_synthetic_wallet_proof() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    IF NEW.proof_id IS NOT NULL THEN
      INSERT INTO finance.synthetic_wallet_proof_ids(proof_id,request_id) VALUES(NEW.proof_id,NEW.request_id);
    END IF;
    RETURN NEW;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.register_synthetic_wallet_request() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    IF TG_ARGV[0]='customer' THEN
      INSERT INTO finance.synthetic_wallet_request_ids(request_id,role,person_id)
        VALUES(NEW.request_id,'customer',NEW.person_id);
    ELSE
      INSERT INTO finance.synthetic_wallet_request_ids(request_id,role,person_id,merchant_id)
        VALUES(NEW.request_id,'merchant',NEW.person_id,NEW.merchant_id);
    END IF;
    RETURN NEW;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.release_if_held(subject uuid, target_order bigint) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    IF EXISTS (SELECT FROM finance.journal_entries
               WHERE idempotency_key = 'order_hold:' || target_order::text) THEN
        IF COALESCE(finance.release_order_hold(subject, target_order), 0) <= 0 THEN
            RAISE EXCEPTION 'Order hold release failed';
        END IF;
    END IF;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.release_order_hold(subject uuid, target_order bigint) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    ord commerce.orders%ROWTYPE;
    authorized boolean;
    idem_key text;
    existing_id bigint;
    escrow_acc bigint;
    cust_acc bigint;
    new_entry_id bigint;
    held_minor bigint;
BEGIN
    SELECT o.* INTO ord FROM commerce.orders o WHERE o.id = target_order FOR UPDATE OF o;
    IF NOT FOUND THEN RETURN 0; END IF;

    SELECT (
        EXISTS (
            SELECT 1 FROM identity.identity_links l
            WHERE l.person_id = ord.customer_person_id AND l.provider_subject = subject
        ) OR EXISTS (
            SELECT 1 FROM merchants.store_owners so
            JOIN merchants.merchants m ON m.id = so.merchant_id AND m.state = 'active'
            JOIN identity.identity_links l ON l.person_id = m.person_id
            JOIN identity.store_access_grants g ON g.store_id = so.store_id AND g.person_id = m.person_id AND g.revoked_at IS NULL
            WHERE so.store_id = ord.store_id AND l.provider_subject = subject
        ) OR EXISTS (
            SELECT 1 FROM identity.identity_links l
            JOIN operators.operators op ON op.person_id = l.person_id
            WHERE l.provider_subject = subject AND op.state = 'active'
        )
    ) INTO authorized;
    IF NOT authorized THEN RETURN 0; END IF;

    idem_key := 'order_release:' || target_order::text;
    SELECT id INTO existing_id FROM finance.journal_entries WHERE idempotency_key = idem_key;
    IF FOUND THEN RETURN existing_id; END IF;

    IF ord.status NOT IN ('cancelled', 'rejected') OR
       NOT EXISTS (SELECT 1 FROM finance.journal_entries WHERE idempotency_key = 'order_hold:' || target_order::text) OR
       EXISTS (SELECT 1 FROM finance.journal_entries WHERE idempotency_key = 'order_settle:' || target_order::text) THEN
        RETURN -1;
    END IF;

    held_minor := ord.total_minor;
    IF EXISTS (SELECT FROM finance.order_tender_splits WHERE order_id=target_order) THEN
        IF NOT finance.mixed_wallet_held(target_order) THEN RETURN -1; END IF;
        SELECT wallet_minor INTO held_minor FROM finance.order_tender_splits WHERE order_id=target_order;
    END IF;
    escrow_acc := finance.ensure_account('platform', 0, 'escrow', ord.currency);
    cust_acc := finance.ensure_account('customer', ord.customer_person_id, 'available', ord.currency);

    PERFORM id FROM finance.accounts WHERE id IN (escrow_acc, cust_acc) ORDER BY id FOR UPDATE;

    new_entry_id := finance.next_entry(idem_key, 'order_release', target_order, ord.currency, held_minor);
    INSERT INTO finance.postings (entry_id, account_id, amount_minor) VALUES
        (new_entry_id, escrow_acc, -held_minor),
        (new_entry_id, cust_acc, held_minor);

    UPDATE finance.accounts SET balance_minor = balance_minor - held_minor WHERE id = escrow_acc;
    UPDATE finance.accounts SET balance_minor = balance_minor + held_minor WHERE id = cust_acc;

    RETURN new_entry_id;
END;
$$;
-- +goose StatementEnd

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

-- +goose StatementBegin
CREATE FUNCTION finance.request_captain_synthetic_payout(subject uuid, request_id uuid, provider text, currency text, amount bigint, binding_version bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE actor bigint; prior finance.synthetic_captain_payouts%ROWTYPE;
  canceled finance.synthetic_captain_payout_cancellations%ROWTYPE; v bigint; wallet uuid; entry bigint;
BEGIN
  IF $2 IS NULL OR $2='00000000-0000-0000-0000-000000000000' OR $3 IS NULL
     OR $3 NOT IN ('synthetic-a','synthetic-b') OR $4 IS NULL OR $4 !~ '^[A-Z]{3}$'
     OR $5 IS NULL OR $5 NOT BETWEEN 1 AND 9007199254740991 OR $6 IS NULL OR $6 NOT BETWEEN 0 AND 9007199254740991
  THEN RAISE EXCEPTION 'invalid payout request' USING ERRCODE='22023'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('finance:synthetic-payout:'||$2::text,0));
  actor:=finance.synthetic_captain_wallet_actor($1,true);
  SELECT * INTO prior FROM finance.synthetic_captain_payouts p WHERE p.request_id=$2;
  IF FOUND THEN
    IF prior.owner_subject<>$1 OR prior.person_id<>actor THEN
      RAISE EXCEPTION 'payout request unavailable' USING ERRCODE='42501'; END IF;
    IF prior.provider<>$3 OR prior.currency<>$4 OR prior.amount<>$5 OR prior.binding_version<>$6 THEN
      RAISE EXCEPTION 'conflicting payout request' USING ERRCODE='23505'; END IF;
    RETURN finance.synthetic_payout_json($2);
  END IF;
  SELECT * INTO canceled FROM finance.synthetic_captain_payout_cancellations c WHERE c.request_id=$2;
  IF FOUND THEN
    IF canceled.owner_subject<>$1 OR canceled.person_id<>actor THEN
      RAISE EXCEPTION 'payout request unavailable' USING ERRCODE='42501'; END IF;
    RAISE EXCEPTION 'payout request canceled' USING ERRCODE='23505';
  END IF;
  IF EXISTS(SELECT FROM finance.synthetic_payout_identities i WHERE i.request_id=$2) THEN
    RAISE EXCEPTION 'payout request unavailable' USING ERRCODE='42501'; END IF;
  SELECT w.version,w.wallet_ref INTO v,wallet FROM finance.synthetic_captain_wallet_versions w
    WHERE w.person_id=actor AND w.provider=$3 ORDER BY w.version DESC LIMIT 1;
  IF NOT FOUND THEN RAISE EXCEPTION 'approved captain wallet required' USING ERRCODE='22023'; END IF;
  IF v<>$6 THEN RAISE EXCEPTION 'captain wallet version changed' USING ERRCODE='23505'; END IF;
  entry:=finance.payout_post($2,'captain',actor,$4,$5,'hold');
  INSERT INTO finance.synthetic_captain_payouts(request_id,owner_subject,person_id,provider,wallet_ref,
    binding_version,currency,amount,hold_entry_id) VALUES($2,$1,actor,$3,wallet,v,$4,$5,entry);
  RETURN finance.synthetic_payout_json($2);
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.request_captain_synthetic_wallet_change(subject uuid, request_id uuid, provider text, wallet_ref uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE
    actor bigint;
    existing finance.synthetic_captain_wallet_change_requests%ROWTYPE;
    current_version bigint;
    current_wallet uuid;
BEGIN
    actor:=finance.synthetic_captain_wallet_actor($1,true);
    IF $2 IS NULL OR $2='00000000-0000-0000-0000-000000000000' OR $3 IS NULL
       OR $3 NOT IN ('synthetic-a','synthetic-b') OR $4 IS NULL
       OR $4='00000000-0000-0000-0000-000000000000' THEN
      RAISE EXCEPTION 'invalid wallet change' USING ERRCODE='22023';
    END IF;
    SELECT r.* INTO existing FROM finance.synthetic_captain_wallet_change_requests r WHERE r.request_id=$2;
    IF FOUND THEN
      IF existing.subject<>$1 OR existing.person_id<>actor THEN
        RAISE EXCEPTION 'request unavailable' USING ERRCODE='42501';
      END IF;
      IF existing.provider<>$3 OR existing.wallet_ref<>$4 THEN
        RAISE EXCEPTION 'conflicting request' USING ERRCODE='23505';
      END IF;
      RETURN finance.synthetic_captain_wallet_change_json($2);
    END IF;
    IF EXISTS (SELECT FROM finance.synthetic_captain_wallet_change_requests r
      WHERE r.person_id=actor AND r.provider=$3 AND NOT EXISTS
       (SELECT FROM finance.synthetic_captain_wallet_change_decisions d WHERE d.request_id=r.request_id)) THEN
      RAISE EXCEPTION 'wallet change already pending' USING ERRCODE='23505';
    END IF;
    SELECT v.version,v.wallet_ref INTO current_version,current_wallet
      FROM finance.synthetic_captain_wallet_versions v
      WHERE v.person_id=actor AND v.provider=$3 ORDER BY v.version DESC LIMIT 1;
    IF NOT FOUND THEN RAISE EXCEPTION 'verified initial wallet required' USING ERRCODE='22023'; END IF;
    IF current_wallet=$4 THEN RAISE EXCEPTION 'wallet already active' USING ERRCODE='23505'; END IF;
    INSERT INTO finance.synthetic_captain_wallet_change_requests
      (request_id,subject,person_id,provider,wallet_ref,expected_version)
      VALUES($2,$1,actor,$3,$4,current_version);
    RETURN finance.synthetic_captain_wallet_change_json($2);
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.request_merchant_synthetic_payout(subject uuid, request_id uuid, provider text, currency text, amount bigint, binding_version bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE actor record; prior finance.synthetic_merchant_payouts%ROWTYPE; version_id bigint; wallet uuid; entry bigint;
BEGIN
  IF $2 IS NULL OR $2='00000000-0000-0000-0000-000000000000' OR $3 IS NULL
     OR $3 NOT IN ('synthetic-a','synthetic-b') OR $4 IS NULL OR $4 !~ '^[A-Z]{3}$'
     OR $5 IS NULL OR $5 NOT BETWEEN 1 AND 9007199254740991 OR $6 IS NULL OR $6 NOT BETWEEN 0 AND 9007199254740991 THEN
    RAISE EXCEPTION 'invalid payout request' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('finance:synthetic-payout:'||$2::text,0));
  SELECT * INTO actor FROM finance.lock_synthetic_merchant_wallet_actor($1);
  SELECT p.* INTO prior FROM finance.synthetic_merchant_payouts p WHERE p.request_id=$2;
  IF FOUND THEN
    IF prior.owner_subject<>$1 OR prior.merchant_id<>actor.merchant_id OR prior.person_id<>actor.person_id THEN
      RAISE EXCEPTION 'payout request unavailable' USING ERRCODE='42501'; END IF;
    IF prior.provider<>$3 OR prior.currency<>$4 OR prior.amount<>$5 OR prior.binding_version<>$6 THEN
      RAISE EXCEPTION 'conflicting payout request' USING ERRCODE='23505'; END IF;
    RETURN finance.synthetic_payout_json($2);
  END IF;
  IF EXISTS (SELECT FROM finance.synthetic_merchant_payout_cancellations c WHERE c.request_id=$2) THEN
    RAISE EXCEPTION 'payout request canceled' USING ERRCODE='23505'; END IF;
  SELECT v.version,v.wallet_ref INTO version_id,wallet FROM finance.synthetic_merchant_wallet_versions v
    WHERE v.merchant_id=actor.merchant_id AND v.person_id=actor.person_id AND v.provider=$3
    ORDER BY v.version DESC LIMIT 1;
  IF NOT FOUND THEN RAISE EXCEPTION 'approved merchant wallet required' USING ERRCODE='22023'; END IF;
  IF version_id<>$6 THEN RAISE EXCEPTION 'merchant wallet version changed' USING ERRCODE='23505'; END IF;
  entry:=finance.synthetic_payout_post($2,actor.merchant_id,$4,$5,'hold');
  INSERT INTO finance.synthetic_merchant_payouts
    (request_id,owner_subject,merchant_id,person_id,provider,wallet_ref,binding_version,currency,amount,hold_entry_id)
    VALUES($2,$1,actor.merchant_id,actor.person_id,$3,wallet,version_id,$4,$5,entry);
  RETURN finance.synthetic_payout_json($2);
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.request_merchant_synthetic_wallet_change(subject uuid, request_id uuid, provider text, wallet_ref uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE
    actor record;
    existing finance.synthetic_merchant_wallet_change_requests%ROWTYPE;
    current_version bigint;
    current_wallet uuid;
BEGIN
    SELECT * INTO actor FROM finance.lock_synthetic_merchant_wallet_actor($1);
    IF $2 IS NULL OR $2='00000000-0000-0000-0000-000000000000' OR $3 IS NULL
       OR $3 NOT IN ('synthetic-a','synthetic-b') OR $4 IS NULL
       OR $4='00000000-0000-0000-0000-000000000000' THEN
      RAISE EXCEPTION 'invalid wallet change' USING ERRCODE='22023';
    END IF;
    SELECT r.* INTO existing FROM finance.synthetic_merchant_wallet_change_requests r WHERE r.request_id=$2;
    IF FOUND THEN
      IF existing.subject<>$1 OR existing.person_id<>actor.person_id OR existing.merchant_id<>actor.merchant_id THEN
        RAISE EXCEPTION 'request unavailable' USING ERRCODE='42501';
      END IF;
      IF existing.provider<>$3 OR existing.wallet_ref<>$4 THEN
        RAISE EXCEPTION 'conflicting request' USING ERRCODE='23505';
      END IF;
      RETURN finance.synthetic_merchant_wallet_change_json($2);
    END IF;
    IF EXISTS (SELECT FROM finance.synthetic_merchant_wallet_change_requests r
      WHERE r.merchant_id=actor.merchant_id AND r.provider=$3 AND NOT EXISTS
       (SELECT FROM finance.synthetic_merchant_wallet_change_decisions d WHERE d.request_id=r.request_id)) THEN
      RAISE EXCEPTION 'wallet change already pending' USING ERRCODE='23505';
    END IF;
    SELECT v.version,v.wallet_ref INTO current_version,current_wallet
      FROM finance.synthetic_merchant_wallet_versions v
      WHERE v.merchant_id=actor.merchant_id AND v.person_id=actor.person_id AND v.provider=$3
      ORDER BY v.version DESC LIMIT 1;
    IF NOT FOUND THEN RAISE EXCEPTION 'verified initial wallet required' USING ERRCODE='22023'; END IF;
    IF current_wallet=$4 THEN RAISE EXCEPTION 'wallet already active' USING ERRCODE='23505'; END IF;
    INSERT INTO finance.synthetic_merchant_wallet_change_requests
      (request_id,subject,person_id,merchant_id,provider,wallet_ref,expected_version)
      VALUES($2,$1,actor.person_id,actor.merchant_id,$3,$4,current_version);
    RETURN finance.synthetic_merchant_wallet_change_json($2);
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.request_synthetic_wallet_change(subject uuid, request_id uuid, provider text, wallet_ref uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE
    actor bigint;
    current_version bigint;
    existing finance.synthetic_wallet_change_requests%ROWTYPE;
BEGIN
    IF $2 IS NULL OR $2='00000000-0000-0000-0000-000000000000' OR $3 IS NULL
       OR $3 NOT IN ('synthetic-a','synthetic-b') OR $4 IS NULL
       OR $4='00000000-0000-0000-0000-000000000000' THEN
        RAISE EXCEPTION 'invalid wallet change request' USING ERRCODE='22023';
    END IF;
    SELECT l.person_id INTO actor FROM identity.identity_links l WHERE l.provider_subject=$1 FOR SHARE;
    IF NOT FOUND THEN RAISE EXCEPTION 'linked identity required' USING ERRCODE='42501'; END IF;
    PERFORM 1 FROM identity.people WHERE id=actor FOR UPDATE;
    SELECT r.* INTO existing FROM finance.synthetic_wallet_change_requests r WHERE r.request_id=$2;
    IF FOUND THEN
        IF existing.subject<>$1 OR existing.person_id<>actor THEN
            RAISE EXCEPTION 'request unavailable' USING ERRCODE='42501';
        END IF;
        IF existing.provider<>$3 OR existing.wallet_ref<>$4 THEN
            RAISE EXCEPTION 'conflicting request' USING ERRCODE='23505';
        END IF;
        RETURN finance.synthetic_wallet_change_json($2);
    END IF;
    -- Only one unresolved change per person/provider. The person lock also
    -- serializes review, so a committed decision releases the next request.
    IF EXISTS (SELECT FROM finance.synthetic_wallet_change_requests r
      WHERE r.person_id=actor AND r.provider=$3 AND NOT EXISTS
        (SELECT FROM finance.synthetic_wallet_change_decisions d WHERE d.request_id=r.request_id)) THEN
        RAISE EXCEPTION 'wallet change already pending' USING ERRCODE='23505';
    END IF;
    IF NOT EXISTS (SELECT FROM finance.synthetic_customer_wallet_bindings b WHERE b.person_id=actor AND b.provider=$3) THEN
        RAISE EXCEPTION 'no approved wallet for provider' USING ERRCODE='22023';
    END IF;
    SELECT coalesce(max(v.version),0) INTO current_version FROM finance.synthetic_customer_wallet_versions v
      WHERE v.person_id=actor AND v.provider=$3;
    IF current_version>0 AND EXISTS (SELECT FROM finance.synthetic_customer_wallet_versions v
      WHERE v.person_id=actor AND v.provider=$3 AND v.version=current_version AND v.wallet_ref=$4) THEN
        RAISE EXCEPTION 'wallet already active' USING ERRCODE='23505';
    END IF;
    INSERT INTO finance.synthetic_wallet_change_requests(request_id,subject,person_id,provider,wallet_ref,expected_version)
      VALUES($2,$1,actor,$3,$4,current_version);
    RETURN finance.synthetic_wallet_change_json($2);
END;
$_$;
-- +goose StatementEnd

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

-- +goose StatementBegin
CREATE FUNCTION finance.resolve_legacy_captain_pay(subject uuid, request_id uuid, target_order bigint, assignment_revision bigint, policy_version bigint, reason text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE actor bigint; r finance.legacy_captain_pay_resolutions%ROWTYPE;
  candidate record; p finance.synthetic_captain_pay_policies%ROWTYPE;
BEGIN
  actor:=finance.captain_pay_approver(subject);
  IF request_id IS NULL OR request_id='00000000-0000-0000-0000-000000000000'
     OR target_order IS NULL OR target_order NOT BETWEEN 1 AND 9007199254740991
     OR assignment_revision IS NULL OR assignment_revision NOT BETWEEN 1 AND 9007199254740991
     OR policy_version IS NULL OR policy_version NOT BETWEEN 1 AND 9007199254740991
     OR reason IS NULL OR char_length(reason) NOT BETWEEN 1 AND 500 OR reason<>btrim(reason)
     OR reason ~ '[[:cntrl:]]' THEN
    RAISE EXCEPTION 'Invalid legacy Captain pay resolution' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('legacy-captain-pay:'||request_id::text,0));
  SELECT * INTO r FROM finance.legacy_captain_pay_resolutions x WHERE x.request_id=$2;
  IF FOUND THEN
    IF r.order_id<>$3 OR r.assignment_revision<>$4 OR r.policy_version<>$5
       OR r.reason<>$6 OR r.reviewer_id<>actor THEN
      RAISE EXCEPTION 'Conflicting legacy Captain pay resolution' USING ERRCODE='23505';
    END IF;
    RETURN finance.legacy_captain_pay_resolution_json(r);
  END IF;
  -- The fulfillment owner serializes assignment changes on the order.
  PERFORM id FROM commerce.orders WHERE id=target_order FOR UPDATE;
  SELECT * INTO candidate FROM finance.legacy_captain_pay_candidates($3) c
    WHERE c.assignment_revision=$4;
  IF NOT FOUND THEN RAISE EXCEPTION 'Legacy assignment is no longer unresolved' USING ERRCODE='23505'; END IF;
  IF candidate.captain_id=actor THEN
    RAISE EXCEPTION 'A Captain cannot resolve their own compensation' USING ERRCODE='42501';
  END IF;
  SELECT * INTO p FROM finance.synthetic_captain_pay_policies x
    WHERE x.version=$5 AND x.currency=candidate.currency;
  IF NOT FOUND THEN RAISE EXCEPTION 'Approved matching pay policy required' USING ERRCODE='22023'; END IF;
  INSERT INTO finance.synthetic_captain_pay_assignments(order_id,assignment_revision,captain_id,policy_version)
    VALUES($3,$4,candidate.captain_id,$5);
  INSERT INTO finance.legacy_captain_pay_resolutions(request_id,order_id,assignment_revision,captain_id,
    policy_version,reviewer_id,reason)
    VALUES($2,$3,$4,candidate.captain_id,$5,actor,$6) RETURNING * INTO r;
  -- This verifies the same payment and delivery evidence as a new assignment.
  PERFORM finance.confirm_captain_earnings(target_order);
  RETURN finance.legacy_captain_pay_resolution_json(r);
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.return_captured_coupon_snapshot(target_order bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE
    SET search_path TO 'pg_catalog'
    SET "TimeZone" TO 'UTC'
    AS $_$
DECLARE
    o commerce.orders%ROWTYPE; coupon promotions.order_redemptions%ROWTYPE;
    n bigint; gross numeric; exact_lines boolean; lines jsonb; expected_discount bigint;
BEGIN
    SELECT * INTO coupon FROM promotions.order_redemptions WHERE order_id=target_order;
    IF NOT FOUND THEN RETURN NULL; END IF;
    SELECT * INTO o FROM commerce.orders WHERE id=target_order;
    IF NOT FOUND THEN RAISE EXCEPTION 'Invalid captured coupon evidence' USING ERRCODE='23514'; END IF;
    SELECT count(*),sum(line_total_minor::numeric),
        bool_and(unit_price_minor::numeric*quantity=line_total_minor),
        jsonb_agg(jsonb_build_object('itemId',item_id,'title',title,'unit',unit,
          'unitPriceMinor',unit_price_minor,'quantity',quantity,'lineTotalMinor',line_total_minor) ORDER BY item_id)
    INTO n,gross,exact_lines,lines FROM commerce.order_items WHERE order_id=o.id;
    expected_discount:=CASE
      WHEN coupon.discount_type='fixed_minor' THEN least(coupon.discount_value,coupon.subtotal_minor)
      WHEN coupon.discount_type='percent_bps' AND coupon.discount_value BETWEEN 1 AND 10000
        THEN least(promotions.percent_discount_minor(coupon.subtotal_minor,coupon.discount_value),coupon.subtotal_minor)
      ELSE NULL END;
    IF n<1 OR n>50 OR exact_lines IS DISTINCT FROM true
      OR coupon.store_id IS DISTINCT FROM o.store_id OR coupon.currency IS DISTINCT FROM o.currency
      OR coupon.funding_source IS DISTINCT FROM 'merchant' OR coupon.released_at IS NOT NULL
      OR NOT EXISTS (SELECT FROM promotions.coupons c WHERE c.id=coupon.coupon_id
            AND c.store_id=o.store_id AND c.code=coupon.code)
      OR coupon.code !~ '^[A-Z0-9_-]{3,32}$'
      OR coupon.subtotal_minor NOT BETWEEN 0 AND 9007199254740991
      OR coupon.discount_value NOT BETWEEN 1 AND 9007199254740991
      OR coupon.subtotal_minor::numeric IS DISTINCT FROM gross
      OR coupon.final_total_minor IS DISTINCT FROM o.total_minor
      OR coupon.discount_minor IS DISTINCT FROM expected_discount
      OR coupon.discount_minor::numeric IS DISTINCT FROM gross-o.total_minor
    THEN RAISE EXCEPTION 'Invalid captured coupon evidence' USING ERRCODE='23514'; END IF;
    RETURN jsonb_build_object('coupon',to_jsonb(coupon),'lines',lines,'projection',jsonb_build_object(
      'orderId',o.id,'storeId',o.store_id,'couponId',coupon.coupon_id,
      'code',coupon.code,'title',coupon.title,'redeemedAt',coupon.redeemed_at,'fundingSource',coupon.funding_source,'currency',coupon.currency,
      'discountType',coupon.discount_type,'discountValue',coupon.discount_value,
      'subtotalMinor',coupon.subtotal_minor,'discountMinor',coupon.discount_minor,
      'finalTotalMinor',coupon.final_total_minor,'lineCount',n,'lines',lines));
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.return_evidence_attestation(target_order bigint, target_item bigint, current_version text) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    SET "TimeZone" TO 'UTC'
    AS $$
    SELECT jsonb_build_object('version',current_version,
        'state',CASE WHEN count(*) FILTER (WHERE a.evidence_version=current_version)>0 THEN 'recorded'
                     WHEN count(*)>0 THEN 'changed' ELSE 'pending' END,
        'recordedAt',max(a.attested_at) FILTER (WHERE a.evidence_version=current_version))
    FROM finance.return_evidence_attestations a WHERE a.order_id=target_order AND a.item_id=target_item;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.return_evidence_snapshot(target_order bigint, target_item bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT CASE WHEN m.item_id IS NULL THEN finance.return_evidence_snapshot_legacy(target_order,target_item)
  WHEN r.item_id IS NOT NULL AND (r.kind,r.received_base)=(m.kind,m.requested_base)
  THEN finance.return_evidence_snapshot_legacy(target_order,target_item)
   ||jsonb_build_object('measured',commerce.measured_quantity_projection(target_order,target_item),
     'measuredReceipt',jsonb_build_object('kind',r.kind,'receivedBase',r.received_base))
  ELSE NULL END
 FROM (SELECT 1) singleton
 LEFT JOIN commerce.order_measured_quantities m ON m.order_id=target_order AND m.item_id=target_item
 LEFT JOIN commerce.measured_return_receipts r ON r.order_id=m.order_id AND r.item_id=m.item_id;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.return_evidence_snapshot_legacy(target_order bigint, target_item bigint) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    SET "TimeZone" TO 'UTC'
    AS $$
    SELECT jsonb_build_object('detail',jsonb_build_object(
              'orderId',o.id,'storeId',o.store_id,'itemId',p.item_id,'title',i.title,'unit',i.unit,
              'soldQuantity',i.quantity,'returnedQuantity',p.quantity,'condition',p.condition,'inspectedAt',p.inspected_at,
              'reason',r.reason,'currency',o.currency,'orderTotalMinor',o.total_minor,'lineTotalMinor',i.line_total_minor,
              'paymentState',CASE
                WHEN h.id IS NOT NULL AND (h.reference_type<>'order_hold' OR h.reference_id<>o.id OR h.currency<>o.currency OR h.amount_minor<>o.total_minor)
                  OR x.id IS NOT NULL AND (x.reference_type<>'order_release' OR x.reference_id<>o.id OR x.currency<>o.currency OR x.amount_minor<>o.total_minor)
                  OR s.id IS NOT NULL AND (s.reference_type<>'order_settle' OR s.reference_id<>o.id OR s.currency<>o.currency OR s.amount_minor<>o.total_minor)
                  OR x.id IS NOT NULL AND s.id IS NOT NULL
                  OR h.id IS NULL AND (x.id IS NOT NULL OR s.id IS NOT NULL)
                  OR o.total_minor=0 AND h.id IS NOT NULL THEN 'evidence_conflict'
                WHEN o.total_minor=0 THEN 'not_required'
                WHEN x.id IS NOT NULL THEN 'released'
                WHEN s.id IS NOT NULL THEN 'settled'
                WHEN h.id IS NOT NULL THEN 'held'
                ELSE 'no_evidence' END,
              'holdEntryId',CASE WHEN h.reference_type='order_hold' AND h.reference_id=o.id THEN h.id END,
              'releaseEntryId',CASE WHEN x.reference_type='order_release' AND x.reference_id=o.id THEN x.id END,
              'settlementEntryId',CASE WHEN s.reference_type='order_settle' AND s.reference_id=o.id THEN s.id END),
        'hold',jsonb_build_array(h.id,h.reference_type,h.reference_id,h.currency,h.amount_minor),
        'release',jsonb_build_array(x.id,x.reference_type,x.reference_id,x.currency,x.amount_minor),
        'settlement',jsonb_build_array(s.id,s.reference_type,s.reference_id,s.currency,s.amount_minor)) || coalesce(finance.return_captured_coupon_snapshot(o.id)-'projection','{}'::jsonb)
            FROM commerce.return_inspections p
            JOIN commerce.orders o ON o.id=p.order_id
            JOIN commerce.order_items i ON i.order_id=p.order_id AND i.item_id=p.item_id
            JOIN commerce.after_delivery_reviews r ON r.order_id=p.order_id
            LEFT JOIN finance.journal_entries h ON h.idempotency_key='order_hold:' || p.order_id::text
            LEFT JOIN finance.journal_entries x ON x.idempotency_key='order_release:' || p.order_id::text
            LEFT JOIN finance.journal_entries s ON s.idempotency_key='order_settle:' || p.order_id::text
    WHERE p.order_id=target_order AND p.item_id=target_item AND p.inspected_at IS NOT NULL;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.return_evidence_version(snapshot jsonb) RETURNS text
    LANGUAGE sql IMMUTABLE STRICT
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT encode(sha256(convert_to(snapshot::text,'UTF8')),'hex');
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.review_captain_synthetic_payout(operator_subject uuid, request_id uuid, decision text, reason text) RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
  SELECT finance.review_payout_for_role($1,$2,$3,$4,'captain');
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.review_captain_synthetic_wallet_change(operator_subject uuid, request_id uuid, decision text, reason text, proof_id uuid, proof_subject uuid, proof_provider text, proof_wallet uuid, proof_expires timestamp with time zone) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE
    reviewer bigint;
    req finance.synthetic_captain_wallet_change_requests%ROWTYPE;
    prior finance.synthetic_captain_wallet_change_decisions%ROWTYPE;
    actor bigint;
    current_version bigint;
    existing_owner bigint;
BEGIN
    reviewer:=finance.synthetic_wallet_reviewer_person($1);
    IF $2 IS NULL OR $2='00000000-0000-0000-0000-000000000000'
       OR $3 IS NULL OR $3 NOT IN ('approved','rejected') OR $4 IS NULL
       OR char_length($4) NOT BETWEEN 1 AND 500 OR $4<>btrim($4) OR $4 ~ '[[:cntrl:]]' THEN
      RAISE EXCEPTION 'invalid review' USING ERRCODE='22023';
    END IF;
    SELECT r.* INTO req FROM finance.synthetic_captain_wallet_change_requests r WHERE r.request_id=$2;
    IF NOT FOUND THEN RETURN NULL; END IF;
    IF reviewer=req.person_id THEN RAISE EXCEPTION 'self review forbidden' USING ERRCODE='42501'; END IF;
    IF $3='approved' AND NOT EXISTS
      (SELECT FROM finance.synthetic_captain_wallet_change_decisions d WHERE d.request_id=$2) THEN
      actor:=finance.synthetic_captain_wallet_actor(req.subject,true);
      IF actor<>req.person_id THEN RAISE EXCEPTION 'captain ownership changed' USING ERRCODE='23505'; END IF;
    END IF;
    PERFORM 1 FROM identity.people WHERE id=req.person_id FOR NO KEY UPDATE;
    SELECT d.* INTO prior FROM finance.synthetic_captain_wallet_change_decisions d WHERE d.request_id=$2;
    IF FOUND THEN
      IF prior.decision<>$3 OR prior.reason<>$4 OR
         (NOT ($5 IS NULL AND $6 IS NULL AND $7 IS NULL AND $8 IS NULL AND $9 IS NULL)
          AND (prior.proof_id,prior.proof_subject,prior.proof_provider,prior.proof_wallet,prior.proof_expires)
            IS DISTINCT FROM ($5,$6,$7,$8,$9)) THEN
        RAISE EXCEPTION 'conflicting review' USING ERRCODE='23505';
      END IF;
      RETURN finance.synthetic_captain_wallet_change_json($2);
    END IF;
    IF $3='approved' AND ($5 IS NULL OR $5='00000000-0000-0000-0000-000000000000'
       OR $6 IS DISTINCT FROM req.subject OR $7 IS DISTINCT FROM req.provider
       OR $8 IS DISTINCT FROM req.wallet_ref OR $9 IS NULL OR $9<=clock_timestamp()
       OR $9>clock_timestamp()+interval '15 minutes') THEN
      RAISE EXCEPTION 'verified unexpired wallet proof required' USING ERRCODE='22023';
    END IF;
    IF $3='rejected' AND ($5 IS NOT NULL OR $6 IS NOT NULL OR $7 IS NOT NULL OR $8 IS NOT NULL OR $9 IS NOT NULL) THEN
      RAISE EXCEPTION 'rejection cannot carry proof' USING ERRCODE='22023';
    END IF;
    IF $3='approved' THEN
      SELECT max(v.version) INTO current_version FROM finance.synthetic_captain_wallet_versions v
        WHERE v.person_id=req.person_id AND v.provider=req.provider;
      IF current_version IS NULL OR current_version<>req.expected_version THEN
        RAISE EXCEPTION 'wallet version changed' USING ERRCODE='23505';
      END IF;
      INSERT INTO finance.synthetic_captain_wallet_bindings(provider,wallet_ref,person_id)
        VALUES(req.provider,req.wallet_ref,req.person_id) ON CONFLICT(provider,wallet_ref) DO NOTHING;
      SELECT b.person_id INTO existing_owner FROM finance.synthetic_captain_wallet_bindings b
        WHERE b.provider=req.provider AND b.wallet_ref=req.wallet_ref;
      IF existing_owner IS DISTINCT FROM req.person_id THEN
        RAISE EXCEPTION 'wallet ownership conflict' USING ERRCODE='23505';
      END IF;
    END IF;
    INSERT INTO finance.synthetic_captain_wallet_change_decisions
      (request_id,reviewer_person_id,decision,reason,proof_id,proof_subject,proof_provider,proof_wallet,proof_expires)
      VALUES($2,reviewer,$3,$4,$5,$6,$7,$8,$9);
    IF $3='approved' THEN
      INSERT INTO finance.synthetic_captain_wallet_versions(person_id,provider,version,wallet_ref,request_id)
        VALUES(req.person_id,req.provider,current_version+1,req.wallet_ref,$2);
    END IF;
    RETURN finance.synthetic_captain_wallet_change_json($2);
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.review_merchant_synthetic_wallet_change(operator_subject uuid, request_id uuid, decision text, reason text, proof_id uuid, proof_subject uuid, proof_provider text, proof_wallet uuid, proof_expires timestamp with time zone) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE
    reviewer bigint;
    req finance.synthetic_merchant_wallet_change_requests%ROWTYPE;
    prior finance.synthetic_merchant_wallet_change_decisions%ROWTYPE;
    actor record;
    current_version bigint;
    existing_owner bigint;
    existing_merchant bigint;
BEGIN
    reviewer:=finance.synthetic_wallet_reviewer_person($1);
    IF $2 IS NULL OR $2='00000000-0000-0000-0000-000000000000'
       OR $3 IS NULL OR $3 NOT IN ('approved','rejected') OR $4 IS NULL
       OR char_length($4) NOT BETWEEN 1 AND 500 OR $4<>btrim($4) OR $4 ~ '[[:cntrl:]]' THEN
      RAISE EXCEPTION 'invalid review' USING ERRCODE='22023';
    END IF;
    SELECT r.* INTO req FROM finance.synthetic_merchant_wallet_change_requests r WHERE r.request_id=$2;
    IF NOT FOUND THEN RETURN NULL; END IF;
    IF reviewer=req.person_id THEN RAISE EXCEPTION 'self review forbidden' USING ERRCODE='42501'; END IF;
    -- Lock Person before active Merchant admission, as in the request and
    -- admission paths. Suspension cannot race a new approval.
    IF $3='approved' AND NOT EXISTS
      (SELECT FROM finance.synthetic_merchant_wallet_change_decisions d WHERE d.request_id=$2) THEN
      SELECT * INTO actor FROM finance.lock_synthetic_merchant_wallet_actor(req.subject);
      IF actor.person_id<>req.person_id OR actor.merchant_id<>req.merchant_id THEN
        RAISE EXCEPTION 'merchant ownership changed' USING ERRCODE='23505';
      END IF;
    END IF;
    PERFORM 1 FROM identity.people WHERE id=req.person_id FOR NO KEY UPDATE;
    SELECT d.* INTO prior FROM finance.synthetic_merchant_wallet_change_decisions d WHERE d.request_id=$2;
    IF FOUND THEN
      IF prior.decision<>$3 OR prior.reason<>$4 OR
         (NOT ($5 IS NULL AND $6 IS NULL AND $7 IS NULL AND $8 IS NULL AND $9 IS NULL)
          AND (prior.proof_id,prior.proof_subject,prior.proof_provider,prior.proof_wallet,prior.proof_expires)
            IS DISTINCT FROM ($5,$6,$7,$8,$9)) THEN
        RAISE EXCEPTION 'conflicting review' USING ERRCODE='23505';
      END IF;
      RETURN finance.synthetic_merchant_wallet_change_json($2);
    END IF;
    IF $3='approved' AND ($5 IS NULL OR $5='00000000-0000-0000-0000-000000000000'
       OR $6 IS DISTINCT FROM req.subject OR $7 IS DISTINCT FROM req.provider
       OR $8 IS DISTINCT FROM req.wallet_ref OR $9 IS NULL OR $9<=clock_timestamp()
       OR $9>clock_timestamp()+interval '15 minutes') THEN
      RAISE EXCEPTION 'verified unexpired wallet proof required' USING ERRCODE='22023';
    END IF;
    IF $3='rejected' AND ($5 IS NOT NULL OR $6 IS NOT NULL OR $7 IS NOT NULL OR $8 IS NOT NULL OR $9 IS NOT NULL) THEN
      RAISE EXCEPTION 'rejection cannot carry proof' USING ERRCODE='22023';
    END IF;
    IF $3='approved' THEN
      SELECT max(v.version) INTO current_version FROM finance.synthetic_merchant_wallet_versions v
        WHERE v.merchant_id=req.merchant_id AND v.person_id=req.person_id AND v.provider=req.provider;
      IF current_version IS NULL OR current_version<>req.expected_version THEN
        RAISE EXCEPTION 'wallet version changed' USING ERRCODE='23505';
      END IF;
      INSERT INTO finance.synthetic_merchant_wallet_bindings(provider,wallet_ref,person_id,merchant_id)
        VALUES(req.provider,req.wallet_ref,req.person_id,req.merchant_id) ON CONFLICT(provider,wallet_ref) DO NOTHING;
      SELECT b.person_id,b.merchant_id INTO existing_owner,existing_merchant
        FROM finance.synthetic_merchant_wallet_bindings b
        WHERE b.provider=req.provider AND b.wallet_ref=req.wallet_ref;
      IF existing_owner IS DISTINCT FROM req.person_id OR existing_merchant IS DISTINCT FROM req.merchant_id THEN
        RAISE EXCEPTION 'wallet ownership conflict' USING ERRCODE='23505';
      END IF;
    END IF;
    INSERT INTO finance.synthetic_merchant_wallet_change_decisions
      (request_id,reviewer_person_id,decision,reason,proof_id,proof_subject,proof_provider,proof_wallet,proof_expires)
      VALUES($2,reviewer,$3,$4,$5,$6,$7,$8,$9);
    IF $3='approved' THEN
      INSERT INTO finance.synthetic_merchant_wallet_versions(merchant_id,person_id,provider,version,wallet_ref,request_id)
        VALUES(req.merchant_id,req.person_id,req.provider,current_version+1,req.wallet_ref,$2);
    END IF;
    RETURN finance.synthetic_merchant_wallet_change_json($2);
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.review_payout_for_role(operator_subject uuid, request_id uuid, decision text, reason text, role_name text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE reviewer bigint; p finance.synthetic_all_payouts%ROWTYPE;
  prior finance.synthetic_payout_reviews%ROWTYPE; actor record; release_id bigint;
BEGIN
  reviewer:=finance.synthetic_payout_reviewer_person($1);
  IF $2 IS NULL OR $2='00000000-0000-0000-0000-000000000000' OR $3 IS NULL OR $3 NOT IN ('approved','rejected')
     OR $4 IS NULL OR char_length($4) NOT BETWEEN 1 AND 500 OR $4<>btrim($4) OR $4 ~ '[[:cntrl:]]' THEN
    RAISE EXCEPTION 'invalid payout review' USING ERRCODE='22023'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('finance:synthetic-payout:'||$2::text,0));
  SELECT x.* INTO p FROM finance.synthetic_all_payouts x WHERE x.request_id=$2 AND x.role=$5;
  IF NOT FOUND THEN RETURN NULL; END IF;
  IF reviewer=p.person_id THEN RAISE EXCEPTION 'self review forbidden' USING ERRCODE='42501'; END IF;
  PERFORM 1 FROM identity.people WHERE id=p.person_id FOR NO KEY UPDATE;
  SELECT r.* INTO prior FROM finance.synthetic_payout_reviews r WHERE r.request_id=$2;
  IF FOUND THEN
    IF prior.decision<>$3 OR prior.reason<>$4 THEN RAISE EXCEPTION 'conflicting payout review' USING ERRCODE='23505'; END IF;
    RETURN finance.synthetic_payout_json($2);
  END IF;
  IF $3='approved' THEN
    IF p.role='merchant' THEN
      SELECT * INTO actor FROM finance.lock_synthetic_merchant_wallet_actor(p.owner_subject);
      IF actor.person_id<>p.person_id OR actor.merchant_id<>p.merchant_id THEN
        RAISE EXCEPTION 'merchant ownership changed' USING ERRCODE='23505'; END IF;
    ELSE
      IF finance.synthetic_captain_wallet_actor(p.owner_subject,true)<>p.person_id THEN
        RAISE EXCEPTION 'captain ownership changed' USING ERRCODE='23505'; END IF;
    END IF;
  ELSE
    release_id:=finance.payout_post($2,p.role,(CASE WHEN p.role='merchant' THEN p.merchant_id ELSE p.captain_id END),p.currency,p.amount,'release');
  END IF;
  INSERT INTO finance.synthetic_payout_reviews(request_id,reviewer_person_id,decision,reason,release_entry_id)
    VALUES($2,reviewer,$3,$4,release_id);
  RETURN finance.synthetic_payout_json($2);
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.review_synthetic_payout(operator_subject uuid, request_id uuid, decision text, reason text) RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
  SELECT finance.review_payout_for_role($1,$2,$3,$4,'merchant');
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.review_synthetic_wallet_change(operator_subject uuid, request_id uuid, decision text, reason text, proof_id uuid, proof_subject uuid, proof_provider text, proof_wallet uuid, proof_expires timestamp with time zone) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE
    reviewer bigint;
    req finance.synthetic_wallet_change_requests%ROWTYPE;
    prior finance.synthetic_wallet_change_decisions%ROWTYPE;
    current_version bigint;
    existing_owner bigint;
BEGIN
    reviewer:=finance.synthetic_wallet_reviewer_person($1);
    IF $2 IS NULL OR $2='00000000-0000-0000-0000-000000000000'
       OR $3 IS NULL OR $3 NOT IN ('approved','rejected') OR $4 IS NULL
       OR char_length($4) NOT BETWEEN 1 AND 500 OR $4<>btrim($4) OR $4 ~ '[[:cntrl:]]' THEN
        RAISE EXCEPTION 'invalid review' USING ERRCODE='22023';
    END IF;
    SELECT r.* INTO req FROM finance.synthetic_wallet_change_requests r WHERE r.request_id=$2;
    IF NOT FOUND THEN RETURN NULL; END IF;
    IF reviewer=req.person_id THEN RAISE EXCEPTION 'self review forbidden' USING ERRCODE='42501'; END IF;
    PERFORM 1 FROM identity.people WHERE id=req.person_id FOR NO KEY UPDATE;
    SELECT d.* INTO prior FROM finance.synthetic_wallet_change_decisions d WHERE d.request_id=$2;
    IF FOUND THEN
        IF prior.decision<>$3 OR prior.reason<>$4 OR
           (NOT ($5 IS NULL AND $6 IS NULL AND $7 IS NULL AND $8 IS NULL AND $9 IS NULL)
            AND (prior.proof_id,prior.proof_subject,prior.proof_provider,prior.proof_wallet,prior.proof_expires)
              IS DISTINCT FROM ($5,$6,$7,$8,$9)) THEN
            RAISE EXCEPTION 'conflicting review' USING ERRCODE='23505';
        END IF;
        RETURN finance.synthetic_wallet_change_json($2);
    END IF;
    -- Synthetic proofs must have a short remaining verification window.
    IF $3='approved' AND ($5 IS NULL OR $5='00000000-0000-0000-0000-000000000000'
       OR $6 IS DISTINCT FROM req.subject OR $7 IS DISTINCT FROM req.provider
       OR $8 IS DISTINCT FROM req.wallet_ref OR $9 IS NULL OR $9<=clock_timestamp()
       OR $9>clock_timestamp()+interval '15 minutes') THEN
        RAISE EXCEPTION 'verified unexpired wallet proof required' USING ERRCODE='22023';
    END IF;
    IF $3='rejected' AND ($5 IS NOT NULL OR $6 IS NOT NULL OR $7 IS NOT NULL OR $8 IS NOT NULL OR $9 IS NOT NULL) THEN
        RAISE EXCEPTION 'rejection cannot carry proof' USING ERRCODE='22023';
    END IF;
    IF $3='approved' THEN
        -- A proof must still refer to the same linked person at approval time.
        PERFORM 1 FROM identity.identity_links l WHERE l.provider_subject=req.subject AND l.person_id=req.person_id FOR SHARE;
        IF NOT FOUND THEN RAISE EXCEPTION 'request identity changed' USING ERRCODE='23505'; END IF;
        SELECT coalesce(max(v.version),0) INTO current_version FROM finance.synthetic_customer_wallet_versions v
          WHERE v.person_id=req.person_id AND v.provider=req.provider;
        IF current_version<>req.expected_version THEN
            RAISE EXCEPTION 'wallet version changed' USING ERRCODE='23505';
        END IF;
        INSERT INTO finance.synthetic_customer_wallet_bindings(provider,wallet_ref,person_id)
          VALUES(req.provider,req.wallet_ref,req.person_id) ON CONFLICT (provider,wallet_ref) DO NOTHING;
        SELECT b.person_id INTO existing_owner FROM finance.synthetic_customer_wallet_bindings b
          WHERE b.provider=req.provider AND b.wallet_ref=req.wallet_ref;
        IF existing_owner IS DISTINCT FROM req.person_id THEN
            RAISE EXCEPTION 'wallet ownership conflict' USING ERRCODE='23505';
        END IF;
    END IF;
    INSERT INTO finance.synthetic_wallet_change_decisions
      (request_id,reviewer_person_id,decision,reason,proof_id,proof_subject,proof_provider,proof_wallet,proof_expires)
      VALUES($2,reviewer,$3,$4,$5,$6,$7,$8,$9);
    IF $3='approved' THEN
        INSERT INTO finance.synthetic_customer_wallet_versions(person_id,provider,version,wallet_ref,request_id)
          VALUES(req.person_id,req.provider,current_version+1,req.wallet_ref,$2);
    END IF;
    RETURN finance.synthetic_wallet_change_json($2);
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.set_store_commission_policy(subject uuid, target_store bigint, bps integer, expected_revision bigint, request_id uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE
  actor bigint; current_store_name text; current_bps integer; current_revision bigint;
  receipt finance.store_commission_policy_receipts%ROWTYPE; next_revision bigint;
  changed boolean; previous_bps integer;
BEGIN
  SELECT o.person_id INTO actor FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active'
    WHERE l.provider_subject=subject FOR SHARE OF l,o;
  IF NOT FOUND THEN RETURN '403'::jsonb; END IF;

  IF target_store IS NULL OR target_store NOT BETWEEN 1 AND 9007199254740991
    OR bps IS NULL OR bps NOT BETWEEN 0 AND 5000
    OR expected_revision IS NULL OR expected_revision NOT BETWEEN 0 AND 9007199254740991
    OR request_id IS NULL OR request_id='00000000-0000-0000-0000-000000000000'
  THEN RETURN '400'::jsonb; END IF;

  -- Scope and revocation are checked on every attempt, including replay.
  SELECT s.name INTO current_store_name FROM merchants.stores s
    WHERE s.id=target_store FOR NO KEY UPDATE;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  PERFORM 1 FROM finance.store_commission_publishers g
    WHERE g.person_id=actor AND g.store_id=target_store AND g.enabled FOR SHARE;
  IF NOT FOUND THEN RETURN '403'::jsonb; END IF;

  -- Serialize a request identity even if it is reused for another Store.
  PERFORM pg_advisory_xact_lock(hashtextextended('finance.store-commission:'||request_id::text,0));
  SELECT * INTO receipt FROM finance.store_commission_policy_receipts r WHERE r.request_id=$5;
  IF FOUND THEN
    IF (receipt.actor_id,receipt.store_id,receipt.expected_revision,receipt.commission_bps)
      IS DISTINCT FROM (actor,target_store,expected_revision,bps)
    THEN RETURN '409'::jsonb; END IF;
    RETURN finance.store_commission_policy_json(receipt.store_id,receipt.store_name,
      receipt.commission_bps,receipt.result_revision,true);
  END IF;

  SELECT c.commission_bps,c.revision INTO current_bps,current_revision
    FROM finance.store_commissions c WHERE c.store_id=target_store;
  IF FOUND THEN previous_bps:=current_bps; ELSE current_revision:=0; previous_bps:=NULL; END IF;
  IF current_revision<>expected_revision THEN RETURN '409'::jsonb; END IF;
  changed:=previous_bps IS DISTINCT FROM bps;
  IF changed AND current_revision=9007199254740991 THEN RETURN '409'::jsonb; END IF;
  next_revision:=current_revision+CASE WHEN changed THEN 1 ELSE 0 END;
  IF changed THEN
    INSERT INTO finance.store_commissions(store_id,commission_bps,revision,updated_at)
      VALUES(target_store,bps,next_revision,clock_timestamp())
      ON CONFLICT(store_id) DO UPDATE SET commission_bps=EXCLUDED.commission_bps,
        revision=EXCLUDED.revision,updated_at=EXCLUDED.updated_at;
  END IF;
  INSERT INTO finance.store_commission_policy_receipts
    (request_id,actor_id,store_id,store_name,expected_revision,commission_bps,previous_bps,result_revision,changed)
    VALUES(request_id,actor,target_store,current_store_name,expected_revision,bps,previous_bps,next_revision,changed);
  RETURN finance.store_commission_policy_json(target_store,current_store_name,bps,next_revision,true);
END;
$_$;
-- +goose StatementEnd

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

-- +goose StatementBegin
CREATE FUNCTION finance.settle_completed_order(subject uuid, target_store bigint, target_order bigint, commission_bps integer) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
    payment_source text;
    cash_acc bigint;
    wallet_minor bigint;
    cash_minor bigint;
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
    WHERE so.store_id = target_store
    FOR SHARE OF so, m;
    IF NOT FOUND THEN RETURN 0; END IF;

    PERFORM 1 FROM identity.identity_links l
    JOIN operators.operators op ON op.person_id = l.person_id
    WHERE l.provider_subject = subject AND op.state = 'active'
    FOR SHARE OF l, op;
    is_op := FOUND;

    IF NOT is_op THEN
        PERFORM 1 FROM merchants.store_owners so
        JOIN merchants.merchants m ON m.id = so.merchant_id AND m.state = 'active'
        JOIN identity.identity_links l ON l.person_id = m.person_id
        JOIN identity.store_access_grants g ON g.store_id = so.store_id AND g.person_id = m.person_id AND g.revoked_at IS NULL
        WHERE so.store_id = target_store AND l.provider_subject = subject
        FOR SHARE OF so, m, l, g;
        IF NOT FOUND THEN RETURN 0; END IF;
    END IF;

    idem_key := 'order_settle:' || target_order::text;
    SELECT id, settled_commission_bps INTO existing_id, existing_bps
    FROM finance.journal_entries WHERE idempotency_key = idem_key;
    IF FOUND THEN
        -- Legacy postings do not prove the exact requested rate; never infer it.
        IF existing_bps IS DISTINCT FROM commission_bps THEN RETURN -1; END IF;
        RETURN existing_id;
    END IF;

    payment_source := finance.order_payment_source(target_order);
    IF payment_source IS NULL OR ord.status <> 'completed' OR
       NOT EXISTS (SELECT FROM finance.order_commission_terms t
                   WHERE t.order_id=target_order AND t.commission_bps=settle_completed_order.commission_bps)
    THEN RETURN -1; END IF;

    fee := trunc((ord.total_minor::numeric * commission_bps::numeric) / 10000)::bigint;
    merchant_net := ord.total_minor - fee;

    IF payment_source='mixed' THEN
        SELECT s.wallet_minor,s.cash_minor INTO wallet_minor,cash_minor
          FROM finance.order_tender_splits s WHERE s.order_id=target_order;
        escrow_acc := finance.ensure_account('platform', 0, 'escrow', ord.currency);
        cash_acc := finance.ensure_account('platform', 0, 'clearing', ord.currency);
    ELSIF payment_source='cash' THEN
        escrow_acc := finance.ensure_account('platform', 0, 'clearing', ord.currency);
    ELSE
        escrow_acc := finance.ensure_account('platform', 0, 'escrow', ord.currency);
    END IF;
    merch_acc := finance.ensure_account('merchant', owner_merchant, 'available', ord.currency);
    IF fee > 0 THEN
        rev_acc := finance.ensure_account('platform', 0, 'revenue', ord.currency);
    END IF;

    PERFORM id FROM finance.accounts WHERE id = ANY(ARRAY[escrow_acc, cash_acc, merch_acc, rev_acc]) ORDER BY id FOR UPDATE;

    new_entry_id := finance.next_entry(idem_key, 'order_settle', target_order, ord.currency, ord.total_minor);
    -- The receipt and its exact input are committed with the same postings.
    UPDATE finance.journal_entries SET settled_commission_bps = commission_bps
    WHERE id = new_entry_id;
    IF payment_source='mixed' THEN
        INSERT INTO finance.postings (entry_id, account_id, amount_minor) VALUES
            (new_entry_id, escrow_acc, -wallet_minor),
            (new_entry_id, cash_acc, -cash_minor),
            (new_entry_id, merch_acc, merchant_net);
    ELSE
        INSERT INTO finance.postings (entry_id, account_id, amount_minor) VALUES
            (new_entry_id, escrow_acc, -ord.total_minor),
            (new_entry_id, merch_acc, merchant_net);
    END IF;
    IF fee > 0 THEN
        INSERT INTO finance.postings (entry_id, account_id, amount_minor) VALUES
            (new_entry_id, rev_acc, fee);
        UPDATE finance.accounts SET balance_minor = balance_minor + fee WHERE id = rev_acc;
    END IF;

    IF payment_source='mixed' THEN
        UPDATE finance.accounts SET balance_minor=balance_minor-wallet_minor WHERE id=escrow_acc;
        UPDATE finance.accounts SET balance_minor=balance_minor-cash_minor WHERE id=cash_acc;
    ELSE
        UPDATE finance.accounts SET balance_minor = balance_minor - ord.total_minor WHERE id = escrow_acc;
    END IF;
    UPDATE finance.accounts SET balance_minor = balance_minor + merchant_net WHERE id = merch_acc;

    RETURN new_entry_id;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.settle_order_by_policy(operator_subject uuid, target_order bigint) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    op_id bigint;
    target_store bigint;
    bps integer;
BEGIN
    SELECT o.id INTO op_id
    FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id
    WHERE l.provider_subject = operator_subject AND o.state = 'active'
    FOR SHARE OF o, l;
    IF NOT FOUND THEN RETURN -2; END IF;

    SELECT ord.store_id INTO target_store
    FROM commerce.orders ord
    WHERE ord.id = target_order FOR UPDATE OF ord;
    IF NOT FOUND THEN RETURN 0; END IF;

    -- A policy retry is a readback of the committed operation, not a new
    -- evaluation of the mutable preview policy. Share the order lock with
    -- the explicit settlement path before resolving the rate.
    SELECT settled_commission_bps INTO bps FROM finance.journal_entries
    WHERE idempotency_key = 'order_settle:' || target_order::text;
    IF FOUND THEN
        IF bps IS NULL THEN RETURN -1; END IF;
        RETURN finance.settle_completed_order(operator_subject, target_store, target_order, bps);
    END IF;

    SELECT t.commission_bps INTO bps
    FROM finance.order_commission_terms t WHERE t.order_id = target_order;
    IF NOT FOUND THEN RETURN -1; END IF;

    RETURN finance.settle_completed_order(operator_subject, target_store, target_order, bps);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.store_commission_policy_json(target_store bigint, store_name text, bps integer, revision bigint, can_manage boolean) RETURNS jsonb
    LANGUAGE sql IMMUTABLE
    SET search_path TO 'pg_catalog'
    AS $_$
  SELECT jsonb_build_object('storeId',$1,'storeName',$2,'commissionBps',$3,
    'revision',$4,'canManage',$5);
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.synthetic_captain_wallet_actor(subject uuid, lock_person boolean) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE target bigint; actor bigint;
BEGIN
    SELECT l.person_id INTO target FROM identity.identity_links l WHERE l.provider_subject=$1;
    IF NOT FOUND THEN RAISE EXCEPTION 'active captain required' USING ERRCODE='42501'; END IF;
    IF $2 THEN PERFORM 1 FROM identity.people WHERE id=target FOR NO KEY UPDATE; END IF;
    -- Admission changes lock Person before Captain. Store membership and
    -- availability confer no wallet authority.
    SELECT c.person_id INTO actor FROM identity.identity_links l
      JOIN fulfillment.captains c ON c.person_id=l.person_id AND c.active
      WHERE l.provider_subject=$1 AND l.person_id=target FOR SHARE OF l,c;
    IF NOT FOUND THEN RAISE EXCEPTION 'active captain required' USING ERRCODE='42501'; END IF;
    RETURN actor;
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.synthetic_captain_wallet_change_json(target uuid) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
    SELECT jsonb_build_object('requestId',r.request_id,'personId',r.person_id,
      'provider',r.provider,'walletReference',r.wallet_ref,'status',coalesce(d.decision,'pending'),
      'reason',coalesce(d.reason,''),'expectedVersion',r.expected_version,'version',v.version,'reviewedAt',d.reviewed_at)
    FROM finance.synthetic_captain_wallet_change_requests r
    LEFT JOIN finance.synthetic_captain_wallet_change_decisions d USING(request_id)
    LEFT JOIN finance.synthetic_captain_wallet_versions v USING(request_id)
    WHERE r.request_id=$1;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.synthetic_merchant_wallet_actor(subject uuid) RETURNS TABLE(merchant_id bigint, person_id bigint)
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
BEGIN
    RETURN QUERY SELECT m.id,m.person_id FROM identity.identity_links l
      JOIN merchants.merchants m ON m.person_id=l.person_id AND m.state='active'
      WHERE l.provider_subject=$1 FOR SHARE OF l,m;
    IF NOT FOUND THEN RAISE EXCEPTION 'active merchant owner required' USING ERRCODE='42501'; END IF;
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.synthetic_merchant_wallet_change_json(target uuid) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
    SELECT jsonb_build_object('requestId',r.request_id,'personId',r.person_id,'merchantId',r.merchant_id,
      'provider',r.provider,'walletReference',r.wallet_ref,'status',coalesce(d.decision,'pending'),
      'reason',coalesce(d.reason,''),'expectedVersion',r.expected_version,'version',v.version,'reviewedAt',d.reviewed_at)
    FROM finance.synthetic_merchant_wallet_change_requests r
    LEFT JOIN finance.synthetic_merchant_wallet_change_decisions d USING(request_id)
    LEFT JOIN finance.synthetic_merchant_wallet_versions v USING(request_id)
    WHERE r.request_id=$1;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.synthetic_payout_dispatch(operator_subject uuid, request_id uuid) RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
  SELECT finance.payout_dispatch_for_role($1,$2,'merchant');
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.synthetic_payout_json(target uuid) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
 SELECT jsonb_build_object('requestId',p.request_id,'personId',p.person_id,
   'provider',p.provider,'walletReference',p.wallet_ref,'bindingVersion',p.binding_version,
   'currency',p.currency,'amountMinor',p.amount,'status',p.status,'reason',coalesce(p.reason,''),
   'holdEntryId',p.hold_entry_id,'settlementEntryId',p.settlement_entry_id,'reviewedAt',p.reviewed_at)
   || CASE WHEN p.role='merchant' THEN jsonb_build_object('merchantId',p.merchant_id)
           ELSE jsonb_build_object('captainId',p.captain_id) END
 FROM finance.synthetic_all_payout_receipts p WHERE p.request_id=$1;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.synthetic_payout_post(request_id uuid, merchant_id bigint, currency text, amount bigint, phase text) RETURNS bigint
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
  SELECT finance.payout_post($1,'merchant',$2,$3,$4,$5);
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.synthetic_payout_reviewer_person(subject uuid) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE actor bigint;
BEGIN
  SELECT o.person_id INTO actor FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active'
    JOIN finance.synthetic_payout_reviewers g ON g.person_id=o.person_id AND g.enabled
    WHERE l.provider_subject=$1 FOR SHARE OF l,o,g;
  IF NOT FOUND THEN RAISE EXCEPTION 'payout authority required' USING ERRCODE='42501'; END IF;
  RETURN actor;
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.synthetic_refund_approver(subject uuid) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint;
BEGIN
  SELECT op.person_id INTO actor FROM identity.identity_links l
  JOIN operators.operators op ON op.person_id=l.person_id AND op.state='active'
  JOIN finance.synthetic_refund_approvers g ON g.person_id=op.person_id AND g.enabled
  WHERE l.provider_subject=subject FOR SHARE OF l,op,g;
  RETURN actor;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.synthetic_wallet_change_json(target uuid) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
    SELECT jsonb_build_object('requestId',r.request_id,'personId',r.person_id,'provider',r.provider,
      'walletReference',r.wallet_ref,'status',coalesce(d.decision,'pending'),'reason',coalesce(d.reason,''),
      'expectedVersion',r.expected_version,'version',v.version,'reviewedAt',d.reviewed_at)
    FROM finance.synthetic_wallet_change_requests r
    LEFT JOIN finance.synthetic_wallet_change_decisions d USING(request_id)
    LEFT JOIN finance.synthetic_customer_wallet_versions v USING(request_id)
    WHERE r.request_id=$1;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.synthetic_wallet_reviewer_person(subject uuid) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE actor bigint;
BEGIN
    SELECT o.person_id INTO actor FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active'
    JOIN finance.synthetic_wallet_reviewers g ON g.person_id=o.person_id AND g.enabled
    WHERE l.provider_subject=$1 FOR SHARE OF l,o,g;
    IF NOT FOUND THEN RAISE EXCEPTION 'finance review authority required' USING ERRCODE='42501'; END IF;
    RETURN actor;
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.track_captain_coverage_total() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; curr text; delta numeric; old_covered boolean; new_covered boolean;
BEGIN
  old_covered:=TG_OP<>'INSERT' AND OLD.owner_type='captain' AND OLD.account_kind IN ('available','earned','payout_escrow');
  new_covered:=TG_OP<>'DELETE' AND NEW.owner_type='captain' AND NEW.account_kind IN ('available','earned','payout_escrow');
  IF TG_OP='UPDATE' AND (old_covered OR new_covered) AND
     (OLD.owner_type,OLD.owner_id,OLD.account_kind,OLD.currency)
       IS DISTINCT FROM (NEW.owner_type,NEW.owner_id,NEW.account_kind,NEW.currency) THEN
    RAISE EXCEPTION 'Captain coverage account identity is immutable' USING ERRCODE='23514';
  END IF;
  IF NOT old_covered AND NOT new_covered THEN RETURN NULL; END IF;
  IF TG_OP='DELETE' AND OLD.balance_minor<>0 THEN
    RAISE EXCEPTION 'Cannot delete funded Captain coverage' USING ERRCODE='23514';
  END IF;
  IF new_covered THEN actor:=NEW.owner_id; curr:=NEW.currency; ELSE actor:=OLD.owner_id; curr:=OLD.currency; END IF;
  delta:=(CASE WHEN new_covered THEN NEW.balance_minor::numeric ELSE 0 END)
       -(CASE WHEN old_covered THEN OLD.balance_minor::numeric ELSE 0 END);
  IF delta=0 THEN RETURN NULL; END IF;
  INSERT INTO finance.captain_coverage_totals(captain_id,currency,balance_minor)
    VALUES(actor,curr,0) ON CONFLICT DO NOTHING;
  UPDATE finance.captain_coverage_totals SET balance_minor=(balance_minor::numeric+delta)::bigint
    WHERE captain_id=actor AND currency=curr AND balance_minor::numeric+delta BETWEEN 0 AND 9007199254740991;
  IF NOT FOUND THEN RAISE EXCEPTION 'Combined Captain coverage exceeds supported range' USING ERRCODE='22003'; END IF;
  RETURN NULL;
END;
$$;
-- +goose StatementEnd
