-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION finance.captain_synthetic_payout(subject uuid, request_id uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE actor bigint;
BEGIN
  actor:=finance.synthetic_captain_wallet_actor($1,false);
  RETURN (SELECT finance.synthetic_payout_json(p.request_id) FROM finance.synthetic_payouts p
    WHERE p.request_id=$2 AND p.role='captain' AND p.owner_subject=$1 AND p.person_id=actor);
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.captain_synthetic_payout(subject uuid, request_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.captain_synthetic_payout(subject uuid, request_id uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.captain_synthetic_payout_destinations(subject uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE actor bigint; result jsonb;
BEGIN
  actor:=finance.synthetic_captain_wallet_actor($1,false);
  SELECT coalesce(jsonb_agg(jsonb_build_object('provider',v.provider,'walletReference',v.wallet_ref,
    'bindingVersion',v.version) ORDER BY v.provider),'[]'::jsonb) INTO result FROM (
    SELECT DISTINCT ON (w.provider) w.provider,w.wallet_ref,w.version
    FROM finance.synthetic_wallet_versions w WHERE w.role='captain' AND w.person_id=actor
    ORDER BY w.provider,w.version DESC) v;
  RETURN result;
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.captain_synthetic_payout_destinations(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.captain_synthetic_payout_destinations(subject uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.captain_synthetic_payouts(subject uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE actor bigint; result jsonb;
BEGIN
  actor:=finance.synthetic_captain_wallet_actor($1,false);
  SELECT coalesce(jsonb_agg(finance.synthetic_payout_json(q.request_id) ORDER BY q.created_at DESC,q.request_id DESC),
    '[]'::jsonb) INTO result FROM (
    SELECT request_id,created_at FROM finance.synthetic_all_payout_receipts
    WHERE owner_subject=$1 AND role='captain' AND person_id=actor AND status IN ('pending','approved')
    UNION ALL
    (SELECT request_id,created_at FROM finance.synthetic_all_payout_receipts
     WHERE owner_subject=$1 AND role='captain' AND person_id=actor AND status IN ('confirmed','failed','rejected')
     ORDER BY created_at DESC,request_id DESC LIMIT 50)
  ) q;
  RETURN result;
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.captain_synthetic_payouts(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.captain_synthetic_payouts(subject uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.list_captain_synthetic_payouts(operator_subject uuid) RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
  SELECT finance.payouts_for_role($1,'captain');
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.list_captain_synthetic_payouts(operator_subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.list_captain_synthetic_payouts(operator_subject uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.list_synthetic_payouts(operator_subject uuid) RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
  SELECT finance.payouts_for_role($1,'merchant');
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.list_synthetic_payouts(operator_subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.list_synthetic_payouts(operator_subject uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.merchant_synthetic_payout(subject uuid, request_id uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE actor record;
BEGIN
  SELECT * INTO actor FROM finance.synthetic_merchant_wallet_actor($1);
  RETURN (SELECT finance.synthetic_payout_json(p.request_id) FROM finance.synthetic_payouts p
    WHERE p.request_id=$2 AND p.role='merchant' AND p.owner_subject=$1 AND p.merchant_id=actor.merchant_id AND p.person_id=actor.person_id);
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.merchant_synthetic_payout(subject uuid, request_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.merchant_synthetic_payout(subject uuid, request_id uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.merchant_synthetic_payout_destinations(subject uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE actor record; result jsonb;
BEGIN
  SELECT * INTO actor FROM finance.synthetic_merchant_wallet_actor($1);
  SELECT coalesce(jsonb_agg(jsonb_build_object('provider',v.provider,'walletReference',v.wallet_ref,
      'bindingVersion',v.version) ORDER BY v.provider),'[]'::jsonb) INTO result
  FROM (
    SELECT DISTINCT ON (w.provider) w.provider,w.wallet_ref,w.version
    FROM finance.synthetic_wallet_versions w
    WHERE w.role='merchant' AND w.merchant_id=actor.merchant_id AND w.person_id=actor.person_id
    ORDER BY w.provider,w.version DESC
  ) v;
  RETURN result;
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.merchant_synthetic_payout_destinations(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.merchant_synthetic_payout_destinations(subject uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.merchant_synthetic_payouts(subject uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE actor record; result jsonb;
BEGIN
  SELECT * INTO actor FROM finance.synthetic_merchant_wallet_actor($1);
  SELECT coalesce(jsonb_agg(finance.synthetic_payout_json(q.request_id) ORDER BY q.created_at DESC,q.request_id DESC),'[]'::jsonb)
    INTO result FROM (
      SELECT request_id,created_at FROM finance.synthetic_all_payout_receipts
      WHERE role='merchant' AND owner_subject=$1 AND merchant_id=actor.merchant_id AND person_id=actor.person_id
        AND status IN ('pending','approved')
      UNION ALL
      (SELECT request_id,created_at FROM finance.synthetic_all_payout_receipts
       WHERE role='merchant' AND owner_subject=$1 AND merchant_id=actor.merchant_id AND person_id=actor.person_id
         AND status IN ('confirmed','failed','rejected') ORDER BY created_at DESC,request_id DESC LIMIT 50)
    ) q;
  RETURN result;
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.merchant_synthetic_payouts(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.merchant_synthetic_payouts(subject uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.operator_captain_synthetic_payout(operator_subject uuid, request_id uuid) RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
  SELECT finance.payout_for_role($1,$2,'captain');
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.operator_captain_synthetic_payout(operator_subject uuid, request_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.operator_captain_synthetic_payout(operator_subject uuid, request_id uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.operator_synthetic_payout(operator_subject uuid, request_id uuid) RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
  SELECT finance.payout_for_role($1,$2,'merchant');
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.operator_synthetic_payout(operator_subject uuid, request_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.operator_synthetic_payout(operator_subject uuid, request_id uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.payout_for_role(operator_subject uuid, request_id uuid, role_name text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
BEGIN
  PERFORM finance.synthetic_payout_reviewer_person($1);
  RETURN (SELECT finance.synthetic_payout_json(p.request_id) FROM finance.synthetic_all_payouts p WHERE p.request_id=$2 AND p.role=$3);
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.payout_for_role(operator_subject uuid, request_id uuid, role_name text) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.payouts_for_role(operator_subject uuid, role_name text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE result jsonb;
BEGIN
  PERFORM finance.synthetic_payout_reviewer_person($1);
  SELECT coalesce(jsonb_agg(finance.synthetic_payout_json(q.request_id) ORDER BY q.created_at DESC,q.request_id DESC),'[]'::jsonb)
    INTO result FROM (
      SELECT request_id,created_at FROM finance.synthetic_all_payout_receipts WHERE role=$2 AND status IN ('pending','approved')
      UNION ALL
      (SELECT request_id,created_at FROM finance.synthetic_all_payout_receipts
       WHERE role=$2 AND status IN ('confirmed','failed','rejected') ORDER BY created_at DESC,request_id DESC LIMIT 50)
    ) q;
  RETURN result;
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.payouts_for_role(operator_subject uuid, role_name text) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.synthetic_payout_json(target uuid) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
 SELECT jsonb_build_object('requestId',p.request_id,'personId',p.person_id,
   'provider',p.provider,'walletReference',p.wallet_ref,'bindingVersion',p.binding_version,
   'currency',p.currency,'amountMinor',p.amount,'status',p.status,'reason',coalesce(p.reason,''),
   'holdEntryId',p.hold_entry_id,'settlementEntryId',p.settlement_entry_id,'reviewedAt',p.reviewed_at)
   || CASE WHEN p.role='merchant' THEN jsonb_build_object('merchantId',p.merchant_id)
           ELSE jsonb_build_object('captainId',p.captain_id) END
 FROM finance.synthetic_all_payout_receipts p WHERE p.request_id=$1;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.synthetic_payout_json(target uuid) FROM PUBLIC;
