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
  JOIN merchants.discoverable_stores s ON s.id=g.store_id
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
  SELECT s.name INTO candidate_name FROM merchants.discoverable_stores s WHERE s.id=candidate;
  result:=result||jsonb_build_array(jsonb_build_object('storeId',candidate,'storeName',candidate_name,'items',lines));
 END LOOP;
 RETURN jsonb_build_object('source',source_offers,'unidentifiedSourceIds',unidentified,
  'matches',result,'nextAfter',CASE WHEN more THEN last_store ELSE NULL END);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.marketplace_basket_review(source_store bigint, wanted bigint[], after_store bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.marketplace_basket_review(source_store bigint, wanted bigint[], after_store bigint) TO scope_runtime;
