-- +goose Up
-- Public discovery serves Store categories and independent shopping services.
-- Reservation categories stay available to authenticated Operator management.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION merchants.discovery_category_page(subject uuid, include_inactive boolean) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF include_inactive AND NOT EXISTS(SELECT FROM operators.operators o JOIN identity.identity_links l
  ON l.person_id=o.person_id WHERE l.provider_subject=subject AND o.state='active') THEN RETURN NULL; END IF;
 RETURN coalesce((SELECT jsonb_agg(merchants.discovery_category_json(c) ORDER BY c.sort_order,c.id)
  FROM merchants.discovery_categories c
  WHERE (include_inactive OR c.active)
    AND (include_inactive OR c.destination<>'reservations')),'[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.discovery_category_page(subject uuid, include_inactive boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.discovery_category_page(subject uuid, include_inactive boolean) TO scope_runtime;
