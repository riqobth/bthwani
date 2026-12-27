-- +goose Up
SET LOCAL check_function_bodies = off;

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
REVOKE ALL ON FUNCTION finance.review_captain_synthetic_wallet_change(operator_subject uuid, request_id uuid, decision text, reason text, proof_id uuid, proof_subject uuid, proof_provider text, proof_wallet uuid, proof_expires timestamp with time zone) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.review_captain_synthetic_wallet_change(operator_subject uuid, request_id uuid, decision text, reason text, proof_id uuid, proof_subject uuid, proof_provider text, proof_wallet uuid, proof_expires timestamp with time zone) TO scope_runtime;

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
REVOKE ALL ON FUNCTION finance.review_merchant_synthetic_wallet_change(operator_subject uuid, request_id uuid, decision text, reason text, proof_id uuid, proof_subject uuid, proof_provider text, proof_wallet uuid, proof_expires timestamp with time zone) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.review_merchant_synthetic_wallet_change(operator_subject uuid, request_id uuid, decision text, reason text, proof_id uuid, proof_subject uuid, proof_provider text, proof_wallet uuid, proof_expires timestamp with time zone) TO scope_runtime;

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
REVOKE ALL ON FUNCTION finance.review_synthetic_wallet_change(operator_subject uuid, request_id uuid, decision text, reason text, proof_id uuid, proof_subject uuid, proof_provider text, proof_wallet uuid, proof_expires timestamp with time zone) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.review_synthetic_wallet_change(operator_subject uuid, request_id uuid, decision text, reason text, proof_id uuid, proof_subject uuid, proof_provider text, proof_wallet uuid, proof_expires timestamp with time zone) TO scope_runtime;
