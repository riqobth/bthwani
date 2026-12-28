-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION finance.captain_synthetic_wallet_change(subject uuid, request_id uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE actor bigint;
BEGIN
    actor:=finance.synthetic_captain_wallet_actor($1,false);
    RETURN (SELECT finance.synthetic_captain_wallet_change_json(r.request_id)
      FROM finance.synthetic_wallet_change_requests r
      WHERE r.role='captain' AND r.request_id=$2 AND r.subject=$1 AND r.person_id=actor);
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
      FROM finance.synthetic_wallet_change_requests r
      LEFT JOIN finance.synthetic_wallet_change_decisions d ON d.request_id=r.request_id
      WHERE r.role='captain' AND r.subject=$1 AND r.person_id=actor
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
    WHERE r.role='customer' AND l.provider_subject=$1 AND r.request_id=$2 AND r.subject=$1;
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
      WHERE r.role='customer' AND l.provider_subject=$1 AND r.subject=$1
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
    FROM finance.synthetic_wallet_change_requests r WHERE r.role='captain' AND NOT EXISTS
      (SELECT FROM finance.synthetic_wallet_change_decisions d WHERE d.request_id=r.request_id);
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
    FROM finance.synthetic_wallet_change_requests r WHERE r.role='merchant' AND NOT EXISTS
      (SELECT FROM finance.synthetic_wallet_change_decisions d WHERE d.request_id=r.request_id);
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
    WHERE r.role='customer' AND NOT EXISTS (SELECT FROM finance.synthetic_wallet_change_decisions d WHERE d.request_id=r.request_id);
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
      FROM finance.synthetic_wallet_change_requests r
      WHERE r.role='merchant' AND r.request_id=$2 AND r.subject=$1 AND r.person_id=actor.person_id AND r.merchant_id=actor.merchant_id);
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
      FROM finance.synthetic_wallet_change_requests r
      LEFT JOIN finance.synthetic_wallet_change_decisions d ON d.request_id=r.request_id
      WHERE r.role='merchant' AND r.subject=$1 AND r.person_id=actor.person_id AND r.merchant_id=actor.merchant_id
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
CREATE FUNCTION finance.synthetic_captain_wallet_change_json(target uuid) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
    SELECT jsonb_build_object('requestId',r.request_id,'personId',r.person_id,
      'provider',r.provider,'walletReference',r.wallet_ref,'status',coalesce(d.decision,'pending'),
      'reason',coalesce(d.reason,''),'expectedVersion',r.expected_version,'version',v.version,'reviewedAt',d.reviewed_at)
    FROM finance.synthetic_wallet_change_requests r
    LEFT JOIN finance.synthetic_wallet_change_decisions d USING(request_id)
    LEFT JOIN finance.synthetic_wallet_versions v USING(request_id)
    WHERE r.role='captain' AND r.request_id=$1;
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
    FROM finance.synthetic_wallet_change_requests r
    LEFT JOIN finance.synthetic_wallet_change_decisions d USING(request_id)
    LEFT JOIN finance.synthetic_wallet_versions v USING(request_id)
    WHERE r.role='merchant' AND r.request_id=$1;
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
    LEFT JOIN finance.synthetic_wallet_versions v USING(request_id)
    WHERE r.role='customer' AND r.request_id=$1;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.synthetic_wallet_change_json(target uuid) FROM PUBLIC;
