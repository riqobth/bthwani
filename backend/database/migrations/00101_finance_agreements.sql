-- +goose Up
SET LOCAL check_function_bodies = off;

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
REVOKE ALL ON FUNCTION finance.checkout_agreement_at(target_store bigint, curr text, at_time timestamp with time zone) FROM PUBLIC;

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
REVOKE ALL ON FUNCTION finance.consent_merchant_agreement_version(subject uuid, target_store bigint, target_version uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.consent_merchant_agreement_version(subject uuid, target_store bigint, target_version uuid) TO scope_runtime;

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
REVOKE ALL ON FUNCTION finance.list_merchant_agreement_versions(subject uuid, target_store bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.list_merchant_agreement_versions(subject uuid, target_store bigint) TO scope_runtime;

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
REVOKE ALL ON FUNCTION finance.list_operator_store_commission_policies(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.list_operator_store_commission_policies(subject uuid) TO scope_runtime;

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
REVOKE ALL ON FUNCTION finance.preserve_agreement_evidence() FROM PUBLIC;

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
REVOKE ALL ON FUNCTION finance.preview_operator_agreements(subject uuid, target_store bigint, sample_minor bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.preview_operator_agreements(subject uuid, target_store bigint, sample_minor bigint) TO scope_runtime;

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
REVOKE ALL ON FUNCTION finance.set_store_commission_policy(subject uuid, target_store bigint, bps integer, expected_revision bigint, request_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.set_store_commission_policy(subject uuid, target_store bigint, bps integer, expected_revision bigint, request_id uuid) TO scope_runtime;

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
REVOKE ALL ON FUNCTION finance.settle_order_by_policy(operator_subject uuid, target_order bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.settle_order_by_policy(operator_subject uuid, target_order bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.store_commission_policy_json(target_store bigint, store_name text, bps integer, revision bigint, can_manage boolean) RETURNS jsonb
    LANGUAGE sql IMMUTABLE
    SET search_path TO 'pg_catalog'
    AS $_$
  SELECT jsonb_build_object('storeId',$1,'storeName',$2,'commissionBps',$3,
    'revision',$4,'canManage',$5);
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.store_commission_policy_json(target_store bigint, store_name text, bps integer, revision bigint, can_manage boolean) FROM PUBLIC;
