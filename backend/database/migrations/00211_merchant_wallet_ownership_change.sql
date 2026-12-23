-- +goose Up
-- Global identity evidence spans Customer and Merchant bindings and requests.
CREATE TABLE finance.synthetic_wallet_owners (
    provider text NOT NULL CHECK (provider IN ('synthetic-a','synthetic-b')),
    wallet_ref uuid NOT NULL CHECK (wallet_ref <> '00000000-0000-0000-0000-000000000000'),
    person_id bigint NOT NULL REFERENCES identity.people(id),
    role text NOT NULL CHECK (role IN ('customer','merchant')),
    PRIMARY KEY(provider,wallet_ref), UNIQUE(provider,wallet_ref,person_id)
);
INSERT INTO finance.synthetic_wallet_owners SELECT provider,wallet_ref,person_id,'customer'
  FROM finance.synthetic_customer_wallet_bindings;
ALTER TABLE finance.synthetic_customer_wallet_bindings ADD FOREIGN KEY(provider,wallet_ref,person_id)
    REFERENCES finance.synthetic_wallet_owners(provider,wallet_ref,person_id);

CREATE TABLE finance.synthetic_wallet_request_ids (
    request_id uuid PRIMARY KEY,
    role text NOT NULL CHECK (role IN ('customer','merchant')),
    person_id bigint NOT NULL REFERENCES identity.people(id),
    merchant_id bigint REFERENCES merchants.merchants(id),
    CHECK ((role='merchant')=(merchant_id IS NOT NULL))
);
INSERT INTO finance.synthetic_wallet_request_ids(request_id,role,person_id)
  SELECT request_id,'customer',person_id FROM finance.synthetic_wallet_change_requests;
CREATE TABLE finance.synthetic_wallet_proof_ids (
    proof_id uuid PRIMARY KEY,
    request_id uuid NOT NULL UNIQUE REFERENCES finance.synthetic_wallet_request_ids(request_id)
);
INSERT INTO finance.synthetic_wallet_proof_ids SELECT proof_id,request_id
  FROM finance.synthetic_wallet_change_decisions WHERE proof_id IS NOT NULL;

-- +goose StatementBegin
CREATE FUNCTION finance.register_synthetic_wallet_owner() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
REVOKE ALL ON FUNCTION finance.register_synthetic_wallet_owner() FROM PUBLIC,scope_runtime;
CREATE TRIGGER register_customer_wallet_owner BEFORE INSERT ON finance.synthetic_customer_wallet_bindings
  FOR EACH ROW EXECUTE FUNCTION finance.register_synthetic_wallet_owner('customer');
CREATE TRIGGER preserve_customer_wallet_owner BEFORE UPDATE OR DELETE ON finance.synthetic_customer_wallet_bindings
  FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();
CREATE TRIGGER preserve_synthetic_wallet_owner BEFORE UPDATE OR DELETE ON finance.synthetic_wallet_owners
  FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();
CREATE TRIGGER preserve_synthetic_request_id BEFORE UPDATE OR DELETE ON finance.synthetic_wallet_request_ids
  FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();
CREATE TRIGGER preserve_synthetic_proof_id BEFORE UPDATE OR DELETE ON finance.synthetic_wallet_proof_ids
  FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();

-- +goose StatementBegin
CREATE FUNCTION finance.register_synthetic_wallet_request() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
REVOKE ALL ON FUNCTION finance.register_synthetic_wallet_request() FROM PUBLIC,scope_runtime;
CREATE TRIGGER register_customer_wallet_request BEFORE INSERT ON finance.synthetic_wallet_change_requests
  FOR EACH ROW EXECUTE FUNCTION finance.register_synthetic_wallet_request('customer');

-- +goose StatementBegin
CREATE FUNCTION finance.register_synthetic_wallet_proof() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
    IF NEW.proof_id IS NOT NULL THEN
      INSERT INTO finance.synthetic_wallet_proof_ids(proof_id,request_id) VALUES(NEW.proof_id,NEW.request_id);
    END IF;
    RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.register_synthetic_wallet_proof() FROM PUBLIC,scope_runtime;
CREATE TRIGGER register_customer_wallet_proof BEFORE INSERT ON finance.synthetic_wallet_change_decisions
  FOR EACH ROW EXECUTE FUNCTION finance.register_synthetic_wallet_proof();

-- This trigger runs after the proof registry insertion, which can wait for
-- another transaction. A proof must still be fresh when the decision is written.
-- +goose StatementBegin
CREATE FUNCTION finance.check_synthetic_wallet_proof_freshness() RETURNS trigger
LANGUAGE plpgsql SET search_path=pg_catalog AS $$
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
REVOKE ALL ON FUNCTION finance.check_synthetic_wallet_proof_freshness() FROM PUBLIC,scope_runtime;
CREATE TRIGGER zz_check_customer_wallet_proof_freshness BEFORE INSERT ON finance.synthetic_wallet_change_decisions
  FOR EACH ROW EXECUTE FUNCTION finance.check_synthetic_wallet_proof_freshness();

