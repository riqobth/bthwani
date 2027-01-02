-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION merchants.setup_categories(subject uuid) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF NOT EXISTS(SELECT FROM identity.identity_links l JOIN merchants.merchants m ON m.person_id=l.person_id
  WHERE l.provider_subject=subject AND m.state='active') THEN RETURN NULL; END IF;
 RETURN coalesce((SELECT jsonb_agg(merchants.discovery_category_json(c) ORDER BY c.sort_order,c.id)
  FROM merchants.discovery_categories c WHERE c.active AND c.destination IN ('stores','reservations')
   AND (c.parent_id IS NULL OR EXISTS(SELECT FROM merchants.discovery_categories p WHERE p.id=c.parent_id AND p.active))), '[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.setup_categories(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.setup_categories(subject uuid) TO scope_runtime;
