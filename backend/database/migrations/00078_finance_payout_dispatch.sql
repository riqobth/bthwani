-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION finance.apply_captain_synthetic_payout_result(operator_subject uuid, request_id uuid, provider text, wallet_ref uuid, owner_subject uuid, currency text, amount bigint, status text) RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
  SELECT finance.apply_payout_result_for_role($1,$2,$3,$4,$5,$6,$7,$8,'captain');
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.apply_captain_synthetic_payout_result(operator_subject uuid, request_id uuid, provider text, wallet_ref uuid, owner_subject uuid, currency text, amount bigint, status text) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.apply_captain_synthetic_payout_result(operator_subject uuid, request_id uuid, provider text, wallet_ref uuid, owner_subject uuid, currency text, amount bigint, status text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.apply_payout_result_for_role(operator_subject uuid, request_id uuid, provider text, wallet_ref uuid, owner_subject uuid, currency text, amount bigint, status text, role_name text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE reviewer bigint; p finance.synthetic_all_payouts%ROWTYPE; current_status text; entry bigint;
BEGIN
  reviewer:=finance.synthetic_payout_reviewer_person($1);
  IF $2 IS NULL OR $2='00000000-0000-0000-0000-000000000000' OR $3 IS NULL OR $3 NOT IN ('synthetic-a','synthetic-b')
     OR $4 IS NULL OR $5 IS NULL OR $6 IS NULL OR $6 !~ '^[A-Z]{3}$'
     OR $7 IS NULL OR $7 NOT BETWEEN 1 AND 9007199254740991 OR $8 IS NULL OR $8 NOT IN ('pending','confirmed','failed') THEN
    RAISE EXCEPTION 'invalid payout evidence' USING ERRCODE='22023'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('finance:synthetic-payout:'||$2::text,0));
  SELECT x.* INTO p FROM finance.synthetic_all_payouts x WHERE x.request_id=$2 AND x.role=$9;
  IF NOT FOUND THEN RETURN NULL; END IF;
  IF reviewer=p.person_id THEN RAISE EXCEPTION 'self review forbidden' USING ERRCODE='42501'; END IF;
  IF p.provider<>$3 OR p.wallet_ref<>$4 OR p.owner_subject<>$5 OR p.currency<>$6 OR p.amount<>$7 THEN
    RAISE EXCEPTION 'conflicting payout evidence' USING ERRCODE='23505'; END IF;
  SELECT r.status INTO current_status FROM finance.synthetic_all_payout_receipts r WHERE r.request_id=$2;
  IF current_status IN ('confirmed','failed') THEN
    IF current_status<>$8 THEN RAISE EXCEPTION 'conflicting terminal payout' USING ERRCODE='23505'; END IF;
    RETURN finance.synthetic_payout_json($2);
  END IF;
  IF current_status<>'approved' THEN RAISE EXCEPTION 'payout is not approved' USING ERRCODE='23505'; END IF;
  PERFORM 1 FROM identity.people WHERE id=p.person_id FOR NO KEY UPDATE;
  IF $8='confirmed' THEN entry:=finance.payout_post($2,p.role,(CASE WHEN p.role='merchant' THEN p.merchant_id ELSE p.captain_id END),p.currency,p.amount,'settle');
  ELSIF $8='failed' THEN entry:=finance.payout_post($2,p.role,(CASE WHEN p.role='merchant' THEN p.merchant_id ELSE p.captain_id END),p.currency,p.amount,'release');
  END IF;
  INSERT INTO finance.synthetic_payout_results(request_id,status,reviewer_person_id,settlement_entry_id)
    VALUES($2,$8,reviewer,entry) ON CONFLICT DO NOTHING;
  RETURN finance.synthetic_payout_json($2);
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.apply_payout_result_for_role(operator_subject uuid, request_id uuid, provider text, wallet_ref uuid, owner_subject uuid, currency text, amount bigint, status text, role_name text) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.apply_synthetic_payout_result(operator_subject uuid, request_id uuid, provider text, wallet_ref uuid, owner_subject uuid, currency text, amount bigint, status text) RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
  SELECT finance.apply_payout_result_for_role($1,$2,$3,$4,$5,$6,$7,$8,'merchant');
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.apply_synthetic_payout_result(operator_subject uuid, request_id uuid, provider text, wallet_ref uuid, owner_subject uuid, currency text, amount bigint, status text) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.apply_synthetic_payout_result(operator_subject uuid, request_id uuid, provider text, wallet_ref uuid, owner_subject uuid, currency text, amount bigint, status text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.captain_synthetic_payout_dispatch(operator_subject uuid, request_id uuid) RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
  SELECT finance.payout_dispatch_for_role($1,$2,'captain');
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.captain_synthetic_payout_dispatch(operator_subject uuid, request_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.captain_synthetic_payout_dispatch(operator_subject uuid, request_id uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.payout_dispatch_for_role(operator_subject uuid, request_id uuid, role_name text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE result jsonb; reviewer bigint; beneficiary bigint;
BEGIN
  reviewer:=finance.synthetic_payout_reviewer_person($1);
  SELECT p.person_id INTO beneficiary FROM finance.synthetic_all_payouts p WHERE p.request_id=$2 AND p.role=$3;
  IF FOUND AND reviewer=beneficiary THEN RAISE EXCEPTION 'self review forbidden' USING ERRCODE='42501'; END IF;
  SELECT jsonb_build_object('requestId',p.request_id,'ownerSubject',p.owner_subject,'provider',p.provider,
    'walletReference',p.wallet_ref,'currency',p.currency,'amountMinor',p.amount,'status',p.status)
    INTO result FROM finance.synthetic_all_payout_receipts p WHERE p.request_id=$2 AND p.role=$3;
  RETURN result;
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.payout_dispatch_for_role(operator_subject uuid, request_id uuid, role_name text) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.synthetic_payout_dispatch(operator_subject uuid, request_id uuid) RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
  SELECT finance.payout_dispatch_for_role($1,$2,'merchant');
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.synthetic_payout_dispatch(operator_subject uuid, request_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.synthetic_payout_dispatch(operator_subject uuid, request_id uuid) TO scope_runtime;
