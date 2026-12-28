-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION catalog.marketplace_category_offers(category bigint, page_offset bigint) RETURNS jsonb
    LANGUAGE sql STABLE STRICT SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 WITH RECURSIVE subtree AS (
  SELECT id FROM catalog.product_categories WHERE id=category AND active
  UNION ALL SELECT c.id FROM catalog.product_categories c JOIN subtree t ON c.parent_id=t.id WHERE c.active
 ), matches AS MATERIALIZED (
  SELECT i.id,i.store_id FROM merchants.discoverable_stores store
  JOIN catalog.store_items i ON i.store_id=store.id AND i.available
  JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
  JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
  JOIN catalog.products p ON p.id=v.product_id AND p.store_id=v.store_id
  JOIN catalog.shared_variants sv ON sv.id=p.shared_variant_id
  JOIN catalog.shared_products sp ON sp.id=sv.product_id JOIN subtree t ON t.id=sp.category_id
  WHERE page_offset BETWEEN 0 AND 1000
    AND NOT EXISTS(SELECT FROM inventory.variable_sale_units m WHERE m.stock_id=i.stock_id)
 ), entries AS (
  SELECT x.id,x.store_id,entry.offer FROM matches x
  CROSS JOIN LATERAL jsonb_array_elements(catalog.public_catalogue_selection(x.store_id,0,ARRAY[x.id])) entry(offer)
  ORDER BY x.id LIMIT 24 OFFSET greatest(0,least(page_offset,1000))
 )
 SELECT coalesce(jsonb_agg(offer ORDER BY id),'[]'::jsonb) FROM entries;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.marketplace_category_offers(category bigint, page_offset bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.marketplace_category_offers(category bigint, page_offset bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.product_category_page(subject uuid, after_id bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF NOT catalog.shared_operator(subject) THEN RETURN NULL; END IF;
 IF after_id IS NULL OR after_id<0 THEN RETURN '400'::jsonb; END IF;
 RETURN coalesce((SELECT jsonb_agg(catalog.category_json(c) ORDER BY c.id)
 FROM (SELECT * FROM catalog.product_categories WHERE id>after_id ORDER BY id LIMIT 100) c),'[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.product_category_page(subject uuid, after_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.product_category_page(subject uuid, after_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.public_offer_category(shared_variant bigint) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('id',c.id,'nameAr',c.name_ar,'nameEn',c.name_en,'aliases',c.aliases,
  'parentId',c.parent_id,'sortOrder',c.sort_order,'icon',c.icon)
 FROM catalog.shared_variants v JOIN catalog.shared_products p ON p.id=v.product_id
 JOIN catalog.product_categories c ON c.id=p.category_id AND c.active WHERE v.id=shared_variant;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.public_offer_category(shared_variant bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION catalog.public_product_categories(after_id bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT coalesce(jsonb_agg(catalog.category_json(c)-'revision'-'active' ORDER BY c.id),'[]'::jsonb)
 FROM (SELECT * FROM catalog.product_categories WHERE active AND id>after_id ORDER BY id LIMIT 100) c
 WHERE after_id BETWEEN 0 AND 9007199254740991;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.public_product_categories(after_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.public_product_categories(after_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.suggest_product_categories(subject uuid, target_store bigint, titles jsonb) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE title jsonb; normalized text; result jsonb:='[]'; matches jsonb;
BEGIN
 IF NOT catalog.shared_store_access(subject,target_store) THEN RETURN NULL; END IF;
 IF titles IS NULL OR jsonb_typeof(titles)<>'array' THEN RETURN '400'::jsonb; END IF;
 IF jsonb_array_length(titles) NOT BETWEEN 1 AND 100 THEN RETURN '400'::jsonb; END IF;
 FOR title IN SELECT value FROM jsonb_array_elements(titles) LOOP
  IF jsonb_typeof(title)<>'string' OR char_length(title#>>'{}') NOT BETWEEN 1 AND 120
   OR title#>>'{}' ~ '[[:cntrl:]]' THEN RETURN '400'::jsonb; END IF;
  normalized:=catalog.category_term(title#>>'{}');
  SELECT coalesce(jsonb_agg(jsonb_build_object('id',x.id,'nameAr',x.name_ar,'nameEn',x.name_en)
    ORDER BY x.score DESC,x.id),'[]'::jsonb) INTO matches
  FROM (SELECT c.id,c.name_ar,c.name_en,max(char_length(t.term)) score
   FROM catalog.product_category_terms t JOIN catalog.product_categories c ON c.id=t.category_id
   WHERE c.active AND char_length(t.term)>=3 AND strpos(' '||normalized||' ',' '||t.term||' ')>0
   GROUP BY c.id,c.name_ar,c.name_en ORDER BY score DESC,c.id LIMIT 3) x;
  result:=result||jsonb_build_array(matches);
 END LOOP;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.suggest_product_categories(subject uuid, target_store bigint, titles jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.suggest_product_categories(subject uuid, target_store bigint, titles jsonb) TO scope_runtime;
