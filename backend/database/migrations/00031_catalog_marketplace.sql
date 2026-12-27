-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION catalog.marketplace_basket_comparison(source_store bigint, wanted bigint[], after_store bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE review jsonb; store jsonb; line jsonb; original jsonb; offer jsonb;
 result jsonb:='[]'::jsonb; items jsonb; valid boolean;
BEGIN
 review:=catalog.marketplace_basket_review(source_store,wanted,after_store);
 IF jsonb_typeof(review)<>'object' THEN RETURN review; END IF;
 IF jsonb_array_length(review->'unidentifiedSourceIds')>0 THEN RETURN '409'::jsonb; END IF;
 FOR store IN SELECT value FROM jsonb_array_elements(review->'matches') LOOP
  items:='[]'::jsonb; valid:=true;
  FOR line IN SELECT value FROM jsonb_array_elements(store->'items') LOOP
   IF line->>'status'<>'matched' THEN valid:=false; EXIT; END IF;
   offer:=line->'offer';
   SELECT value INTO original FROM jsonb_array_elements(review->'source')
    WHERE value->>'id'=line->>'sourceId';
   IF offer->>'unit' IS DISTINCT FROM original->>'unit' OR
      offer->>'currency' IS DISTINCT FROM original->>'currency' THEN valid:=false; EXIT; END IF;
   items:=items||jsonb_build_array(jsonb_build_object('sourceId',line->'sourceId','offer',offer));
  END LOOP;
  IF valid THEN
   SELECT coalesce(jsonb_agg(value ORDER BY (value->>'sourceId')::bigint),'[]'::jsonb)
    INTO items FROM jsonb_array_elements(items);
   result:=result||jsonb_build_array(jsonb_build_object('storeId',store->'storeId',
    'storeName',store->'storeName','items',items));
  END IF;
 END LOOP;
 RETURN jsonb_build_object('source',review->'source','matches',result,'nextAfter',review->'nextAfter');
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.marketplace_basket_comparison(source_store bigint, wanted bigint[], after_store bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.marketplace_basket_comparison(source_store bigint, wanted bigint[], after_store bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.marketplace_basket_review(source_store bigint, wanted bigint[], after_store bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE source_offers jsonb; codes jsonb; unidentified jsonb; candidate bigint; last_store bigint;
 scanned integer:=0; more boolean:=false; result jsonb:='[]'::jsonb; lines jsonb;
 source_id bigint; source_code text; target record; offer jsonb; selected_offer jsonb;
 matches integer; target_codes integer; state text; candidate_name text;
BEGIN
 IF source_store IS NULL OR source_store<1 OR after_store IS NULL OR after_store<0 OR
    wanted IS NULL OR cardinality(wanted) NOT BETWEEN 1 AND 50 OR
    EXISTS(SELECT FROM unnest(wanted) id WHERE id IS NULL OR id<1 OR id>9007199254740991) OR
    (SELECT count(DISTINCT id) FROM unnest(wanted) id)<>cardinality(wanted)
 THEN RETURN '400'::jsonb; END IF;
 IF NOT EXISTS(SELECT FROM merchants.published_stores WHERE id=source_store) THEN RETURN '404'::jsonb; END IF;
 source_offers:=catalog.public_catalogue_lookup(source_store,wanted);
 IF jsonb_array_length(source_offers)<>cardinality(wanted) OR EXISTS(
  SELECT FROM catalog.store_items i JOIN inventory.fixed_sale_packs p ON p.stock_id=i.stock_id
  WHERE i.store_id=source_store AND i.id=ANY(wanted)) THEN RETURN '409'::jsonb; END IF;
 -- A source is matchable only with one GTIN, unique within the requested basket.
 WITH identities AS (
  SELECT i.id,min(g.gtin) AS code,count(DISTINCT g.gtin) AS n
  FROM catalog.store_items i LEFT JOIN catalog.effective_sku_gtins g
   ON g.sku_id=i.sku_id AND g.store_id=i.store_id
  WHERE i.store_id=source_store AND i.id=ANY(wanted) GROUP BY i.id
 ), unique_codes AS (
  SELECT i.code FROM identities i WHERE i.n=1 GROUP BY i.code HAVING count(*)=1
 )
 SELECT coalesce(jsonb_object_agg(i.id::text,i.code),'{}'::jsonb) INTO codes
 FROM identities i JOIN unique_codes u ON u.code=i.code WHERE i.n=1;
 SELECT coalesce(jsonb_agg(id ORDER BY id),'[]'::jsonb) INTO unidentified
 FROM unnest(wanted) id WHERE NOT codes ? id::text;

 -- Cursor candidates must have a public, saleable, participating offer.
 FOR candidate IN
  SELECT DISTINCT g.store_id FROM catalog.effective_sku_gtins g
  JOIN merchants.published_stores s ON s.id=g.store_id
  JOIN catalog.store_items i ON i.sku_id=g.sku_id AND i.store_id=g.store_id
  WHERE g.store_id<>source_store AND g.store_id>after_store
   AND g.gtin IN (SELECT value FROM jsonb_each_text(codes))
   AND NOT EXISTS(SELECT FROM inventory.fixed_sale_packs p WHERE p.stock_id=i.stock_id)
   AND jsonb_array_length(catalog.public_catalogue_lookup(g.store_id,ARRAY[i.id]))=1
  ORDER BY g.store_id LIMIT 25
 LOOP
  IF scanned=24 THEN more:=true; EXIT; END IF;
  scanned:=scanned+1; last_store:=candidate; lines:='[]'::jsonb;
  FOREACH source_id IN ARRAY wanted LOOP
   source_code:=codes->>source_id::text; selected_offer:=NULL; matches:=0; target_codes:=0;
   IF source_code IS NOT NULL THEN
    FOR target IN
     SELECT DISTINCT i.id,i.sku_id FROM catalog.store_items i
     JOIN catalog.effective_sku_gtins g ON g.sku_id=i.sku_id AND g.store_id=i.store_id
     WHERE i.store_id=candidate AND g.gtin=source_code
      AND NOT EXISTS(SELECT FROM inventory.fixed_sale_packs p WHERE p.stock_id=i.stock_id)
    LOOP
     offer:=catalog.public_catalogue_lookup(candidate,ARRAY[target.id])->0;
     IF offer IS NULL THEN CONTINUE; END IF;
     matches:=matches+1; selected_offer:=offer;
     SELECT count(DISTINCT g.gtin) INTO target_codes FROM catalog.effective_sku_gtins g
      WHERE g.sku_id=target.sku_id AND g.store_id=candidate;
     IF matches>1 OR target_codes<>1 THEN EXIT; END IF;
    END LOOP;
   END IF;
   state:=CASE WHEN source_code IS NULL THEN 'unidentified' WHEN matches=0 THEN 'missing'
               WHEN matches>1 OR target_codes<>1 THEN 'ambiguous' ELSE 'matched' END;
   IF state<>'matched' THEN selected_offer:=NULL; END IF;
   lines:=lines||jsonb_build_array(jsonb_build_object('sourceId',source_id,'status',state,'offer',selected_offer));
  END LOOP;
  SELECT s.name INTO candidate_name FROM merchants.published_stores s WHERE s.id=candidate;
  result:=result||jsonb_build_array(jsonb_build_object('storeId',candidate,'storeName',candidate_name,'items',lines));
 END LOOP;
 RETURN jsonb_build_object('source',source_offers,'unidentifiedSourceIds',unidentified,
  'matches',result,'nextAfter',CASE WHEN more THEN last_store ELSE NULL END);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.marketplace_basket_review(source_store bigint, wanted bigint[], after_store bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.marketplace_basket_review(source_store bigint, wanted bigint[], after_store bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.marketplace_search_offers(query text, page_offset bigint) RETURNS jsonb
    LANGUAGE sql STABLE STRICT SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 WITH matches AS MATERIALIZED (
  SELECT i.id,i.store_id,score.rank
  FROM catalog.public_offer_search_query(query) q
  JOIN merchants.published_stores store ON q.needle<>''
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
CREATE FUNCTION catalog.public_catalogue_lookup(target bigint, wanted bigint[]) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF wanted IS NULL OR cardinality(wanted) NOT BETWEEN 1 AND 50 OR
    EXISTS(SELECT FROM unnest(wanted) id WHERE id IS NULL OR id<1 OR id>9007199254740991) OR
    (SELECT count(DISTINCT id) FROM unnest(wanted) id)<>cardinality(wanted)
 THEN RAISE EXCEPTION 'invalid offer identities' USING ERRCODE='22023'; END IF;
 RETURN catalog.public_catalogue_selection(target,0,wanted);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.public_catalogue_lookup(target bigint, wanted bigint[]) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.public_catalogue_lookup(target bigint, wanted bigint[]) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.public_catalogue_page(target bigint, after_id bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT catalog.public_catalogue_selection(target,after_id,NULL);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.public_catalogue_page(target bigint, after_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.public_catalogue_page(target bigint, after_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.public_catalogue_selection(target bigint, after_id bigint, wanted bigint[]) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT coalesce(jsonb_agg(page.item ORDER BY page.id),'[]'::jsonb)
    FROM (
      SELECT i.id,jsonb_build_object('id',i.id,'storeId',i.store_id,'title',p.title,
        'unit',i.unit,'priceMinor',i.price_minor,'currency',i.currency,
        'stockQty',greatest(inventory.saleable_lot_qty(s.id,s.available_qty),b.max_qty),'centralStockQty',inventory.saleable_lot_qty(s.id,s.available_qty),
        'pickupStock',coalesce(b.balances,'[]'::jsonb)) || jsonb_strip_nulls(jsonb_build_object('category',catalog.public_offer_category(p.shared_variant_id),
            'comparisonPrice',catalog.fixed_pack_comparison(i.stock_id,i.price_minor))) AS item
      FROM merchants.direct_stores store
      JOIN catalog.store_items i ON i.store_id=store.id AND i.available AND NOT EXISTS (SELECT FROM inventory.variable_sale_units measured WHERE measured.stock_id=i.stock_id)
      JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
      JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
      JOIN catalog.effective_products p ON p.id=v.product_id AND p.store_id=v.store_id
      JOIN inventory.stock s ON s.id=i.stock_id
      CROSS JOIN LATERAL (
        SELECT max(inventory.saleable_lot_qty(located.id,located.available_qty)) AS max_qty,
          jsonb_agg(jsonb_build_object('branchId',located.branch_id,'stockQty',inventory.saleable_lot_qty(located.id,located.available_qty))
                    ORDER BY located.branch_id) AS balances
        FROM inventory.stock located
        JOIN merchants.available_pickup_branches pub ON pub.store_id=located.branch_store_id AND pub.id=located.branch_id
        WHERE store.pickup_enabled AND located.parent_stock_id=s.id AND inventory.saleable_lot_qty(located.id,located.available_qty)>0
      ) b
      WHERE store.id=target AND i.id>after_id AND (wanted IS NULL OR i.id=ANY(wanted)) AND greatest(inventory.saleable_lot_qty(s.id,s.available_qty),b.max_qty)>0
      ORDER BY i.id LIMIT CASE WHEN wanted IS NULL THEN 24 ELSE 50 END
    ) page;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.public_catalogue_selection(target bigint, after_id bigint, wanted bigint[]) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION catalog.public_catalogue_with_pickup(target bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT coalesce(jsonb_agg(jsonb_build_object('id',i.id,'storeId',i.store_id,'title',p.title,
        'unit',i.unit,'priceMinor',i.price_minor,'currency',i.currency,
        'stockQty',greatest(inventory.saleable_lot_qty(s.id,s.available_qty),b.max_qty),'centralStockQty',inventory.saleable_lot_qty(s.id,s.available_qty),
        'pickupStock',coalesce(b.balances,'[]'::jsonb)) || jsonb_strip_nulls(jsonb_build_object('category',catalog.public_offer_category(p.shared_variant_id),
            'comparisonPrice',catalog.fixed_pack_comparison(i.stock_id,i.price_minor))) ORDER BY i.id),'[]'::jsonb)
    FROM merchants.direct_stores store
    JOIN catalog.store_items i ON i.store_id=store.id AND i.available AND NOT EXISTS (SELECT FROM inventory.variable_sale_units measured WHERE measured.stock_id=i.stock_id)
    JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
    JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
    JOIN catalog.effective_products p ON p.id=v.product_id AND p.store_id=v.store_id
    JOIN inventory.stock s ON s.id=i.stock_id
    CROSS JOIN LATERAL (
      SELECT max(inventory.saleable_lot_qty(located.id,located.available_qty)) AS max_qty,
        jsonb_agg(jsonb_build_object('branchId',located.branch_id,'stockQty',inventory.saleable_lot_qty(located.id,located.available_qty))
                  ORDER BY located.branch_id) AS balances
      FROM inventory.stock located
      JOIN merchants.available_pickup_branches pub ON pub.store_id=located.branch_store_id AND pub.id=located.branch_id
      WHERE store.pickup_enabled AND located.parent_stock_id=s.id AND inventory.saleable_lot_qty(located.id,located.available_qty)>0
    ) b
    WHERE store.id=target AND greatest(inventory.saleable_lot_qty(s.id,s.available_qty),b.max_qty)>0;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.public_catalogue_with_pickup(target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.public_catalogue_with_pickup(target bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.public_central_catalogue(target bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT coalesce(jsonb_agg(jsonb_build_object('id',i.id,'storeId',i.store_id,
  'title',i.title,'unit',i.unit,'priceMinor',i.price_minor,'currency',i.currency,'stockQty',i.stock_qty)
  || jsonb_strip_nulls(jsonb_build_object('category',catalog.public_offer_category(p.shared_variant_id),
            'comparisonPrice',catalog.fixed_pack_comparison(item.stock_id,i.price_minor)))
  ORDER BY i.id),'[]'::jsonb)
 FROM catalog.public_store_items i
 JOIN catalog.store_items item ON item.id=i.id AND item.store_id=i.store_id
 JOIN catalog.store_skus k ON k.id=item.sku_id AND k.store_id=item.store_id
 JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
 JOIN catalog.effective_products p ON p.id=v.product_id AND p.store_id=v.store_id
 WHERE i.store_id=target;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.public_central_catalogue(target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.public_central_catalogue(target bigint) TO scope_runtime;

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
CREATE FUNCTION catalog.public_related_catalogue(target bigint, anchor_id bigint, after_id bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 WITH anchor AS MATERIALIZED (
   SELECT i.id, sv.product_id
   FROM merchants.direct_stores store
   JOIN catalog.store_items i ON i.store_id=store.id AND i.id=anchor_id AND i.available
   JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
   JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
   JOIN catalog.products p ON p.id=v.product_id AND p.store_id=v.store_id
   LEFT JOIN catalog.shared_variants sv ON sv.id=p.shared_variant_id
   WHERE store.id=target AND jsonb_array_length(catalog.public_catalogue_selection(target,0,ARRAY[i.id]))=1
 ), candidates AS (
   SELECT i.id
   FROM anchor a
   JOIN catalog.store_items i ON i.store_id=target AND i.available AND i.id>after_id
   JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
   JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
   JOIN catalog.products p ON p.id=v.product_id AND p.store_id=v.store_id
   LEFT JOIN catalog.shared_variants sv ON sv.id=p.shared_variant_id
   WHERE i.id<>a.id AND a.product_id IS NOT NULL AND sv.product_id=a.product_id
     AND jsonb_array_length(catalog.public_catalogue_selection(target,0,ARRAY[i.id]))=1
   ORDER BY i.id LIMIT CASE WHEN after_id=0 THEN 23 ELSE 24 END
 ), selected AS MATERIALIZED (
 SELECT CASE WHEN EXISTS(SELECT FROM anchor)
   THEN catalog.public_catalogue_selection(target,after_id,
     coalesce((SELECT array_agg(id ORDER BY id) FROM candidates),ARRAY[]::bigint[]) ||
     CASE WHEN after_id=0 THEN ARRAY[(SELECT id FROM anchor)] ELSE ARRAY[]::bigint[] END)
   ELSE NULL END AS payload
 )
 SELECT CASE WHEN payload IS NULL THEN NULL ELSE coalesce((
  SELECT jsonb_agg(entry.offer || jsonb_strip_nulls(jsonb_build_object('productTitle',sp.title,'optionLabel',sv.label))
                   ORDER BY (entry.offer->>'id')::bigint)
  FROM jsonb_array_elements(payload) entry(offer)
  JOIN catalog.store_items i ON i.id=(entry.offer->>'id')::bigint AND i.store_id=target
  JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
  JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
  JOIN catalog.products p ON p.id=v.product_id AND p.store_id=v.store_id
  LEFT JOIN catalog.shared_variants sv ON sv.id=p.shared_variant_id
  LEFT JOIN catalog.shared_products sp ON sp.id=sv.product_id
 ),'[]'::jsonb) END FROM selected;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.public_related_catalogue(target bigint, anchor_id bigint, after_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.public_related_catalogue(target bigint, anchor_id bigint, after_id bigint) TO scope_runtime;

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
