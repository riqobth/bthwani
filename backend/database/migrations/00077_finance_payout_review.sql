-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION finance.review_captain_synthetic_payout(operator_subject uuid, request_id uuid, decision text, reason text) RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
  SELECT finance.review_payout_for_role($1,$2,$3,$4,'captain');
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.review_captain_synthetic_payout(operator_subject uuid, request_id uuid, decision text, reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.review_captain_synthetic_payout(operator_subject uuid, request_id uuid, decision text, reason text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.review_payout_for_role(operator_subject uuid, request_id uuid, decision text, reason text, role_name text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE reviewer bigint; p finance.synthetic_all_payouts%ROWTYPE;
  prior finance.synthetic_payout_reviews%ROWTYPE; actor record; release_id bigint;
BEGIN
  reviewer:=finance.synthetic_payout_reviewer_person($1);
  IF $2 IS NULL OR $2='00000000-0000-0000-0000-000000000000' OR $3 IS NULL OR $3 NOT IN ('approved','rejected')
     OR $4 IS NULL OR char_length($4) NOT BETWEEN 1 AND 500 OR $4<>btrim($4) OR $4 ~ '[[:cntrl:]]' THEN
    RAISE EXCEPTION 'invalid payout review' USING ERRCODE='22023'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('finance:synthetic-payout:'||$2::text,0));
  SELECT x.* INTO p FROM finance.synthetic_all_payouts x WHERE x.request_id=$2 AND x.role=$5;
  IF NOT FOUND THEN RETURN NULL; END IF;
  IF reviewer=p.person_id THEN RAISE EXCEPTION 'self review forbidden' USING ERRCODE='42501'; END IF;
  PERFORM 1 FROM identity.people WHERE id=p.person_id FOR NO KEY UPDATE;
  SELECT r.* INTO prior FROM finance.synthetic_payout_reviews r WHERE r.request_id=$2;
  IF FOUND THEN
    IF prior.decision<>$3 OR prior.reason<>$4 THEN RAISE EXCEPTION 'conflicting payout review' USING ERRCODE='23505'; END IF;
    RETURN finance.synthetic_payout_json($2);
  END IF;
  IF $3='approved' THEN
    IF p.role='merchant' THEN
      SELECT * INTO actor FROM finance.lock_synthetic_merchant_wallet_actor(p.owner_subject);
      IF actor.person_id<>p.person_id OR actor.merchant_id<>p.merchant_id THEN
        RAISE EXCEPTION 'merchant ownership changed' USING ERRCODE='23505'; END IF;
    ELSE
      IF finance.synthetic_captain_wallet_actor(p.owner_subject,true)<>p.person_id THEN
        RAISE EXCEPTION 'captain ownership changed' USING ERRCODE='23505'; END IF;
    END IF;
  ELSE
    release_id:=finance.payout_post($2,p.role,(CASE WHEN p.role='merchant' THEN p.merchant_id ELSE p.captain_id END),p.currency,p.amount,'release');
  END IF;
  INSERT INTO finance.synthetic_payout_reviews(request_id,reviewer_person_id,decision,reason,release_entry_id)
    VALUES($2,reviewer,$3,$4,release_id);
  RETURN finance.synthetic_payout_json($2);
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.review_payout_for_role(operator_subject uuid, request_id uuid, decision text, reason text, role_name text) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.review_synthetic_payout(operator_subject uuid, request_id uuid, decision text, reason text) RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
  SELECT finance.review_payout_for_role($1,$2,$3,$4,'merchant');
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.review_synthetic_payout(operator_subject uuid, request_id uuid, decision text, reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.review_synthetic_payout(operator_subject uuid, request_id uuid, decision text, reason text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.synthetic_payout_reviewer_person(subject uuid) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE actor bigint;
BEGIN
  SELECT o.person_id INTO actor FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active'
    JOIN finance.synthetic_payout_reviewers g ON g.person_id=o.person_id AND g.enabled
    WHERE l.provider_subject=$1 FOR SHARE OF l,o,g;
  IF NOT FOUND THEN RAISE EXCEPTION 'payout authority required' USING ERRCODE='42501'; END IF;
  RETURN actor;
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.synthetic_payout_reviewer_person(subject uuid) FROM PUBLIC;