ALTER TABLE merchants.merchants ADD CONSTRAINT merchant_person_identity UNIQUE(id,person_id);
CREATE TABLE finance.synthetic_merchant_wallet_bindings (
    provider text NOT NULL,
    wallet_ref uuid NOT NULL,
    person_id bigint NOT NULL,
    merchant_id bigint NOT NULL,
    PRIMARY KEY(provider,wallet_ref),
    UNIQUE(provider,wallet_ref,person_id,merchant_id),
    FOREIGN KEY(provider,wallet_ref,person_id)
      REFERENCES finance.synthetic_wallet_owners(provider,wallet_ref,person_id),
    FOREIGN KEY(merchant_id,person_id) REFERENCES merchants.merchants(id,person_id)
);
-- Owner-only synthetic onboarding provisions a binding and version 0 together.
CREATE TABLE finance.synthetic_merchant_wallet_change_requests (
    request_id uuid PRIMARY KEY CHECK(request_id<>'00000000-0000-0000-0000-000000000000'),
    subject uuid NOT NULL,
    person_id bigint NOT NULL REFERENCES identity.people(id),
    merchant_id bigint NOT NULL,
    provider text NOT NULL CHECK(provider IN ('synthetic-a','synthetic-b')),
    wallet_ref uuid NOT NULL CHECK(wallet_ref<>'00000000-0000-0000-0000-000000000000'),
    expected_version bigint NOT NULL CHECK(expected_version BETWEEN 0 AND 9007199254740990),
    created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    FOREIGN KEY(merchant_id,person_id) REFERENCES merchants.merchants(id,person_id)
);
CREATE TABLE finance.synthetic_merchant_wallet_change_decisions (
    request_id uuid PRIMARY KEY REFERENCES finance.synthetic_merchant_wallet_change_requests(request_id),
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
CREATE TABLE finance.synthetic_merchant_wallet_versions (
    merchant_id bigint NOT NULL,
    person_id bigint NOT NULL,
    provider text NOT NULL,
    version bigint NOT NULL CHECK(version BETWEEN 0 AND 9007199254740991),
    wallet_ref uuid NOT NULL,
    request_id uuid UNIQUE REFERENCES finance.synthetic_merchant_wallet_change_decisions(request_id),
    PRIMARY KEY(merchant_id,provider,version),
    CHECK ((version=0)=(request_id IS NULL)),
    FOREIGN KEY(provider,wallet_ref,person_id,merchant_id)
      REFERENCES finance.synthetic_merchant_wallet_bindings(provider,wallet_ref,person_id,merchant_id)
);
CREATE TRIGGER register_merchant_wallet_owner BEFORE INSERT ON finance.synthetic_merchant_wallet_bindings
  FOR EACH ROW EXECUTE FUNCTION finance.register_synthetic_wallet_owner('merchant');
CREATE TRIGGER register_merchant_wallet_request BEFORE INSERT ON finance.synthetic_merchant_wallet_change_requests
  FOR EACH ROW EXECUTE FUNCTION finance.register_synthetic_wallet_request('merchant');
CREATE TRIGGER register_merchant_wallet_proof BEFORE INSERT ON finance.synthetic_merchant_wallet_change_decisions
  FOR EACH ROW EXECUTE FUNCTION finance.register_synthetic_wallet_proof();
CREATE TRIGGER zz_check_merchant_wallet_proof_freshness BEFORE INSERT ON finance.synthetic_merchant_wallet_change_decisions
  FOR EACH ROW EXECUTE FUNCTION finance.check_synthetic_wallet_proof_freshness();
CREATE TRIGGER preserve_merchant_wallet_binding BEFORE UPDATE OR DELETE ON finance.synthetic_merchant_wallet_bindings
  FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();
CREATE TRIGGER preserve_merchant_wallet_request BEFORE UPDATE OR DELETE ON finance.synthetic_merchant_wallet_change_requests
  FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();
CREATE TRIGGER preserve_merchant_wallet_decision BEFORE UPDATE OR DELETE ON finance.synthetic_merchant_wallet_change_decisions
  FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();
CREATE TRIGGER preserve_merchant_wallet_version BEFORE UPDATE OR DELETE ON finance.synthetic_merchant_wallet_versions
  FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();
REVOKE ALL ON finance.synthetic_wallet_owners,finance.synthetic_wallet_request_ids,finance.synthetic_wallet_proof_ids,
  finance.synthetic_merchant_wallet_bindings,finance.synthetic_merchant_wallet_change_requests,
  finance.synthetic_merchant_wallet_change_decisions,finance.synthetic_merchant_wallet_versions FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.synthetic_merchant_wallet_actor(subject uuid) RETURNS TABLE(merchant_id bigint,person_id bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
    RETURN QUERY SELECT m.id,m.person_id FROM identity.identity_links l
      JOIN merchants.merchants m ON m.person_id=l.person_id AND m.state='active'
      WHERE l.provider_subject=$1 FOR SHARE OF l,m;
    IF NOT FOUND THEN RAISE EXCEPTION 'active merchant owner required' USING ERRCODE='42501'; END IF;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.synthetic_merchant_wallet_actor(uuid) FROM PUBLIC,scope_runtime;

-- Admission changes lock Person before Merchant. Resolve the subject without
-- locking, lock Person, then recheck the linked active Merchant under share
-- locks. A changed link cannot authorize the earlier Person's request.
-- +goose StatementBegin
CREATE FUNCTION finance.lock_synthetic_merchant_wallet_actor(subject uuid)
RETURNS TABLE(merchant_id bigint,person_id bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.lock_synthetic_merchant_wallet_actor(uuid) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.synthetic_merchant_wallet_change_json(target uuid) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT jsonb_build_object('requestId',r.request_id,'personId',r.person_id,'merchantId',r.merchant_id,
      'provider',r.provider,'walletReference',r.wallet_ref,'status',coalesce(d.decision,'pending'),
      'reason',coalesce(d.reason,''),'expectedVersion',r.expected_version,'version',v.version,'reviewedAt',d.reviewed_at)
    FROM finance.synthetic_merchant_wallet_change_requests r
    LEFT JOIN finance.synthetic_merchant_wallet_change_decisions d USING(request_id)
    LEFT JOIN finance.synthetic_merchant_wallet_versions v USING(request_id)
    WHERE r.request_id=$1;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.synthetic_merchant_wallet_change_json(uuid) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.request_merchant_synthetic_wallet_change(subject uuid,request_id uuid,provider text,wallet_ref uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.request_merchant_synthetic_wallet_change(uuid,uuid,text,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.request_merchant_synthetic_wallet_change(uuid,uuid,text,uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.merchant_synthetic_wallet_change(subject uuid,request_id uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor record;
BEGIN
    SELECT * INTO actor FROM finance.synthetic_merchant_wallet_actor($1);
    RETURN (SELECT finance.synthetic_merchant_wallet_change_json(r.request_id)
      FROM finance.synthetic_merchant_wallet_change_requests r
      WHERE r.request_id=$2 AND r.subject=$1 AND r.person_id=actor.person_id AND r.merchant_id=actor.merchant_id);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.merchant_synthetic_wallet_change(uuid,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.merchant_synthetic_wallet_change(uuid,uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.merchant_synthetic_wallet_changes(subject uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.merchant_synthetic_wallet_changes(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.merchant_synthetic_wallet_changes(uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.operator_merchant_synthetic_wallet_change(subject uuid,request_id uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
    PERFORM finance.synthetic_wallet_reviewer_person($1);
    RETURN finance.synthetic_merchant_wallet_change_json($2);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.operator_merchant_synthetic_wallet_change(uuid,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.operator_merchant_synthetic_wallet_change(uuid,uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.list_merchant_synthetic_wallet_changes(subject uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE result jsonb;
BEGIN
    PERFORM finance.synthetic_wallet_reviewer_person($1);
    SELECT coalesce(jsonb_agg(finance.synthetic_merchant_wallet_change_json(r.request_id)
      ORDER BY r.created_at,r.request_id),'[]'::jsonb) INTO result
    FROM finance.synthetic_merchant_wallet_change_requests r WHERE NOT EXISTS
      (SELECT FROM finance.synthetic_merchant_wallet_change_decisions d WHERE d.request_id=r.request_id);
    RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.list_merchant_synthetic_wallet_changes(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.list_merchant_synthetic_wallet_changes(uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.review_merchant_synthetic_wallet_change(
    operator_subject uuid,request_id uuid,decision text,reason text,proof_id uuid,
    proof_subject uuid,proof_provider text,proof_wallet uuid,proof_expires timestamptz
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.review_merchant_synthetic_wallet_change(uuid,uuid,text,text,uuid,uuid,text,uuid,timestamptz) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.review_merchant_synthetic_wallet_change(uuid,uuid,text,text,uuid,uuid,text,uuid,timestamptz) TO scope_runtime;

-- +goose Down
-- Preserve historical ownership, review and financial evidence during recovery.
