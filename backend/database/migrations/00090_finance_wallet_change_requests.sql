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
    existing finance.synthetic_wallet_change_requests%ROWTYPE;
    current_version bigint;
    current_wallet uuid;
BEGIN
    actor:=finance.synthetic_captain_wallet_actor($1,true);
    IF $2 IS NULL OR $2='00000000-0000-0000-0000-000000000000' OR $3 IS NULL
       OR $3 NOT IN ('synthetic-a','synthetic-b') OR $4 IS NULL
       OR $4='00000000-0000-0000-0000-000000000000' THEN
      RAISE EXCEPTION 'invalid wallet change' USING ERRCODE='22023';
    END IF;
    SELECT r.* INTO existing FROM finance.synthetic_wallet_change_requests r WHERE r.request_id=$2;
    IF FOUND THEN
      IF existing.role<>'captain' OR existing.subject<>$1 OR existing.person_id<>actor THEN
        RAISE EXCEPTION 'request unavailable' USING ERRCODE='42501';
      END IF;
      IF existing.provider<>$3 OR existing.wallet_ref<>$4 THEN
        RAISE EXCEPTION 'conflicting request' USING ERRCODE='23505';
      END IF;
      RETURN finance.synthetic_captain_wallet_change_json($2);
    END IF;
    IF EXISTS (SELECT FROM finance.synthetic_wallet_change_requests r
      WHERE r.role='captain' AND r.person_id=actor AND r.provider=$3 AND NOT EXISTS
       (SELECT FROM finance.synthetic_wallet_change_decisions d WHERE d.request_id=r.request_id)) THEN
      RAISE EXCEPTION 'wallet change already pending' USING ERRCODE='23505';
    END IF;
    SELECT v.version,v.wallet_ref INTO current_version,current_wallet
      FROM finance.synthetic_wallet_versions v
      WHERE v.role='captain' AND v.person_id=actor AND v.provider=$3 ORDER BY v.version DESC LIMIT 1;
    IF NOT FOUND THEN RAISE EXCEPTION 'verified initial wallet required' USING ERRCODE='22023'; END IF;
    IF current_wallet=$4 THEN RAISE EXCEPTION 'wallet already active' USING ERRCODE='23505'; END IF;
    INSERT INTO finance.synthetic_wallet_change_requests
      (request_id,role,subject,person_id,provider,wallet_ref,expected_version)
      VALUES($2,'captain',$1,actor,$3,$4,current_version);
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
    existing finance.synthetic_wallet_change_requests%ROWTYPE;
    current_version bigint;
    current_wallet uuid;
BEGIN
    SELECT * INTO actor FROM finance.lock_synthetic_merchant_wallet_actor($1);
    IF $2 IS NULL OR $2='00000000-0000-0000-0000-000000000000' OR $3 IS NULL
       OR $3 NOT IN ('synthetic-a','synthetic-b') OR $4 IS NULL
       OR $4='00000000-0000-0000-0000-000000000000' THEN
      RAISE EXCEPTION 'invalid wallet change' USING ERRCODE='22023';
    END IF;
    SELECT r.* INTO existing FROM finance.synthetic_wallet_change_requests r WHERE r.request_id=$2;
    IF FOUND THEN
      IF existing.role<>'merchant' OR existing.subject<>$1 OR existing.person_id<>actor.person_id OR existing.merchant_id<>actor.merchant_id THEN
        RAISE EXCEPTION 'request unavailable' USING ERRCODE='42501';
      END IF;
      IF existing.provider<>$3 OR existing.wallet_ref<>$4 THEN
        RAISE EXCEPTION 'conflicting request' USING ERRCODE='23505';
      END IF;
      RETURN finance.synthetic_merchant_wallet_change_json($2);
    END IF;
    IF EXISTS (SELECT FROM finance.synthetic_wallet_change_requests r
      WHERE r.role='merchant' AND r.merchant_id=actor.merchant_id AND r.provider=$3 AND NOT EXISTS
       (SELECT FROM finance.synthetic_wallet_change_decisions d WHERE d.request_id=r.request_id)) THEN
      RAISE EXCEPTION 'wallet change already pending' USING ERRCODE='23505';
    END IF;
    SELECT v.version,v.wallet_ref INTO current_version,current_wallet
      FROM finance.synthetic_wallet_versions v
      WHERE v.role='merchant' AND v.merchant_id=actor.merchant_id AND v.person_id=actor.person_id AND v.provider=$3
      ORDER BY v.version DESC LIMIT 1;
    IF NOT FOUND THEN RAISE EXCEPTION 'verified initial wallet required' USING ERRCODE='22023'; END IF;
    IF current_wallet=$4 THEN RAISE EXCEPTION 'wallet already active' USING ERRCODE='23505'; END IF;
    INSERT INTO finance.synthetic_wallet_change_requests
      (request_id,role,subject,person_id,merchant_id,provider,wallet_ref,expected_version)
      VALUES($2,'merchant',$1,actor.person_id,actor.merchant_id,$3,$4,current_version);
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
        IF existing.role<>'customer' OR existing.subject<>$1 OR existing.person_id<>actor THEN
            RAISE EXCEPTION 'request unavailable' USING ERRCODE='42501';
        END IF;
        IF existing.provider<>$3 OR existing.wallet_ref<>$4 THEN
            RAISE EXCEPTION 'conflicting request' USING ERRCODE='23505';
        END IF;
        RETURN finance.synthetic_wallet_change_json($2);
    END IF;
    IF EXISTS (SELECT FROM finance.synthetic_wallet_change_requests r
      WHERE r.role='customer' AND r.person_id=actor AND r.provider=$3 AND NOT EXISTS
        (SELECT FROM finance.synthetic_wallet_change_decisions d WHERE d.request_id=r.request_id)) THEN
        RAISE EXCEPTION 'wallet change already pending' USING ERRCODE='23505';
    END IF;
    IF NOT EXISTS (SELECT FROM finance.synthetic_wallet_bindings b WHERE b.role='customer' AND b.person_id=actor AND b.provider=$3) THEN
        RAISE EXCEPTION 'no approved wallet for provider' USING ERRCODE='22023';
    END IF;
    SELECT coalesce(max(v.version),0) INTO current_version FROM finance.synthetic_wallet_versions v
      WHERE v.role='customer' AND v.person_id=actor AND v.provider=$3;
    IF current_version>0 AND EXISTS (SELECT FROM finance.synthetic_wallet_versions v
      WHERE v.role='customer' AND v.person_id=actor AND v.provider=$3 AND v.version=current_version AND v.wallet_ref=$4) THEN
        RAISE EXCEPTION 'wallet already active' USING ERRCODE='23505';
    END IF;
    INSERT INTO finance.synthetic_wallet_change_requests(request_id,role,subject,person_id,provider,wallet_ref,expected_version)
      VALUES($2,'customer',$1,actor,$3,$4,current_version);
    RETURN finance.synthetic_wallet_change_json($2);
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.request_synthetic_wallet_change(subject uuid, request_id uuid, provider text, wallet_ref uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.request_synthetic_wallet_change(subject uuid, request_id uuid, provider text, wallet_ref uuid) TO scope_runtime;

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
