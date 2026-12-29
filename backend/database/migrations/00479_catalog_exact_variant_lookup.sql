-- +goose Up
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.catalogue_page(subject uuid, target_store bigint, term text, after_id bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result jsonb;
BEGIN
 IF (target_store IS NULL AND NOT catalog.is_operator(subject)) OR
    (target_store IS NOT NULL AND NOT catalog.store_access(subject,target_store)) THEN RETURN NULL; END IF;
 IF term IS NULL OR char_length(term)>120 OR after_id IS NULL OR after_id<0 THEN RETURN NULL; END IF;
 -- Exact identity lookup is used when reviewing an interrupted import.
 IF term ~ '^#[1-9][0-9]{0,15}$' THEN
  SELECT coalesce(jsonb_agg(catalog.variant_json(v.id)),'[]'::jsonb) INTO result
  FROM catalog.variants v JOIN catalog.products p ON p.id=v.product_id
  WHERE v.id=substr(term,2)::bigint AND v.id>after_id
   AND (p.scope_store_id IS NULL OR p.scope_store_id=target_store);
  RETURN result;
 END IF;
 SELECT coalesce(jsonb_agg(catalog.variant_json(x.id) ORDER BY x.id),'[]'::jsonb) INTO result
 FROM (SELECT v.id FROM catalog.variants v JOIN catalog.products p ON p.id=v.product_id
 WHERE (p.scope_store_id IS NULL OR p.scope_store_id=target_store) AND v.id>after_id
 AND (term='' OR strpos(lower(p.title||' '||p.brand||' '||v.label),lower(term))>0 OR strpos(lower(p.content->>'nameEn'),lower(term))>0 OR v.gtin=term)
 ORDER BY v.id LIMIT 50) x;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.catalogue_page(subject uuid, target_store bigint, term text, after_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.catalogue_page(subject uuid, target_store bigint, term text, after_id bigint) TO scope_runtime;
