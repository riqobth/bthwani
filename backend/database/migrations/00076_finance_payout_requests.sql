-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION finance.cancel_captain_synthetic_payout(subject uuid, request_id uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE actor bigint; p finance.synthetic_payouts%ROWTYPE; c finance.synthetic_payout_cancellations%ROWTYPE;
BEGIN
  IF $2 IS NULL OR $2='00000000-0000-0000-0000-000000000000' THEN
    RAISE EXCEPTION 'invalid payout request' USING ERRCODE='22023'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('finance:synthetic-payout:'||$2::text,0));
  actor:=finance.synthetic_captain_wallet_actor($1,true);
  SELECT * INTO p FROM finance.synthetic_payouts x WHERE x.request_id=$2;
  IF FOUND THEN
    IF p.role<>'captain' OR p.owner_subject<>$1 OR p.person_id<>actor THEN
      RAISE EXCEPTION 'payout request unavailable' USING ERRCODE='42501'; END IF;
    RETURN finance.synthetic_payout_json($2);
  END IF;
  SELECT * INTO c FROM finance.synthetic_payout_cancellations x WHERE x.request_id=$2;
  IF FOUND THEN
    IF c.role<>'captain' OR c.owner_subject<>$1 OR c.person_id<>actor THEN
      RAISE EXCEPTION 'payout request unavailable' USING ERRCODE='42501'; END IF;
    RETURN 'null'::jsonb;
  END IF;
  INSERT INTO finance.synthetic_payout_cancellations(request_id,role,owner_subject,person_id)
    VALUES($2,'captain',$1,actor);
  RETURN 'null'::jsonb;
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.cancel_captain_synthetic_payout(subject uuid, request_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.cancel_captain_synthetic_payout(subject uuid, request_id uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.cancel_merchant_synthetic_payout(subject uuid, request_id uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE actor record; p finance.synthetic_payouts%ROWTYPE; c finance.synthetic_payout_cancellations%ROWTYPE;
BEGIN
  IF $2 IS NULL OR $2='00000000-0000-0000-0000-000000000000' THEN
    RAISE EXCEPTION 'invalid payout request' USING ERRCODE='22023'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('finance:synthetic-payout:'||$2::text,0));
  SELECT * INTO actor FROM finance.lock_synthetic_merchant_wallet_actor($1);
  SELECT x.* INTO p FROM finance.synthetic_payouts x WHERE x.request_id=$2;
  IF FOUND THEN
    IF p.role<>'merchant' OR p.owner_subject<>$1 OR p.merchant_id<>actor.merchant_id OR p.person_id<>actor.person_id THEN
      RAISE EXCEPTION 'payout request unavailable' USING ERRCODE='42501'; END IF;
    RETURN finance.synthetic_payout_json($2);
  END IF;
  SELECT x.* INTO c FROM finance.synthetic_payout_cancellations x WHERE x.request_id=$2;
  IF FOUND THEN
    IF c.role<>'merchant' OR c.owner_subject<>$1 OR c.merchant_id<>actor.merchant_id OR c.person_id<>actor.person_id THEN
      RAISE EXCEPTION 'payout request unavailable' USING ERRCODE='42501'; END IF;
    RETURN 'null'::jsonb;
  END IF;
  INSERT INTO finance.synthetic_payout_cancellations(request_id,role,owner_subject,person_id,merchant_id)
    VALUES($2,'merchant',$1,actor.person_id,actor.merchant_id);
  RETURN 'null'::jsonb;
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.cancel_merchant_synthetic_payout(subject uuid, request_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.cancel_merchant_synthetic_payout(subject uuid, request_id uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.request_captain_synthetic_payout(subject uuid, request_id uuid, provider text, currency text, amount bigint, binding_version bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE actor bigint; prior finance.synthetic_payouts%ROWTYPE;
  canceled finance.synthetic_payout_cancellations%ROWTYPE; v bigint; wallet uuid; entry bigint;
BEGIN
  IF $2 IS NULL OR $2='00000000-0000-0000-0000-000000000000' OR $3 IS NULL
     OR $3 NOT IN ('synthetic-a','synthetic-b') OR $4 IS NULL OR $4 !~ '^[A-Z]{3}$'
     OR $5 IS NULL OR $5 NOT BETWEEN 1 AND 9007199254740991 OR $6 IS NULL OR $6 NOT BETWEEN 0 AND 9007199254740991
  THEN RAISE EXCEPTION 'invalid payout request' USING ERRCODE='22023'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('finance:synthetic-payout:'||$2::text,0));
  actor:=finance.synthetic_captain_wallet_actor($1,true);
  SELECT * INTO prior FROM finance.synthetic_payouts p WHERE p.request_id=$2;
  IF FOUND THEN
    IF prior.role<>'captain' OR prior.owner_subject<>$1 OR prior.person_id<>actor THEN
      RAISE EXCEPTION 'payout request unavailable' USING ERRCODE='42501'; END IF;
    IF prior.provider<>$3 OR prior.currency<>$4 OR prior.amount<>$5 OR prior.binding_version<>$6 THEN
      RAISE EXCEPTION 'conflicting payout request' USING ERRCODE='23505'; END IF;
    RETURN finance.synthetic_payout_json($2);
  END IF;
  SELECT * INTO canceled FROM finance.synthetic_payout_cancellations c WHERE c.request_id=$2;
  IF FOUND THEN
    IF canceled.role<>'captain' OR canceled.owner_subject<>$1 OR canceled.person_id<>actor THEN
      RAISE EXCEPTION 'payout request unavailable' USING ERRCODE='42501'; END IF;
    RAISE EXCEPTION 'payout request canceled' USING ERRCODE='23505';
  END IF;
  SELECT w.version,w.wallet_ref INTO v,wallet FROM finance.synthetic_wallet_versions w
    WHERE w.role='captain' AND w.person_id=actor AND w.provider=$3 ORDER BY w.version DESC LIMIT 1;
  IF NOT FOUND THEN RAISE EXCEPTION 'approved captain wallet required' USING ERRCODE='22023'; END IF;
  IF v<>$6 THEN RAISE EXCEPTION 'captain wallet version changed' USING ERRCODE='23505'; END IF;
  entry:=finance.payout_post($2,'captain',actor,$4,$5,'hold');
  INSERT INTO finance.synthetic_payouts(request_id,role,owner_subject,person_id,provider,wallet_ref,
    binding_version,currency,amount,hold_entry_id) VALUES($2,'captain',$1,actor,$3,wallet,v,$4,$5,entry);
  RETURN finance.synthetic_payout_json($2);
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.request_captain_synthetic_payout(subject uuid, request_id uuid, provider text, currency text, amount bigint, binding_version bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.request_captain_synthetic_payout(subject uuid, request_id uuid, provider text, currency text, amount bigint, binding_version bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.request_merchant_synthetic_payout(subject uuid, request_id uuid, provider text, currency text, amount bigint, binding_version bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE actor record; prior finance.synthetic_payouts%ROWTYPE;
  canceled finance.synthetic_payout_cancellations%ROWTYPE; version_id bigint; wallet uuid; entry bigint;
BEGIN
  IF $2 IS NULL OR $2='00000000-0000-0000-0000-000000000000' OR $3 IS NULL
     OR $3 NOT IN ('synthetic-a','synthetic-b') OR $4 IS NULL OR $4 !~ '^[A-Z]{3}$'
     OR $5 IS NULL OR $5 NOT BETWEEN 1 AND 9007199254740991 OR $6 IS NULL OR $6 NOT BETWEEN 0 AND 9007199254740991 THEN
    RAISE EXCEPTION 'invalid payout request' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('finance:synthetic-payout:'||$2::text,0));
  SELECT * INTO actor FROM finance.lock_synthetic_merchant_wallet_actor($1);
  SELECT p.* INTO prior FROM finance.synthetic_payouts p WHERE p.request_id=$2;
  IF FOUND THEN
    IF prior.role<>'merchant' OR prior.owner_subject<>$1 OR prior.merchant_id<>actor.merchant_id OR prior.person_id<>actor.person_id THEN
      RAISE EXCEPTION 'payout request unavailable' USING ERRCODE='42501'; END IF;
    IF prior.provider<>$3 OR prior.currency<>$4 OR prior.amount<>$5 OR prior.binding_version<>$6 THEN
      RAISE EXCEPTION 'conflicting payout request' USING ERRCODE='23505'; END IF;
    RETURN finance.synthetic_payout_json($2);
  END IF;
  SELECT c.* INTO canceled FROM finance.synthetic_payout_cancellations c WHERE c.request_id=$2;
  IF FOUND THEN
    IF canceled.role<>'merchant' OR canceled.owner_subject<>$1 OR canceled.merchant_id<>actor.merchant_id OR canceled.person_id<>actor.person_id THEN
      RAISE EXCEPTION 'payout request unavailable' USING ERRCODE='42501'; END IF;
    RAISE EXCEPTION 'payout request canceled' USING ERRCODE='23505';
  END IF;
  SELECT v.version,v.wallet_ref INTO version_id,wallet FROM finance.synthetic_wallet_versions v
    WHERE v.role='merchant' AND v.merchant_id=actor.merchant_id AND v.person_id=actor.person_id AND v.provider=$3
    ORDER BY v.version DESC LIMIT 1;
  IF NOT FOUND THEN RAISE EXCEPTION 'approved merchant wallet required' USING ERRCODE='22023'; END IF;
  IF version_id<>$6 THEN RAISE EXCEPTION 'merchant wallet version changed' USING ERRCODE='23505'; END IF;
  entry:=finance.synthetic_payout_post($2,actor.merchant_id,$4,$5,'hold');
  INSERT INTO finance.synthetic_payouts
    (request_id,role,owner_subject,person_id,merchant_id,provider,wallet_ref,binding_version,currency,amount,hold_entry_id)
    VALUES($2,'merchant',$1,actor.person_id,actor.merchant_id,$3,wallet,version_id,$4,$5,entry);
  RETURN finance.synthetic_payout_json($2);
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.request_merchant_synthetic_payout(subject uuid, request_id uuid, provider text, currency text, amount bigint, binding_version bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.request_merchant_synthetic_payout(subject uuid, request_id uuid, provider text, currency text, amount bigint, binding_version bigint) TO scope_runtime;
