-- +goose Up
CREATE TABLE finance.order_beneficiaries (
 order_id bigint PRIMARY KEY REFERENCES commerce.orders(id),
 merchant_id bigint NOT NULL REFERENCES merchants.merchants(id)
);

-- +goose StatementBegin
DO $$
BEGIN
 IF EXISTS(
  SELECT FROM commerce.orders o JOIN finance.journal_entries e ON e.idempotency_key='order_settle:'||o.id::text
  WHERE (SELECT count(DISTINCT a.owner_id) FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
   WHERE p.entry_id=e.id AND a.owner_type='merchant' AND a.account_kind='available' AND a.currency=o.currency)<>1
 ) OR EXISTS(
  SELECT FROM commerce.orders o LEFT JOIN merchants.store_owners so ON so.store_id=o.store_id
  WHERE so.merchant_id IS NULL
 ) THEN RAISE EXCEPTION 'Order beneficiary requires review' USING ERRCODE='23514'; END IF;
END;
$$;
-- +goose StatementEnd

INSERT INTO finance.order_beneficiaries(order_id,merchant_id)
 SELECT o.id,coalesce((
  SELECT min(a.owner_id) FROM finance.journal_entries e
  JOIN finance.postings p ON p.entry_id=e.id JOIN finance.accounts a ON a.id=p.account_id
  WHERE e.idempotency_key='order_settle:'||o.id::text AND a.owner_type='merchant'
    AND a.account_kind='available' AND a.currency=o.currency
  HAVING count(DISTINCT a.owner_id)=1
 ),(SELECT so.merchant_id FROM merchants.store_owners so WHERE so.store_id=o.store_id))
 FROM commerce.orders o;

-- +goose StatementBegin
CREATE FUNCTION finance.capture_order_beneficiary() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE merchant bigint;
BEGIN
 SELECT merchant_id INTO merchant FROM merchants.store_owners WHERE store_id=NEW.store_id FOR SHARE;
 IF merchant IS NULL THEN RAISE EXCEPTION 'Store beneficiary unavailable' USING ERRCODE='23514'; END IF;
 INSERT INTO finance.order_beneficiaries(order_id,merchant_id) VALUES(NEW.id,merchant);
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.capture_order_beneficiary() FROM PUBLIC;


CREATE TABLE finance.store_ownership_generations (
 store_id bigint PRIMARY KEY REFERENCES merchants.stores(id),
 generation bigint NOT NULL CHECK(generation>0)
);

CREATE TABLE finance.agreement_owner_consents (
 version_id uuid NOT NULL REFERENCES finance.store_agreement_versions(id),
 person_id bigint NOT NULL REFERENCES identity.people(id),
 generation bigint NOT NULL CHECK(generation>=0),
 evidence_ref uuid NOT NULL UNIQUE DEFAULT gen_random_uuid(),
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(version_id,person_id,generation)
);

INSERT INTO finance.agreement_owner_consents(version_id,person_id,generation,evidence_ref,recorded_at)
 SELECT version_id,person_id,0,evidence_ref,recorded_at FROM finance.agreement_consents;

CREATE TABLE finance.delivery_funding_consent_generations (
 version_id uuid PRIMARY KEY REFERENCES finance.delivery_funding_consents(version_id),
 generation bigint NOT NULL CHECK(generation>=0)
);

INSERT INTO finance.delivery_funding_consent_generations SELECT version_id,0 FROM finance.delivery_funding_consents;

-- +goose StatementBegin
CREATE FUNCTION finance.store_ownership_generation(target_store bigint) RETURNS bigint
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT coalesce((SELECT generation FROM finance.store_ownership_generations WHERE store_id=target_store),0);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.store_ownership_generation(target_store bigint) FROM PUBLIC;


-- +goose StatementBegin
CREATE FUNCTION finance.advance_store_ownership_generation(target_store bigint) RETURNS void
 LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 INSERT INTO finance.store_ownership_generations(store_id,generation) VALUES(target_store,1)
 ON CONFLICT(store_id) DO UPDATE SET generation=finance.store_ownership_generations.generation+1;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.advance_store_ownership_generation(target_store bigint) FROM PUBLIC;


-- +goose StatementBegin
CREATE FUNCTION finance.transfer_owner_consent_allowed(target_store bigint, target_person bigint) RETURNS boolean
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT NOT EXISTS(
  SELECT FROM finance.agreement_activations a JOIN finance.agreement_reviews r ON r.version_id=a.version_id
  WHERE a.store_id=target_store AND upper(a.effective)>clock_timestamp() AND r.reviewer_person_id=target_person
 );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.transfer_owner_consent_allowed(target_store bigint, target_person bigint) FROM PUBLIC;


