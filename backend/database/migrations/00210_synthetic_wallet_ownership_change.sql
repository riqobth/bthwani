-- +goose Up
-- Synthetic reviewers are provisioned by the isolated database owner. Operator
-- status alone does not grant financial review authority.
CREATE TABLE finance.synthetic_wallet_reviewers (
    person_id bigint PRIMARY KEY REFERENCES identity.people(id),
    enabled boolean NOT NULL DEFAULT true
);
ALTER TABLE finance.synthetic_customer_wallet_bindings
    ADD CONSTRAINT synthetic_wallet_binding_owner UNIQUE (provider,wallet_ref,person_id);

CREATE TABLE finance.synthetic_wallet_change_requests (
    request_id uuid PRIMARY KEY CHECK (request_id <> '00000000-0000-0000-0000-000000000000'),
    subject uuid NOT NULL,
    person_id bigint NOT NULL REFERENCES identity.people(id),
    provider text NOT NULL CHECK (provider IN ('synthetic-a','synthetic-b')),
    wallet_ref uuid NOT NULL CHECK (wallet_ref <> '00000000-0000-0000-0000-000000000000'),
    expected_version bigint NOT NULL CHECK (expected_version BETWEEN 0 AND 9007199254740990),
    created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE TABLE finance.synthetic_wallet_change_decisions (
    request_id uuid PRIMARY KEY REFERENCES finance.synthetic_wallet_change_requests(request_id),
    reviewer_person_id bigint NOT NULL REFERENCES identity.people(id),
    decision text NOT NULL CHECK (decision IN ('approved','rejected')),
    reason text NOT NULL CHECK (char_length(reason) BETWEEN 1 AND 500 AND reason=btrim(reason)),
    proof_id uuid UNIQUE,
    proof_subject uuid,
    proof_provider text,
    proof_wallet uuid,
    proof_expires timestamptz,
    reviewed_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    CHECK ((decision='approved' AND proof_id IS NOT NULL AND proof_subject IS NOT NULL
      AND proof_provider IS NOT NULL AND proof_wallet IS NOT NULL AND proof_expires IS NOT NULL)
      OR (decision='rejected' AND reason<>'' AND proof_id IS NULL AND proof_subject IS NULL
      AND proof_provider IS NULL AND proof_wallet IS NULL AND proof_expires IS NULL))
);
CREATE TABLE finance.synthetic_customer_wallet_versions (
    person_id bigint NOT NULL,
    provider text NOT NULL,
    version bigint NOT NULL CHECK (version BETWEEN 1 AND 9007199254740991),
    wallet_ref uuid NOT NULL,
    request_id uuid NOT NULL UNIQUE REFERENCES finance.synthetic_wallet_change_decisions(request_id),
    PRIMARY KEY (person_id,provider,version),
    FOREIGN KEY (provider,wallet_ref,person_id)
      REFERENCES finance.synthetic_customer_wallet_bindings(provider,wallet_ref,person_id)
);
REVOKE ALL ON finance.synthetic_wallet_reviewers,finance.synthetic_wallet_change_requests,
  finance.synthetic_wallet_change_decisions,finance.synthetic_customer_wallet_versions FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.preserve_synthetic_wallet_change() RETURNS trigger
LANGUAGE plpgsql SET search_path=pg_catalog AS $$
BEGIN
    RAISE EXCEPTION 'wallet change evidence is append-only' USING ERRCODE='23514';
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.preserve_synthetic_wallet_change() FROM PUBLIC;
CREATE TRIGGER immutable_wallet_change_request BEFORE UPDATE OR DELETE ON finance.synthetic_wallet_change_requests
    FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();
CREATE TRIGGER immutable_wallet_change_decision BEFORE UPDATE OR DELETE ON finance.synthetic_wallet_change_decisions
    FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();
CREATE TRIGGER immutable_wallet_change_version BEFORE UPDATE OR DELETE ON finance.synthetic_customer_wallet_versions
    FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();

-- +goose StatementBegin
CREATE FUNCTION finance.synthetic_wallet_change_json(target uuid) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT jsonb_build_object('requestId',r.request_id,'personId',r.person_id,'provider',r.provider,
      'walletReference',r.wallet_ref,'status',coalesce(d.decision,'pending'),'reason',coalesce(d.reason,''),
      'expectedVersion',r.expected_version,'version',v.version,'reviewedAt',d.reviewed_at)
    FROM finance.synthetic_wallet_change_requests r
    LEFT JOIN finance.synthetic_wallet_change_decisions d USING(request_id)
    LEFT JOIN finance.synthetic_customer_wallet_versions v USING(request_id)
    WHERE r.request_id=$1;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.synthetic_wallet_change_json(uuid) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.synthetic_wallet_reviewer_person(subject uuid) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint;
BEGIN
    SELECT o.person_id INTO actor FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active'
    JOIN finance.synthetic_wallet_reviewers g ON g.person_id=o.person_id AND g.enabled
    WHERE l.provider_subject=$1 FOR SHARE OF l,o,g;
    IF NOT FOUND THEN RAISE EXCEPTION 'finance review authority required' USING ERRCODE='42501'; END IF;
    RETURN actor;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.synthetic_wallet_reviewer_person(uuid) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.authorize_synthetic_wallet_reviewer(subject uuid) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
    PERFORM finance.synthetic_wallet_reviewer_person($1);
    RETURN true;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.authorize_synthetic_wallet_reviewer(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.authorize_synthetic_wallet_reviewer(uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.request_synthetic_wallet_change(subject uuid,request_id uuid,provider text,wallet_ref uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.request_synthetic_wallet_change(uuid,uuid,text,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.request_synthetic_wallet_change(uuid,uuid,text,uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.customer_synthetic_wallet_change(subject uuid,request_id uuid) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT finance.synthetic_wallet_change_json(r.request_id)
    FROM finance.synthetic_wallet_change_requests r JOIN identity.identity_links l ON l.person_id=r.person_id
    WHERE l.provider_subject=$1 AND r.request_id=$2 AND r.subject=$1;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.customer_synthetic_wallet_change(uuid,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.customer_synthetic_wallet_change(uuid,uuid) TO scope_runtime;

-- Recover the latest receipt per provider on another device. An unresolved
-- request takes precedence over older decisions for the same provider.
-- +goose StatementBegin
CREATE FUNCTION finance.customer_synthetic_wallet_changes(subject uuid) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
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
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.customer_synthetic_wallet_changes(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.customer_synthetic_wallet_changes(uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.operator_synthetic_wallet_change(subject uuid,request_id uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
    PERFORM finance.synthetic_wallet_reviewer_person($1);
    RETURN finance.synthetic_wallet_change_json($2);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.operator_synthetic_wallet_change(uuid,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.operator_synthetic_wallet_change(uuid,uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.list_synthetic_wallet_changes(operator_subject uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE result jsonb;
BEGIN
    PERFORM finance.synthetic_wallet_reviewer_person($1);
    SELECT coalesce(jsonb_agg(finance.synthetic_wallet_change_json(r.request_id) ORDER BY r.created_at,r.request_id),'[]'::jsonb)
    INTO result FROM finance.synthetic_wallet_change_requests r
    WHERE NOT EXISTS (SELECT FROM finance.synthetic_wallet_change_decisions d WHERE d.request_id=r.request_id);
    RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.list_synthetic_wallet_changes(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.list_synthetic_wallet_changes(uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.review_synthetic_wallet_change(
    operator_subject uuid,request_id uuid,decision text,reason text,proof_id uuid,
    proof_subject uuid,proof_provider text,proof_wallet uuid,proof_expires timestamptz
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
    PERFORM 1 FROM identity.people WHERE id=req.person_id FOR UPDATE;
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
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.review_synthetic_wallet_change(uuid,uuid,text,text,uuid,uuid,text,uuid,timestamptz) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.review_synthetic_wallet_change(uuid,uuid,text,text,uuid,uuid,text,uuid,timestamptz) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.reconcile_synthetic_topup(
    operator_subject uuid, provider text, transfer_ref uuid, wallet_ref uuid,
    outcome text, currency text, gross bigint, fee bigint, net bigint
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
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
$$;
-- +goose StatementEnd

-- +goose Down
-- Preserve financial and review evidence for forward recovery.
