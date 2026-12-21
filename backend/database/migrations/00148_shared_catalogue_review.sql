-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION catalog.review_shared_catalogue(subject uuid,term_title text,term_brand text,term_label text,term_code text,excluded bigint)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE result jsonb;
BEGIN
 IF NOT catalog.shared_operator(subject) THEN RETURN NULL; END IF;
 IF term_title IS NULL OR char_length(term_title) NOT BETWEEN 1 AND 120 OR term_title<>btrim(term_title)
 OR term_brand IS NULL OR char_length(term_brand)>120 OR term_brand<>btrim(term_brand)
 OR term_label IS NULL OR char_length(term_label)>120 OR term_label<>btrim(term_label)
 OR (term_title||term_brand||term_label) ~ '[[:cntrl:]]'
 OR term_code IS NULL OR (term_code<>'' AND NOT catalog.valid_gtin(term_code))
 OR excluded IS NULL OR excluded NOT BETWEEN 0 AND 9007199254740991 THEN RETURN '400'::jsonb; END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('reason',x.reason,'variant',catalog.shared_variant_json(x.id))
  ORDER BY x.priority,x.id),'[]'::jsonb) INTO result
 FROM (
  SELECT v.id,
   CASE WHEN term_code<>'' AND v.gtin=term_code THEN 'gtin'
    WHEN term_label<>'' AND lower(v.label)=lower(term_label) THEN 'variant' ELSE 'product' END AS reason,
   CASE WHEN term_code<>'' AND v.gtin=term_code THEN 0
    WHEN term_label<>'' AND lower(v.label)=lower(term_label) THEN 1 ELSE 2 END AS priority
  FROM catalog.shared_variants v JOIN catalog.shared_products p ON p.id=v.product_id
  WHERE v.id<>excluded AND ((term_code<>'' AND v.gtin=term_code)
   OR (lower(p.title)=lower(term_title) AND lower(p.brand)=lower(term_brand)))
  ORDER BY priority,v.id LIMIT 50
 ) x;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.review_shared_catalogue(uuid,text,text,text,text,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION catalog.review_shared_catalogue(uuid,text,text,text,text,bigint) TO scope_runtime;
-- +goose Down
-- Preserve shared catalogue data during forward recovery.
