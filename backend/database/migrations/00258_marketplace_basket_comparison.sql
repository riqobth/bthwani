-- +goose Up
-- Read one consistent snapshot of consenting Stores and exact discrete offers.
-- GTINs stay inside the catalogue owner and never appear in the result.
-- +goose StatementBegin
CREATE FUNCTION catalog.marketplace_basket_comparison(source_store bigint,wanted bigint[],after_store bigint)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE source_offers jsonb; source_codes text[]; candidate bigint; scanned integer:=0;
 candidate_name text; last_store bigint:=NULL; result jsonb:='[]'::jsonb; pairs jsonb; target_ids bigint[]; target_offers jsonb;
BEGIN
 IF source_store IS NULL OR source_store<1 OR after_store IS NULL OR after_store<0 OR
    wanted IS NULL OR cardinality(wanted) NOT BETWEEN 1 AND 50 OR
    EXISTS(SELECT FROM unnest(wanted) id WHERE id IS NULL OR id<1 OR id>9007199254740991) OR
    (SELECT count(DISTINCT id) FROM unnest(wanted) id)<>cardinality(wanted) THEN RETURN '400'::jsonb; END IF;
 IF NOT EXISTS(SELECT FROM merchants.published_stores WHERE id=source_store) THEN RETURN '404'::jsonb; END IF;
 source_offers:=catalog.public_catalogue_lookup(source_store,wanted);
 IF jsonb_array_length(source_offers)<>cardinality(wanted) OR EXISTS(
  SELECT FROM catalog.store_items i JOIN inventory.fixed_sale_packs p ON p.stock_id=i.stock_id
  WHERE i.store_id=source_store AND i.id=ANY(wanted)) THEN RETURN '409'::jsonb; END IF;
 SELECT array_agg(code ORDER BY id) INTO source_codes FROM (
  SELECT i.id,min(g.gtin) code FROM catalog.store_items i
  JOIN catalog.effective_sku_gtins g ON g.sku_id=i.sku_id AND g.store_id=i.store_id
  WHERE i.store_id=source_store AND i.id=ANY(wanted)
  GROUP BY i.id HAVING count(DISTINCT g.gtin)=1
 ) codes;
 IF coalesce(cardinality(source_codes),0)<>cardinality(wanted) OR
    (SELECT count(DISTINCT code) FROM unnest(source_codes) code)<>cardinality(wanted) THEN RETURN '409'::jsonb; END IF;
 FOR candidate IN
  SELECT DISTINCT g.store_id FROM catalog.effective_sku_gtins g
  JOIN merchants.published_stores s ON s.id=g.store_id
  WHERE g.gtin=source_codes[1] AND g.store_id<>source_store AND g.store_id>after_store
  ORDER BY g.store_id LIMIT 24
 LOOP
  scanned:=scanned+1; last_store:=candidate;
  -- An ambiguous target is excluded even when only one of its offers is available.
  SELECT array_agg(target_id ORDER BY source_id),jsonb_agg(jsonb_build_object('sourceId',source_id,'targetId',target_id) ORDER BY source_id)
   INTO target_ids,pairs FROM (
    SELECT src.id source_id,min(dst.id) target_id FROM catalog.store_items src
    JOIN catalog.effective_sku_gtins sg ON sg.sku_id=src.sku_id AND sg.store_id=src.store_id
    JOIN catalog.effective_sku_gtins dg ON dg.gtin=sg.gtin AND dg.store_id=candidate
    JOIN catalog.store_items dst ON dst.sku_id=dg.sku_id AND dst.store_id=dg.store_id
    WHERE src.store_id=source_store AND src.id=ANY(wanted)
      AND dst.unit=src.unit AND dst.currency=src.currency
      AND NOT EXISTS(SELECT FROM inventory.fixed_sale_packs p WHERE p.stock_id=dst.stock_id)
      AND NOT EXISTS(SELECT FROM catalog.effective_sku_gtins other
       WHERE other.sku_id=dst.sku_id AND other.store_id=dst.store_id AND other.gtin<>sg.gtin)
    GROUP BY src.id HAVING count(DISTINCT dst.id)=1
   ) matched;
  IF coalesce(cardinality(target_ids),0)<>cardinality(wanted) OR
     (SELECT count(DISTINCT id) FROM unnest(target_ids) id)<>cardinality(wanted) THEN CONTINUE; END IF;
  target_offers:=catalog.public_catalogue_lookup(candidate,target_ids);
  IF jsonb_array_length(target_offers)<>cardinality(wanted) THEN CONTINUE; END IF;
  SELECT jsonb_agg(jsonb_build_object('sourceId',p->'sourceId','offer',o) ORDER BY (p->>'sourceId')::bigint)
   INTO pairs FROM jsonb_array_elements(pairs) p JOIN jsonb_array_elements(target_offers) o
    ON o->>'id'=p->>'targetId';
  SELECT s.name INTO candidate_name FROM merchants.published_stores s WHERE s.id=candidate;
  result:=result||jsonb_build_array(jsonb_build_object('storeId',candidate,'storeName',candidate_name,'items',pairs));
 END LOOP;
 RETURN jsonb_build_object('source',source_offers,'matches',result,'nextAfter',CASE WHEN scanned=24 THEN last_store ELSE NULL END);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.marketplace_basket_comparison(bigint,bigint[],bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION catalog.marketplace_basket_comparison(bigint,bigint[],bigint) TO scope_runtime;
-- +goose Down
-- Preserve the read contract during forward recovery.
