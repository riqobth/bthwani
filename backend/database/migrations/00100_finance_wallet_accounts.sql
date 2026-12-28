-- +goose Up
SET LOCAL check_function_bodies = off;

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
REVOKE ALL ON FUNCTION finance.check_synthetic_wallet_proof_freshness() FROM PUBLIC;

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
REVOKE ALL ON FUNCTION finance.lock_synthetic_merchant_wallet_actor(subject uuid) FROM PUBLIC;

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
    SELECT c.person_id INTO actor FROM identity.identity_links l
      JOIN fulfillment.captains c ON c.person_id=l.person_id AND c.active
      WHERE l.provider_subject=$1 AND l.person_id=target FOR SHARE OF l,c;
    IF NOT FOUND THEN RAISE EXCEPTION 'active captain required' USING ERRCODE='42501'; END IF;
    RETURN actor;
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.synthetic_captain_wallet_actor(subject uuid, lock_person boolean) FROM PUBLIC;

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
REVOKE ALL ON FUNCTION finance.synthetic_merchant_wallet_actor(subject uuid) FROM PUBLIC;