-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.checkout_agreement_at(target_store bigint, curr text, at_time timestamp with time zone) RETURNS TABLE(version_id uuid,payment_mode text,scheduled boolean)
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT v.id,CASE WHEN v.id IS NOT NULL AND (finance.store_ownership_generation(target_store)=0 OR EXISTS(
   SELECT FROM finance.agreement_owner_consents c
   JOIN merchants.store_owners so ON so.store_id=target_store
   JOIN merchants.merchants m ON m.id=so.merchant_id AND m.person_id=c.person_id
   WHERE c.version_id=v.id AND c.generation=finance.store_ownership_generation(target_store)
  )) THEN v.payment_mode WHEN NOT s.scheduled THEN 'wallet'::text ELSE NULL END,s.scheduled
 FROM (SELECT EXISTS(SELECT FROM finance.agreement_activations a WHERE a.store_id=target_store AND a.currency=curr) AS scheduled) s
 LEFT JOIN finance.agreement_activations a ON a.store_id=target_store AND a.currency=curr AND a.effective @> at_time
 LEFT JOIN finance.store_agreement_versions v ON v.id=a.version_id;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.checkout_agreement_at(target_store bigint, curr text, at_time timestamp with time zone) FROM PUBLIC;


-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.consent_merchant_agreement_version(subject uuid,target_store bigint,target_version uuid) RETURNS uuid
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; expiry timestamptz; receipt uuid; gen bigint;
BEGIN
 SELECT m.person_id,upper(v.effective) INTO actor,expiry
 FROM finance.store_agreement_versions v JOIN merchants.store_owners o ON o.store_id=v.store_id
 JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 JOIN identity.identity_links l ON l.person_id=m.person_id AND l.provider_subject=subject
 JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=v.store_id AND g.revoked_at IS NULL
 WHERE v.id=target_version AND v.store_id=target_store AND v.scope='synthetic_preview'
 FOR UPDATE OF v FOR SHARE OF o,m,l,g;
 IF NOT FOUND THEN RETURN NULL; END IF;
 gen:=finance.store_ownership_generation(target_store);
 SELECT evidence_ref INTO receipt FROM finance.agreement_owner_consents
 WHERE version_id=target_version AND person_id=actor AND generation=gen;
 IF FOUND THEN RETURN receipt; END IF;
 IF expiry<=clock_timestamp() OR EXISTS(SELECT FROM finance.agreement_reviews
  WHERE version_id=target_version AND reviewer_person_id=actor) THEN
  RETURN '00000000-0000-0000-0000-000000000000'::uuid;
 END IF;
 INSERT INTO finance.agreement_consents(version_id,person_id,evidence_ref)
 VALUES(target_version,actor,gen_random_uuid()) ON CONFLICT(version_id) DO NOTHING;
 INSERT INTO finance.agreement_owner_consents(version_id,person_id,generation)
 VALUES(target_version,actor,gen) RETURNING evidence_ref INTO receipt;
 RETURN receipt;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.consent_merchant_agreement_version(subject uuid,target_store bigint,target_version uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.consent_merchant_agreement_version(subject uuid,target_store bigint,target_version uuid) TO scope_runtime;



-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.list_merchant_agreement_versions(subject uuid,target_store bigint) RETURNS jsonb
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT coalesce(jsonb_agg(jsonb_build_object(
  'versionId',v.id,'storeId',v.store_id,'currency',v.currency,'commissionBps',v.commission_bps,
  'commissionBasis',v.commission_basis,'collector',v.collector,'paymentMode',v.payment_mode,'rounding',v.rounding,
  'effectiveFrom',lower(v.effective),'effectiveUntil',upper(v.effective),'scope',v.scope,
  'consented',c.version_id IS NOT NULL,'reviewed',r.version_id IS NOT NULL,'scheduled',a.version_id IS NOT NULL
 ) ORDER BY lower(v.effective),v.id),'[]'::jsonb)
 FROM finance.store_agreement_versions v
 JOIN merchants.store_owners o ON o.store_id=v.store_id
 JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 JOIN identity.identity_links l ON l.person_id=m.person_id AND l.provider_subject=subject
 JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=v.store_id AND g.revoked_at IS NULL
 LEFT JOIN finance.agreement_owner_consents c ON c.version_id=v.id AND c.person_id=m.person_id
  AND c.generation=finance.store_ownership_generation(target_store)
 LEFT JOIN finance.agreement_reviews r ON r.version_id=v.id
 LEFT JOIN finance.agreement_activations a ON a.version_id=v.id
 WHERE v.store_id=target_store AND v.scope='synthetic_preview';
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.list_merchant_agreement_versions(subject uuid,target_store bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.list_merchant_agreement_versions(subject uuid,target_store bigint) TO scope_runtime;



-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.order_settlement_postings_evidence(target_order bigint) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 WITH basis AS (
   SELECT o.id,o.currency,eco.total_minor,e.id AS entry_id,e.settled_commission_bps AS bps,
     t.wallet_minor AS wallet_minor,
     t.cash_minor AS cash_minor
   FROM commerce.orders o JOIN commerce.effective_order_economics eco ON eco.order_id=o.id JOIN finance.journal_entries e ON e.idempotency_key='order_settle:'||o.id::text
     AND e.reference_type='order_settle' AND e.reference_id=o.id AND e.currency=o.currency AND e.amount_minor=eco.total_minor
   JOIN finance.order_commission_terms terms ON terms.order_id=o.id AND terms.commission_bps=e.settled_commission_bps
   LEFT JOIN LATERAL finance.effective_order_tender(o.id) t ON true
   WHERE o.id=target_order
     AND e.settled_commission_bps BETWEEN 0 AND 5000

 ), expected AS (
   SELECT *,trunc(total_minor::numeric*bps/10000)::bigint AS fee FROM basis
   WHERE wallet_minor::numeric+cash_minor=total_minor AND wallet_minor>=0 AND cash_minor>=0
 )
 SELECT EXISTS (
   SELECT FROM expected e WHERE
     (SELECT count(*) FROM finance.postings WHERE entry_id=e.entry_id)=
       1+CASE WHEN e.wallet_minor>0 THEN 1 ELSE 0 END
        +CASE WHEN e.fee>0 THEN 1 ELSE 0 END+CASE WHEN e.cash_minor>0 THEN 1 ELSE 0 END
     AND (e.wallet_minor=0 OR EXISTS (SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
       WHERE p.entry_id=e.entry_id AND p.amount_minor=-e.wallet_minor AND a.owner_type='platform'
       AND a.owner_id=0 AND a.account_kind='escrow' AND a.currency=e.currency))
     AND (e.cash_minor=0 OR EXISTS (SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
       WHERE p.entry_id=e.entry_id AND p.amount_minor=-e.cash_minor AND a.owner_type='platform'
       AND a.owner_id=0 AND a.account_kind='clearing' AND a.currency=e.currency))
     AND EXISTS (SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
       WHERE p.entry_id=e.entry_id AND p.amount_minor=e.total_minor-e.fee AND a.owner_type='merchant'
       AND a.account_kind='available' AND a.currency=e.currency
       AND a.owner_id=(SELECT merchant_id FROM finance.order_beneficiaries WHERE order_id=e.id))
     AND (e.fee=0 OR EXISTS (SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
       WHERE p.entry_id=e.entry_id AND p.amount_minor=e.fee AND a.owner_type='platform'
       AND a.owner_id=0 AND a.account_kind='revenue' AND a.currency=e.currency))
 );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.order_settlement_postings_evidence(target_order bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.settle_completed_order(subject uuid, target_store bigint, target_order bigint, commission_bps integer) RETURNS bigint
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
    effective_total bigint;
BEGIN
    IF commission_bps IS NULL OR commission_bps < 0 OR commission_bps > 5000 THEN
        RETURN -3;
    END IF;

    SELECT o.* INTO ord
    FROM commerce.orders o
    WHERE o.id = target_order AND o.store_id = target_store
    FOR UPDATE OF o;
    IF NOT FOUND THEN RETURN 0; END IF;

    SELECT b.merchant_id INTO owner_merchant
    FROM finance.order_beneficiaries b JOIN merchants.merchants m ON m.id=b.merchant_id
    WHERE b.order_id=target_order FOR SHARE OF m;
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

    SELECT total_minor INTO effective_total FROM commerce.effective_order_economics WHERE order_id=target_order;
    fee := trunc((effective_total::numeric * commission_bps::numeric) / 10000)::bigint;
    merchant_net := effective_total - fee;

    IF payment_source='mixed' THEN
        SELECT s.wallet_minor,s.cash_minor INTO wallet_minor,cash_minor
          FROM finance.effective_order_tender(target_order) s;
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

    new_entry_id := finance.next_entry(idem_key, 'order_settle', target_order, ord.currency, effective_total);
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
            (new_entry_id, escrow_acc, -effective_total),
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
        UPDATE finance.accounts SET balance_minor = balance_minor - effective_total WHERE id = escrow_acc;
    END IF;
    UPDATE finance.accounts SET balance_minor = balance_minor + merchant_net WHERE id = merch_acc;

    RETURN new_entry_id;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.settle_completed_order(subject uuid, target_store bigint, target_order bigint, commission_bps integer) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.unadjusted_inspected_wallet_refund_candidate(target_order bigint, target_item bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    SET "TimeZone" TO 'UTC'
    AS $$
DECLARE
  o commerce.refund_order_facts%ROWTYPE; i commerce.refund_line_facts%ROWTYPE; r commerce.refund_inspection_facts%ROWTYPE;
  coupon promotions.order_redemptions%ROWTYPE; has_coupon boolean;
  h finance.journal_entries%ROWTYPE; s finance.journal_entries%ROWTYPE;
  t finance.order_commission_terms%ROWTYPE; return_snapshot jsonb; ver text; posting_snapshot jsonb;
  customer_acc bigint; merchant_acc bigint; revenue_acc bigint; escrow_acc bigint;
  merchant_id bigint; merchant_person bigint; fee bigint; net bigint; n bigint;
BEGIN
  IF EXISTS(SELECT FROM commerce.order_item_removal_proposals p
    JOIN commerce.order_item_removal_decisions d ON d.proposal_id=p.id AND d.accepted
    WHERE p.order_id=target_order) THEN RETURN '409'::jsonb; END IF;
  SELECT * INTO o FROM commerce.refund_order_facts WHERE id=target_order;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  SELECT * INTO i FROM commerce.refund_line_facts WHERE order_id=target_order AND item_id=target_item;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  SELECT * INTO r FROM commerce.refund_inspection_facts WHERE order_id=target_order AND item_id=target_item;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  SELECT * INTO coupon FROM promotions.order_redemptions WHERE order_id=target_order;
  has_coupon:=FOUND;
  IF o.status<>'completed' OR o.total_minor<=0 OR r.condition IS DISTINCT FROM 'apparently_intact'
    OR r.inspected_at IS NULL OR r.quantity<>i.quantity
    OR (NOT has_coupon AND i.line_total_minor<>o.total_minor)
    OR EXISTS (SELECT FROM commerce.refund_line_facts WHERE order_id=target_order
      AND (unit_price_minor::numeric*quantity<>line_total_minor OR (item_id<>target_item AND line_total_minor<>0)))
    OR finance.order_payment_source(target_order) IS DISTINCT FROM 'wallet'
  THEN RETURN '409'::jsonb; END IF;
  -- A full return of one line requires no allocation across items. Refund
  -- only the original net payment. Coupon eligibility today is irrelevant.
  IF has_coupon AND (
    (SELECT count(*) FROM commerce.refund_line_facts WHERE order_id=target_order)<>1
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
      AND a.owner_id=(SELECT b.merchant_id FROM finance.order_beneficiaries b WHERE b.order_id=o.id);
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
REVOKE ALL ON FUNCTION finance.unadjusted_inspected_wallet_refund_candidate(target_order bigint, target_item bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.adjusted_wallet_refund_candidate(target_order bigint,target_item bigint,partial boolean) RETURNS jsonb
 LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' SET "TimeZone" TO 'UTC' AS $$
DECLARE
 o commerce.orders%ROWTYPE; i commerce.order_items%ROWTYPE; r commerce.refund_inspection_facts%ROWTYPE;
 e record; t finance.order_commission_terms%ROWTYPE; h finance.journal_entries%ROWTYPE; s finance.journal_entries%ROWTYPE;
 coupon promotions.order_redemptions%ROWTYPE; has_coupon boolean; promo jsonb; return_snapshot jsonb; postings jsonb;
 lines jsonb; line_count bigint; gross numeric; offset_minor numeric; exact_lines boolean;
 customer_acc bigint; merchant_acc bigint; revenue_acc bigint; escrow_acc bigint;
 merchant_key bigint; merchant_person bigint; original_fee bigint; fee bigint; net bigint; amount bigint; line_net bigint;
 version text;
BEGIN
 SELECT * INTO o FROM commerce.orders WHERE id=target_order;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO i FROM commerce.effective_order_items WHERE order_id=target_order AND item_id=target_item;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO r FROM commerce.refund_inspection_facts WHERE order_id=target_order AND item_id=target_item;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO e FROM commerce.effective_order_economics WHERE order_id=target_order;
 IF o.status<>'completed' OR e.total_minor IS NULL OR e.total_minor<=0
  OR r.condition IS DISTINCT FROM 'apparently_intact' OR r.inspected_at IS NULL
  OR r.quantity<1 OR r.quantity>i.quantity OR (NOT partial AND r.quantity<>i.quantity)
  OR EXISTS(SELECT FROM commerce.order_measured_quantities WHERE order_id=target_order)
  OR NOT finance.order_item_hold_evidence(target_order)
  OR NOT finance.order_item_adjustment_evidence(target_order)
  OR NOT promotions.order_item_adjustment_evidence(target_order)
  OR finance.order_payment_source(target_order) IS DISTINCT FROM 'wallet'
  OR NOT finance.has_verified_order_payment(target_order)
 THEN RETURN '409'::jsonb; END IF;

 SELECT count(*),coalesce(sum(line_total_minor::numeric),0),
  coalesce(sum(line_total_minor::numeric) FILTER(WHERE item_id<target_item),0),
  jsonb_agg(jsonb_build_array(item_id,unit_price_minor,quantity,line_total_minor) ORDER BY item_id),
  bool_and(unit_price_minor::numeric*quantity=line_total_minor)
 INTO line_count,gross,offset_minor,lines,exact_lines
 FROM commerce.effective_order_items WHERE order_id=target_order;
 IF exact_lines IS DISTINCT FROM true OR line_count<1 OR gross<=0 OR gross<>e.subtotal_minor
  OR gross-e.discount_minor<>e.total_minor OR i.line_total_minor<=0
  OR (NOT partial AND EXISTS(SELECT FROM commerce.effective_order_items
     WHERE order_id=target_order AND item_id<>target_item AND line_total_minor<>0))
 THEN RETURN '409'::jsonb; END IF;

 SELECT * INTO coupon FROM promotions.order_redemptions WHERE order_id=target_order;
 has_coupon:=FOUND;
 IF has_coupon THEN
  -- Validate the original captured terms and the effective adjustment independently.
  IF finance.return_captured_coupon_snapshot(target_order) IS NULL
   OR coupon.funding_source<>'merchant' OR coupon.released_at IS NOT NULL
  THEN RETURN '409'::jsonb; END IF;
  promo:=promotions.order_item_removal_economics(target_order,gross::bigint);
  IF promo IS NULL OR (promo->>'discountMinor')::bigint IS DISTINCT FROM e.discount_minor
  THEN RETURN '409'::jsonb; END IF;
 ELSIF e.discount_minor<>0 THEN RETURN '409'::jsonb;
 END IF;

 return_snapshot:=finance.return_evidence_snapshot(target_order,target_item);
 IF return_snapshot IS NULL OR NOT EXISTS(SELECT FROM finance.return_evidence_attestations a
   WHERE a.order_id=target_order AND a.item_id=target_item
    AND a.evidence_version=finance.return_evidence_version(return_snapshot) AND a.snapshot=return_snapshot)
 THEN RETURN '409'::jsonb; END IF;
 SELECT * INTO t FROM finance.order_commission_terms WHERE order_id=target_order;
 IF NOT FOUND OR t.source<>'preview_agreement' OR NOT EXISTS(
  SELECT FROM finance.store_agreement_versions v JOIN finance.agreement_activations a ON a.version_id=v.id
  WHERE v.id=t.agreement_version_id AND v.scope='synthetic_preview' AND v.store_id=o.store_id
   AND v.currency=o.currency AND v.commission_bps=t.commission_bps AND v.payment_mode='wallet'
   AND v.collector='platform' AND v.rounding='truncate_minor' AND v.commission_basis='order_total'
   AND a.effective @> t.captured_at)
 THEN RETURN '409'::jsonb; END IF;
 SELECT * INTO h FROM finance.journal_entries WHERE idempotency_key='order_hold:'||target_order::text;
 IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
 SELECT * INTO s FROM finance.journal_entries WHERE idempotency_key='order_settle:'||target_order::text;
 IF NOT FOUND OR s.amount_minor<>e.total_minor OR s.settled_commission_bps IS DISTINCT FROM t.commission_bps
  OR NOT finance.order_settlement_postings_evidence(target_order)
  OR EXISTS(SELECT FROM finance.journal_entries WHERE idempotency_key='order_release:'||target_order::text)
 THEN RETURN '409'::jsonb; END IF;

 SELECT id INTO customer_acc FROM finance.accounts WHERE owner_type='customer'
  AND owner_id=o.customer_person_id AND account_kind='available' AND currency=o.currency;
 SELECT id INTO escrow_acc FROM finance.accounts WHERE owner_type='platform'
  AND owner_id=0 AND account_kind='escrow' AND currency=o.currency;
 original_fee:=trunc(e.total_minor::numeric*t.commission_bps::numeric/10000)::bigint;
 SELECT a.id,a.owner_id INTO merchant_acc,merchant_key FROM finance.postings p
  JOIN finance.accounts a ON a.id=p.account_id
  WHERE p.entry_id=s.id AND p.amount_minor=e.total_minor-original_fee
   AND a.owner_type='merchant' AND a.account_kind='available' AND a.currency=o.currency;
 SELECT person_id INTO merchant_person FROM merchants.merchants WHERE id=merchant_key;
 IF original_fee>0 THEN
  SELECT id INTO revenue_acc FROM finance.accounts WHERE owner_type='platform'
   AND owner_id=0 AND account_kind='revenue' AND currency=o.currency;
 END IF;
 IF customer_acc IS NULL OR escrow_acc IS NULL OR merchant_acc IS NULL OR merchant_person IS NULL
  OR (original_fee>0 AND revenue_acc IS NULL)
  OR NOT EXISTS(SELECT FROM finance.order_beneficiaries b WHERE b.order_id=o.id AND b.merchant_id=merchant_key)
 THEN RETURN '409'::jsonb; END IF;

 -- Allocate net payment and settled commission over the effective lines using
 -- the same cumulative boundaries as the unadjusted partial-return policy.
 line_net:=(div(e.total_minor::numeric*(offset_minor+i.line_total_minor),gross)
            -div(e.total_minor::numeric*offset_minor,gross))::bigint;
 offset_minor:=div(e.total_minor::numeric*offset_minor,gross);
 IF partial THEN
  amount:=div(line_net::numeric*r.quantity,i.quantity)::bigint;
 ELSE
  amount:=e.total_minor; offset_minor:=0;
 END IF;
 fee:=(div(original_fee::numeric*(offset_minor+amount),e.total_minor::numeric)
       -div(original_fee::numeric*offset_minor,e.total_minor::numeric))::bigint;
 net:=amount-fee;
 IF amount<=0 OR net<0 OR fee<0 OR fee>amount
  OR (SELECT balance_minor::numeric+amount FROM finance.accounts WHERE id=customer_acc)>9007199254740991
  OR (SELECT balance_minor FROM finance.accounts WHERE id=merchant_acc)<net
  OR (fee>0 AND (SELECT balance_minor FROM finance.accounts WHERE id=revenue_acc)<fee)
 THEN RETURN '409'::jsonb; END IF;
 SELECT jsonb_agg(jsonb_build_array(p.entry_id,p.account_id,p.amount_minor,a.owner_type,a.owner_id,a.account_kind,a.currency)
  ORDER BY p.entry_id,p.account_id) INTO postings
 FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
 WHERE p.entry_id IN(h.id,s.id) OR p.entry_id IN (
  SELECT a.release_entry_id FROM finance.order_item_adjustments a WHERE a.order_id=target_order);
 version:=finance.return_evidence_version(jsonb_build_object('return',return_snapshot,'terms',to_jsonb(t),
  'hold',to_jsonb(h),'settlement',to_jsonb(s),'postings',postings,'lines',lines,
  'economics',to_jsonb(e),'merchantId',merchant_key,'merchantPerson',merchant_person,
  'customerPerson',o.customer_person_id)
  || CASE WHEN has_coupon THEN jsonb_build_object('coupon',to_jsonb(coupon)) ELSE '{}'::jsonb END);
 RETURN jsonb_build_object('status','eligible','orderId',o.id,'itemId',i.item_id,'currency',o.currency,
  'soldQuantity',i.quantity,'returnedQuantity',r.quantity,'amountMinor',amount,'walletMinor',amount,
  'cashMinor',0,'merchantMinor',net,'platformMinor',fee,'holdEntryId',h.id,'settlementEntryId',s.id,
  'evidenceVersion',version,'customerAccount',customer_acc,'merchantAccount',merchant_acc,
  'revenueAccount',revenue_acc,'merchantNet',net,'fee',fee,
  'customerPerson',o.customer_person_id,'merchantPerson',merchant_person);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.adjusted_wallet_refund_candidate(target_order bigint,target_item bigint,partial boolean) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.refund_inspected_wallet_order(subject uuid, target_order bigint, target_item bigint, request_key uuid, expected_version text, reason text) RETURNS jsonb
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
  PERFORM 1 FROM commerce.refund_order_facts WHERE id=target_order FOR UPDATE;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  -- Order cancellation releases a coupon under the same order lock. Keep
  -- its captured evidence stable through the financial posting as well.
  PERFORM 1 FROM promotions.order_redemptions WHERE order_id=target_order FOR SHARE;
  SELECT * INTO previous FROM finance.inspected_wallet_refunds WHERE request_id=request_key OR order_id=target_order LIMIT 1;
  IF FOUND THEN
    IF previous.reason='full_return_verified' AND previous.order_id=target_order AND previous.item_id=target_item AND previous.request_id=request_key
      AND previous.evidence_version=expected_version AND previous.reason=reason AND previous.approved_by=actor
    THEN RETURN finance.inspected_wallet_refund_json(target_order,target_item); END IF;
    RETURN '409'::jsonb;
  END IF;
  -- Settlement credits the Store owner. Serialize any ownership or Person
  -- changes with the new posting, using the same mapping as settlement.
  PERFORM 1 FROM finance.order_beneficiaries b
    JOIN merchants.merchants m ON m.id=b.merchant_id
    WHERE b.order_id=target_order FOR SHARE OF m;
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
REVOKE ALL ON FUNCTION finance.refund_inspected_wallet_order(subject uuid, target_order bigint, target_item bigint, request_key uuid, expected_version text, reason text) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.refund_partial_inspected_wallet_order(subject uuid, target_order bigint, target_item bigint, request_key uuid, expected_version text, reason text) RETURNS jsonb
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
    OR reason IS DISTINCT FROM 'partial_return_verified' THEN RETURN '400'::jsonb; END IF;
  -- Global request identity fences reuse across orders, including concurrent requests.
  PERFORM pg_advisory_xact_lock(hashtextextended('finance:inspected-refund:'||request_key::text,0));
  PERFORM 1 FROM commerce.refund_order_facts WHERE id=target_order FOR UPDATE;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  IF EXISTS (SELECT FROM finance.inspected_wallet_refunds r WHERE (r.request_id=request_key OR r.order_id=target_order) AND r.reason='full_return_verified')
  THEN RETURN '409'::jsonb; END IF;
  SELECT * INTO previous FROM finance.inspected_wallet_refunds WHERE request_id=request_key OR (order_id=target_order AND item_id=target_item) LIMIT 1;
  IF FOUND THEN
    IF previous.reason='partial_return_verified' AND previous.order_id=target_order AND previous.item_id=target_item AND previous.request_id=request_key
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
    CASE WHEN (SELECT count(*) FROM commerce.refund_line_facts WHERE order_id=target_order)>1
      THEN ':'||target_item::text ELSE '' END,'order_refund',target_order,curr,amount);
  INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(entry,cust,amount);
  IF net>0 THEN INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(entry,merch,-net); END IF;
  IF fee>0 THEN INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(entry,rev,-fee); END IF;
  UPDATE finance.accounts SET balance_minor=balance_minor+amount WHERE id=cust;
  UPDATE finance.accounts SET balance_minor=balance_minor-net WHERE id=merch;
  IF fee>0 THEN UPDATE finance.accounts SET balance_minor=balance_minor-fee WHERE id=rev; END IF;
  INSERT INTO finance.inspected_wallet_refunds(order_id,item_id,request_id,evidence_version,reason,approved_by,
    hold_entry_id,settlement_entry_id,refund_entry_id,currency,sold_quantity,returned_quantity,amount_minor,merchant_minor,platform_minor)
    VALUES(target_order,target_item,request_key,expected_version,reason,actor,(candidate->>'holdEntryId')::bigint,
      (candidate->>'settlementEntryId')::bigint,entry,curr,(candidate->>'soldQuantity')::integer,
      (candidate->>'returnedQuantity')::integer,amount,net,fee);
  RETURN finance.partial_inspected_wallet_refund_json(target_order,target_item);
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.refund_partial_inspected_wallet_order(subject uuid, target_order bigint, target_item bigint, request_key uuid, expected_version text, reason text) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.consent_delivery_funding(subject uuid,target_store bigint,version uuid) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; v finance.delivery_funding_versions%ROWTYPE; c finance.delivery_funding_consents%ROWTYPE;
 current_id uuid;
BEGIN
 actor:=finance.delivery_funding_owner(subject,target_store);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO v FROM finance.delivery_funding_versions WHERE id=version AND store_id=target_store;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 PERFORM finance.lock_delivery_funding(target_store,v.currency);
 SELECT * INTO c FROM finance.delivery_funding_consents WHERE version_id=version;
 IF FOUND THEN
  IF c.person_id<>actor OR NOT EXISTS(
   SELECT FROM finance.delivery_funding_consent_generations g
   WHERE g.version_id=version AND g.generation=finance.store_ownership_generation(target_store)
  ) THEN RETURN '409'::jsonb; END IF;
  RETURN jsonb_build_object('evidenceRef',c.evidence_ref);
 END IF;
 SELECT a.version_id INTO current_id FROM finance.delivery_funding_activations a
 JOIN finance.delivery_funding_versions x ON x.id=a.version_id
 WHERE x.store_id=target_store AND x.currency=v.currency ORDER BY a.id DESC LIMIT 1;
 IF current_id IS DISTINCT FROM v.previous_version THEN RETURN '409'::jsonb; END IF;
 INSERT INTO finance.delivery_funding_consents(version_id,person_id) VALUES(version,actor) RETURNING * INTO c;
 INSERT INTO finance.delivery_funding_consent_generations(version_id,generation)
 VALUES(version,finance.store_ownership_generation(target_store));
 RETURN jsonb_build_object('evidenceRef',c.evidence_ref);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.consent_delivery_funding(subject uuid,target_store bigint,version uuid) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.activate_delivery_funding(subject uuid,version uuid,request_key uuid) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; v finance.delivery_funding_versions%ROWTYPE; c finance.delivery_funding_consents%ROWTYPE;
 a finance.delivery_funding_activations%ROWTYPE; current_id uuid;
BEGIN
 actor:=finance.delivery_funding_operator(subject);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid THEN RETURN '400'::jsonb; END IF;
 SELECT * INTO v FROM finance.delivery_funding_versions WHERE id=version;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 PERFORM 1 FROM merchants.store_owners WHERE store_id=v.store_id FOR SHARE;
 IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('bthwani.delivery-funding.activation:'||request_key::text,0));
 PERFORM finance.lock_delivery_funding(v.store_id,v.currency);
 SELECT * INTO a FROM finance.delivery_funding_activations WHERE request_id=request_key;
 IF FOUND THEN
  IF (a.version_id,a.person_id) IS DISTINCT FROM (version,actor) THEN RETURN '409'::jsonb; END IF;
  RETURN jsonb_build_object('evidenceRef',a.evidence_ref);
 END IF;
 SELECT * INTO c FROM finance.delivery_funding_consents WHERE version_id=version;
 IF NOT FOUND OR actor=c.person_id OR NOT EXISTS(
  SELECT FROM finance.delivery_funding_consent_generations g
  WHERE g.version_id=version AND g.generation=finance.store_ownership_generation(v.store_id)
 ) THEN RETURN '409'::jsonb; END IF;
 -- Consent must still belong to the current authorized Store owner at activation.
 PERFORM 1 FROM merchants.store_owners o JOIN merchants.merchants m
 ON m.id=o.merchant_id AND m.state='active' AND m.person_id=c.person_id
 JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
 WHERE o.store_id=v.store_id FOR SHARE OF o,m,g;
 IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
 SELECT x.version_id INTO current_id FROM finance.delivery_funding_activations x
 JOIN finance.delivery_funding_versions y ON y.id=x.version_id
 WHERE y.store_id=v.store_id AND y.currency=v.currency ORDER BY x.id DESC LIMIT 1;
 IF current_id IS DISTINCT FROM v.previous_version THEN RETURN '409'::jsonb; END IF;
 INSERT INTO finance.delivery_funding_activations(version_id,request_id,person_id)
 VALUES(version,request_key,actor) RETURNING * INTO a;
 RETURN jsonb_build_object('evidenceRef',a.evidence_ref);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.activate_delivery_funding(subject uuid,version uuid,request_key uuid) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.checkout_delivery_funding(target_store bigint,curr text) RETURNS jsonb
 LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE result jsonb;
BEGIN
 IF target_store IS NULL OR target_store<1 OR curr IS NULL OR curr !~ '^[A-Z]{3}$' THEN RETURN NULL; END IF;
 PERFORM 1 FROM merchants.store_owners WHERE store_id=target_store FOR SHARE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 PERFORM finance.lock_delivery_funding(target_store,curr);
 SELECT jsonb_build_object('versionId',v.id,'storeId',v.store_id,'currency',v.currency,
  'sponsor',v.sponsor,'scope',v.scope)
 INTO result FROM finance.delivery_funding_activations a
 JOIN finance.delivery_funding_versions v ON v.id=a.version_id
 JOIN finance.delivery_funding_consents c ON c.version_id=v.id
 JOIN finance.delivery_funding_consent_generations g ON g.version_id=v.id
 JOIN merchants.store_owners so ON so.store_id=v.store_id
 JOIN merchants.merchants m ON m.id=so.merchant_id AND m.person_id=c.person_id
 WHERE v.store_id=target_store AND v.currency=curr
 AND g.generation=finance.store_ownership_generation(target_store) ORDER BY a.id DESC LIMIT 1;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.checkout_delivery_funding(target_store bigint,curr text) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.guard_transferred_agreement_review() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE sid bigint; owner_person bigint;
BEGIN
 SELECT store_id INTO sid FROM finance.store_agreement_versions WHERE id=NEW.version_id;
 SELECT m.person_id INTO owner_person FROM merchants.store_owners o
 JOIN merchants.merchants m ON m.id=o.merchant_id WHERE o.store_id=sid FOR SHARE OF o;
 IF finance.store_ownership_generation(sid)>0 AND NEW.reviewer_person_id=owner_person THEN
  RAISE EXCEPTION 'Store owner cannot review own agreement' USING ERRCODE='23514';
 END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.guard_transferred_agreement_review() FROM PUBLIC;


-- +goose StatementBegin
CREATE FUNCTION finance.guard_transferred_agreement_activation() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE owner_person bigint; gen bigint;
BEGIN
 SELECT m.person_id INTO owner_person FROM merchants.store_owners o
 JOIN merchants.merchants m ON m.id=o.merchant_id WHERE o.store_id=NEW.store_id FOR SHARE OF o;
 gen:=finance.store_ownership_generation(NEW.store_id);
 IF gen>0 AND (owner_person IS NULL OR NOT EXISTS(
  SELECT FROM finance.agreement_owner_consents c JOIN finance.agreement_reviews r ON r.version_id=c.version_id
  WHERE c.version_id=NEW.version_id AND c.person_id=owner_person AND c.generation=gen
   AND r.reviewer_person_id<>owner_person
 )) THEN RAISE EXCEPTION 'Current owner consent and independent review required' USING ERRCODE='23514'; END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.guard_transferred_agreement_activation() FROM PUBLIC;
