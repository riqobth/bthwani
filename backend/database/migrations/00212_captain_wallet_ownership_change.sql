-- +goose Up
ALTER TABLE finance.synthetic_wallet_owners DROP CONSTRAINT synthetic_wallet_owners_role_check;
ALTER TABLE finance.synthetic_wallet_owners ADD CHECK (role IN ('customer','merchant','captain'));
ALTER TABLE finance.synthetic_wallet_request_ids DROP CONSTRAINT synthetic_wallet_request_ids_role_check;
ALTER TABLE finance.synthetic_wallet_request_ids ADD CHECK (role IN ('customer','merchant','captain'));

CREATE TABLE finance.synthetic_captain_wallet_bindings (
    provider text NOT NULL,
    wallet_ref uuid NOT NULL,
    person_id bigint NOT NULL REFERENCES fulfillment.captains(person_id),
    PRIMARY KEY(provider,wallet_ref),
    UNIQUE(provider,wallet_ref,person_id),
    FOREIGN KEY(provider,wallet_ref,person_id)
      REFERENCES finance.synthetic_wallet_owners(provider,wallet_ref,person_id)
);
-- Owner-only synthetic onboarding provisions a binding and version 0 together.
CREATE TABLE finance.synthetic_captain_wallet_change_requests (
    request_id uuid PRIMARY KEY CHECK(request_id<>'00000000-0000-0000-0000-000000000000'),
    subject uuid NOT NULL,
    person_id bigint NOT NULL REFERENCES fulfillment.captains(person_id),
    provider text NOT NULL CHECK(provider IN ('synthetic-a','synthetic-b')),
    wallet_ref uuid NOT NULL CHECK(wallet_ref<>'00000000-0000-0000-0000-000000000000'),
    expected_version bigint NOT NULL CHECK(expected_version BETWEEN 0 AND 9007199254740990),
    created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE TABLE finance.synthetic_captain_wallet_change_decisions (
    request_id uuid PRIMARY KEY REFERENCES finance.synthetic_captain_wallet_change_requests(request_id),
    reviewer_person_id bigint NOT NULL REFERENCES identity.people(id),
    decision text NOT NULL CHECK(decision IN ('approved','rejected')),
    reason text NOT NULL CHECK(char_length(reason) BETWEEN 1 AND 500 AND reason=btrim(reason)),
    proof_id uuid, proof_subject uuid, proof_provider text, proof_wallet uuid, proof_expires timestamptz,
    reviewed_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    CHECK ((decision='approved' AND proof_id IS NOT NULL AND proof_subject IS NOT NULL
      AND proof_provider IS NOT NULL AND proof_wallet IS NOT NULL AND proof_expires IS NOT NULL)
      OR (decision='rejected' AND proof_id IS NULL AND proof_subject IS NULL
      AND proof_provider IS NULL AND proof_wallet IS NULL AND proof_expires IS NULL))
);
CREATE TABLE finance.synthetic_captain_wallet_versions (
    person_id bigint NOT NULL,
    provider text NOT NULL,
    version bigint NOT NULL CHECK(version BETWEEN 0 AND 9007199254740991),
    wallet_ref uuid NOT NULL,
    request_id uuid UNIQUE REFERENCES finance.synthetic_captain_wallet_change_decisions(request_id),
    PRIMARY KEY(person_id,provider,version),
    CHECK ((version=0)=(request_id IS NULL)),
    FOREIGN KEY(provider,wallet_ref,person_id)
      REFERENCES finance.synthetic_captain_wallet_bindings(provider,wallet_ref,person_id)
);
-- +goose StatementBegin
CREATE FUNCTION finance.register_captain_wallet_request() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
    INSERT INTO finance.synthetic_wallet_request_ids(request_id,role,person_id)
      VALUES(NEW.request_id,'captain',NEW.person_id);
    RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.register_captain_wallet_request() FROM PUBLIC,scope_runtime;
CREATE TRIGGER register_captain_wallet_owner BEFORE INSERT ON finance.synthetic_captain_wallet_bindings
  FOR EACH ROW EXECUTE FUNCTION finance.register_synthetic_wallet_owner('captain');
CREATE TRIGGER register_captain_wallet_request BEFORE INSERT ON finance.synthetic_captain_wallet_change_requests
  FOR EACH ROW EXECUTE FUNCTION finance.register_captain_wallet_request();
CREATE TRIGGER register_captain_wallet_proof BEFORE INSERT ON finance.synthetic_captain_wallet_change_decisions
  FOR EACH ROW EXECUTE FUNCTION finance.register_synthetic_wallet_proof();
CREATE TRIGGER zz_check_captain_wallet_proof_freshness BEFORE INSERT ON finance.synthetic_captain_wallet_change_decisions
  FOR EACH ROW EXECUTE FUNCTION finance.check_synthetic_wallet_proof_freshness();
CREATE TRIGGER preserve_captain_wallet_binding BEFORE UPDATE OR DELETE ON finance.synthetic_captain_wallet_bindings
  FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();
CREATE TRIGGER preserve_captain_wallet_request BEFORE UPDATE OR DELETE ON finance.synthetic_captain_wallet_change_requests
  FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();
CREATE TRIGGER preserve_captain_wallet_decision BEFORE UPDATE OR DELETE ON finance.synthetic_captain_wallet_change_decisions
  FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();
CREATE TRIGGER preserve_captain_wallet_version BEFORE UPDATE OR DELETE ON finance.synthetic_captain_wallet_versions
  FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();
REVOKE ALL ON finance.synthetic_captain_wallet_bindings,finance.synthetic_captain_wallet_change_requests,
  finance.synthetic_captain_wallet_change_decisions,finance.synthetic_captain_wallet_versions FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.synthetic_captain_wallet_actor(subject uuid,lock_person boolean) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.synthetic_captain_wallet_actor(uuid,boolean) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.synthetic_captain_wallet_change_json(target uuid) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT jsonb_build_object('requestId',r.request_id,'personId',r.person_id,
      'provider',r.provider,'walletReference',r.wallet_ref,'status',coalesce(d.decision,'pending'),
      'reason',coalesce(d.reason,''),'expectedVersion',r.expected_version,'version',v.version,'reviewedAt',d.reviewed_at)
    FROM finance.synthetic_captain_wallet_change_requests r
    LEFT JOIN finance.synthetic_captain_wallet_change_decisions d USING(request_id)
    LEFT JOIN finance.synthetic_captain_wallet_versions v USING(request_id)
    WHERE r.request_id=$1;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.synthetic_captain_wallet_change_json(uuid) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.request_captain_synthetic_wallet_change(subject uuid,request_id uuid,provider text,wallet_ref uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.request_captain_synthetic_wallet_change(uuid,uuid,text,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.request_captain_synthetic_wallet_change(uuid,uuid,text,uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.captain_synthetic_wallet_change(subject uuid,request_id uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint;
BEGIN
    actor:=finance.synthetic_captain_wallet_actor($1,false);
    RETURN (SELECT finance.synthetic_captain_wallet_change_json(r.request_id)
      FROM finance.synthetic_captain_wallet_change_requests r
      WHERE r.request_id=$2 AND r.subject=$1 AND r.person_id=actor);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.captain_synthetic_wallet_change(uuid,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.captain_synthetic_wallet_change(uuid,uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.captain_synthetic_wallet_changes(subject uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.captain_synthetic_wallet_changes(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.captain_synthetic_wallet_changes(uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.operator_captain_synthetic_wallet_change(subject uuid,request_id uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
    PERFORM finance.synthetic_wallet_reviewer_person($1);
    RETURN finance.synthetic_captain_wallet_change_json($2);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.operator_captain_synthetic_wallet_change(uuid,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.operator_captain_synthetic_wallet_change(uuid,uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.list_captain_synthetic_wallet_changes(subject uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE result jsonb;
BEGIN
    PERFORM finance.synthetic_wallet_reviewer_person($1);
    SELECT coalesce(jsonb_agg(finance.synthetic_captain_wallet_change_json(r.request_id)
      ORDER BY r.created_at,r.request_id),'[]'::jsonb) INTO result
    FROM finance.synthetic_captain_wallet_change_requests r WHERE NOT EXISTS
      (SELECT FROM finance.synthetic_captain_wallet_change_decisions d WHERE d.request_id=r.request_id);
    RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.list_captain_synthetic_wallet_changes(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.list_captain_synthetic_wallet_changes(uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.review_captain_synthetic_wallet_change(
    operator_subject uuid,request_id uuid,decision text,reason text,proof_id uuid,
    proof_subject uuid,proof_provider text,proof_wallet uuid,proof_expires timestamptz
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.review_captain_synthetic_wallet_change(uuid,uuid,text,text,uuid,uuid,text,uuid,timestamptz) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.review_captain_synthetic_wallet_change(uuid,uuid,text,text,uuid,uuid,text,uuid,timestamptz) TO scope_runtime;

-- Serialize reviews per beneficiary without blocking foreign-key references to
-- a reviewer who is also the beneficiary of another concurrent review.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.review_synthetic_wallet_change(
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
$$;
-- +goose StatementEnd

-- +goose Down
-- Preserve historical ownership, review and financial evidence during recovery.
