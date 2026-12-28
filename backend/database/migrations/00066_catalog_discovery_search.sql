-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION catalog.marketplace_search_offers(query text, page_offset bigint) RETURNS jsonb
    LANGUAGE sql STABLE STRICT SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 WITH matches AS MATERIALIZED (
  SELECT i.id,i.store_id,score.rank
  FROM catalog.public_offer_search_query(query) q
  JOIN merchants.discoverable_stores store ON q.needle<>''
  JOIN catalog.store_items i ON i.store_id=store.id AND i.available
  JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
  JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
  JOIN catalog.effective_products p ON p.id=v.product_id AND p.store_id=v.store_id
  CROSS JOIN LATERAL catalog.offer_search_score(i.id,p.title,i.unit,
                         catalog.public_offer_category(p.shared_variant_id),q.needle,q.terms) score(rank)
  WHERE score.rank IS NOT NULL AND NOT EXISTS (
   SELECT FROM inventory.variable_sale_units measured WHERE measured.stock_id=i.stock_id)
 )
 SELECT coalesce(jsonb_agg(page.offer ORDER BY page.rank DESC,page.id),'[]'::jsonb)
 FROM (
  SELECT entry.offer,m.rank,m.id FROM matches m
  CROSS JOIN LATERAL jsonb_array_elements(catalog.public_catalogue_selection(m.store_id,0,ARRAY[m.id])) entry(offer)
  ORDER BY m.rank DESC,m.id LIMIT 24 OFFSET page_offset
 ) page;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.marketplace_search_offers(query text, page_offset bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.marketplace_search_offers(query text, page_offset bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.offer_search_score(item_id bigint, title text, unit text, category jsonb, needle text, terms text[]) RETURNS integer
    LANGUAGE sql IMMUTABLE
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT CASE
  WHEN needle='' THEN NULL
  WHEN item_id::text=needle THEN 4
  WHEN EXISTS(SELECT FROM unnest(terms) term WHERE strpos(fields.title,term)=0
     AND strpos(fields.unit,term)=0 AND strpos(fields.category,term)=0) THEN NULL
  WHEN fields.title=needle THEN 3
  WHEN starts_with(fields.title,needle) THEN 2
  WHEN strpos(fields.title,needle)>0 THEN 1
  ELSE 0 END
 FROM (SELECT catalog.offer_search_text(title) AS title,catalog.offer_search_text(unit) AS unit,
   catalog.offer_search_text(concat_ws(' ',category->>'nameAr',category->>'nameEn',
      (SELECT string_agg(alias,' ') FROM jsonb_array_elements_text(category->'aliases') alias))) AS category) fields;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.offer_search_score(item_id bigint, title text, unit text, category jsonb, needle text, terms text[]) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION catalog.offer_search_text(value text) RETURNS text
    LANGUAGE sql IMMUTABLE STRICT
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT lower(translate(normalize(value,NFC),
    'أإآٱ٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹ـًٌٍَُِّْٰ',
    'اااا01234567890123456789') COLLATE pg_catalog.pg_unicode_fast);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.offer_search_text(value text) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION catalog.public_offer_search_query(query text, OUT needle text, OUT terms text[]) RETURNS record
    LANGUAGE sql IMMUTABLE STRICT
    SET search_path TO 'pg_catalog'
    AS $_$
 SELECT n.needle,regexp_split_to_array(n.needle COLLATE pg_catalog.pg_unicode_fast,'[[:space:]]+')
 FROM (SELECT regexp_replace(catalog.offer_search_text(query) COLLATE pg_catalog.pg_unicode_fast,
                             '^[[:space:]]+|[[:space:]]+$','','g') AS needle) n;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.public_offer_search_query(query text, OUT needle text, OUT terms text[]) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION catalog.search_public_store_catalogue(target bigint, include_pickup boolean, query text) RETURNS jsonb
    LANGUAGE sql STABLE STRICT SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT coalesce(jsonb_agg(entry.offer ORDER BY score.rank DESC,(entry.offer->>'id')::bigint),'[]'::jsonb)
 FROM catalog.public_offer_search_query(query) q
 CROSS JOIN LATERAL jsonb_array_elements(CASE WHEN include_pickup
   THEN catalog.public_catalogue_with_pickup(target) ELSE catalog.public_central_catalogue(target) END) entry(offer)
 CROSS JOIN LATERAL catalog.offer_search_score((entry.offer->>'id')::bigint,entry.offer->>'title',entry.offer->>'unit',
                     entry.offer->'category',q.needle,q.terms) score(rank)
 WHERE score.rank IS NOT NULL;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.search_public_store_catalogue(target bigint, include_pickup boolean, query text) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.search_public_store_catalogue(target bigint, include_pickup boolean, query text) TO scope_runtime;
