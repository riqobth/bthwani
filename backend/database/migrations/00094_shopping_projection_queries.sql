-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION shopping.customer_request_with_destination_by_key(subject uuid, target_key uuid) RETURNS SETOF shopping.customer_request_projection
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT p.* FROM shopping.customer_request_projection p JOIN shopping.requests r ON r.id=p.id
 JOIN identity.identity_links l ON l.person_id=r.customer_person_id
 WHERE l.provider_subject=subject AND r.creation_key=target_key;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION shopping.customer_request_with_destination_by_key(subject uuid, target_key uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.customer_request_with_destination_by_key(subject uuid, target_key uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION shopping.list_customer_requests_with_destination(subject uuid, before_id bigint DEFAULT NULL::bigint) RETURNS SETOF shopping.customer_request_projection
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT p.* FROM shopping.customer_request_projection p JOIN shopping.requests r ON r.id=p.id
 JOIN identity.identity_links l ON l.person_id=r.customer_person_id
 WHERE l.provider_subject=subject AND (before_id IS NULL OR p.id<before_id) ORDER BY p.id DESC LIMIT 50;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION shopping.list_customer_requests_with_destination(subject uuid, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.list_customer_requests_with_destination(subject uuid, before_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION shopping.list_hub_requests(subject uuid, before_id bigint DEFAULT NULL::bigint) RETURNS SETOF shopping.hub_request_projection
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF NOT shopping.has_grant(subject,'hub_receive') THEN
  RAISE EXCEPTION 'Shopping hub access denied' USING ERRCODE='42501'; END IF;
 RETURN QUERY SELECT p.* FROM shopping.hub_request_projection p
 WHERE p.state IN ('purchased','received_hub','grouped_assigned','delivered')
  AND (p.state='purchased' OR p.received_at IS NOT NULL) AND (before_id IS NULL OR p.id<before_id)
 ORDER BY p.id DESC LIMIT 50;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION shopping.list_hub_requests(subject uuid, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.list_hub_requests(subject uuid, before_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION shopping.list_operator_requests(subject uuid, before_id bigint DEFAULT NULL::bigint) RETURNS SETOF shopping.request_projection
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
 sourcing boolean:=shopping.has_grant(subject,'sourcing_manage');
 receiving boolean:=shopping.has_grant(subject,'hub_receive');
 assigning boolean:=shopping.has_grant(subject,'group_assign');
BEGIN
 IF NOT (sourcing OR receiving OR assigning) THEN
  RAISE EXCEPTION 'Shopping access denied' USING ERRCODE='42501'; END IF;
 RETURN QUERY SELECT p.* FROM shopping.request_projection p WHERE (before_id IS NULL OR p.id<before_id) AND (
  (sourcing AND p.state IN ('draft','quoted','accepted','purchasing','purchase_unknown','purchased','legacy_hub_unverified'))
  OR (receiving AND p.state IN ('purchased','received_hub','legacy_hub_unverified'))
  OR (assigning AND p.state IN ('received_hub','grouped_assigned','delivered','legacy_hub_unverified'))
 ) ORDER BY p.id DESC LIMIT 50;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION shopping.list_operator_requests(subject uuid, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.list_operator_requests(subject uuid, before_id bigint) TO scope_runtime;
