-- +goose Up
SET LOCAL check_function_bodies = off;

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
REVOKE ALL ON FUNCTION finance.authorize_synthetic_wallet_reviewer(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.authorize_synthetic_wallet_reviewer(subject uuid) TO scope_runtime;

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
REVOKE ALL ON FUNCTION finance.captain_synthetic_wallet_change(subject uuid, request_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.captain_synthetic_wallet_change(subject uuid, request_id uuid) TO scope_runtime;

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
REVOKE ALL ON FUNCTION finance.captain_synthetic_wallet_changes(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.captain_synthetic_wallet_changes(subject uuid) TO scope_runtime;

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
REVOKE ALL ON FUNCTION finance.customer_synthetic_wallet_change(subject uuid, request_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.customer_synthetic_wallet_change(subject uuid, request_id uuid) TO scope_runtime;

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
REVOKE ALL ON FUNCTION finance.customer_synthetic_wallet_changes(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.customer_synthetic_wallet_changes(subject uuid) TO scope_runtime;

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
REVOKE ALL ON FUNCTION finance.list_captain_synthetic_wallet_changes(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.list_captain_synthetic_wallet_changes(subject uuid) TO scope_runtime;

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
REVOKE ALL ON FUNCTION finance.list_merchant_synthetic_wallet_changes(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.list_merchant_synthetic_wallet_changes(subject uuid) TO scope_runtime;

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
REVOKE ALL ON FUNCTION finance.list_synthetic_wallet_changes(operator_subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.list_synthetic_wallet_changes(operator_subject uuid) TO scope_runtime;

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
REVOKE ALL ON FUNCTION finance.merchant_synthetic_wallet_change(subject uuid, request_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.merchant_synthetic_wallet_change(subject uuid, request_id uuid) TO scope_runtime;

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
REVOKE ALL ON FUNCTION finance.merchant_synthetic_wallet_changes(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.merchant_synthetic_wallet_changes(subject uuid) TO scope_runtime;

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
REVOKE ALL ON FUNCTION finance.operator_captain_synthetic_wallet_change(subject uuid, request_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.operator_captain_synthetic_wallet_change(subject uuid, request_id uuid) TO scope_runtime;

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
REVOKE ALL ON FUNCTION finance.operator_merchant_synthetic_wallet_change(subject uuid, request_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.operator_merchant_synthetic_wallet_change(subject uuid, request_id uuid) TO scope_runtime;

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
REVOKE ALL ON FUNCTION finance.operator_synthetic_wallet_change(subject uuid, request_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.operator_synthetic_wallet_change(subject uuid, request_id uuid) TO scope_runtime;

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
REVOKE ALL ON FUNCTION finance.preserve_synthetic_wallet_change() FROM PUBLIC;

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
REVOKE ALL ON FUNCTION finance.request_captain_synthetic_wallet_change(subject uuid, request_id uuid, provider text, wallet_ref uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.request_captain_synthetic_wallet_change(subject uuid, request_id uuid, provider text, wallet_ref uuid) TO scope_runtime;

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
REVOKE ALL ON FUNCTION finance.request_merchant_synthetic_wallet_change(subject uuid, request_id uuid, provider text, wallet_ref uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.request_merchant_synthetic_wallet_change(subject uuid, request_id uuid, provider text, wallet_ref uuid) TO scope_runtime;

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
REVOKE ALL ON FUNCTION finance.request_synthetic_wallet_change(subject uuid, request_id uuid, provider text, wallet_ref uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.request_synthetic_wallet_change(subject uuid, request_id uuid, provider text, wallet_ref uuid) TO scope_runtime;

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
REVOKE ALL ON FUNCTION finance.synthetic_captain_wallet_change_json(target uuid) FROM PUBLIC;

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
REVOKE ALL ON FUNCTION finance.synthetic_merchant_wallet_change_json(target uuid) FROM PUBLIC;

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
REVOKE ALL ON FUNCTION finance.synthetic_wallet_change_json(target uuid) FROM PUBLIC;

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
REVOKE ALL ON FUNCTION finance.synthetic_wallet_reviewer_person(subject uuid) FROM PUBLIC;
