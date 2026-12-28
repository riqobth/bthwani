-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION catalog.marketplace_barcode_offers(code text, after_id bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT coalesce(jsonb_agg(offer ORDER BY (offer->>'id')::bigint),'[]'::jsonb)
 FROM (
   SELECT entry.offer
   FROM (
     SELECT DISTINCT g.store_id
     FROM catalog.effective_sku_gtins g
     JOIN merchants.discoverable_stores store ON store.id=g.store_id
     WHERE g.gtin=code AND catalog.valid_gtin(code)
   ) matched
   CROSS JOIN LATERAL jsonb_array_elements(catalog.public_gtin_catalogue(matched.store_id,code,true)) entry(offer)
   WHERE (entry.offer->>'id')::bigint>after_id
   ORDER BY (entry.offer->>'id')::bigint LIMIT 24
 ) page;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.marketplace_barcode_offers(code text, after_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.marketplace_barcode_offers(code text, after_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.operator_link_shared_identity(subject uuid, target_store bigint, target_item bigint, variant bigint, expected bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE i catalog.store_items%ROWTYPE; p catalog.products%ROWTYPE; sku uuid; code text; shared_code text; product bigint;
BEGIN
 IF NOT catalog.shared_operator(subject) THEN RETURN NULL; END IF;
 SELECT v.product_id,v.gtin INTO product,shared_code FROM catalog.shared_variants v
 JOIN catalog.shared_products sp ON sp.id=v.product_id WHERE v.id=variant AND (sp.scope_store_id IS NULL OR sp.scope_store_id=target_store) FOR SHARE OF v,sp;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('catalog.gtin:'||target_store::text,0));
 SELECT * INTO i FROM catalog.store_items WHERE id=target_item AND store_id=target_store FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 sku:=i.sku_id;
 SELECT pr.* INTO p FROM catalog.store_skus k JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
 JOIN catalog.products pr ON pr.id=v.product_id AND pr.store_id=v.store_id
 WHERE k.id=sku AND k.store_id=target_store FOR UPDATE OF pr;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF p.shared_variant_id=variant THEN RETURN jsonb_build_object('itemId',target_item); END IF;
 IF p.shared_variant_id IS NOT NULL OR expected IS NULL OR expected<>i.revision THEN RETURN '409'::jsonb; END IF;
 IF EXISTS(SELECT FROM catalog.products WHERE store_id=target_store AND shared_variant_id=variant)
 THEN RETURN '409'::jsonb; END IF;
 SELECT g.gtin INTO code FROM catalog.sku_gtins g WHERE g.sku_id=sku;
 IF code IS NOT NULL AND code IS DISTINCT FROM shared_code THEN RETURN '409'::jsonb; END IF;
 IF shared_code IS NOT NULL AND EXISTS(SELECT FROM catalog.effective_sku_gtins g
  WHERE g.store_id=target_store AND g.gtin=shared_code AND g.sku_id<>sku) THEN RETURN '409'::jsonb; END IF;
 INSERT INTO catalog.shared_catalogue_events(product_id,actor,action,details)
 VALUES(product,subject,'link_store_product',jsonb_build_object('storeId',target_store,'itemId',target_item,
  'variantId',variant,'previousTitle',p.title,'previousGtin',code));
 DELETE FROM catalog.sku_gtins WHERE sku_id=sku;
 UPDATE catalog.products SET title=NULL,shared_variant_id=variant WHERE id=p.id;
 UPDATE catalog.store_items SET revision=revision+1 WHERE sku_id=sku AND store_id=target_store;
 RETURN jsonb_build_object('itemId',target_item);
EXCEPTION WHEN unique_violation THEN RETURN '409'::jsonb;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.operator_link_shared_identity(subject uuid, target_store bigint, target_item bigint, variant bigint, expected bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.operator_link_shared_identity(subject uuid, target_store bigint, target_item bigint, variant bigint, expected bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.owner_gtin(subject uuid, target_store bigint, target_item bigint) RETURNS text
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT coalesce(g.gtin,'') FROM catalog.owner_items o
 JOIN catalog.store_items i ON i.id=o.id AND i.store_id=o.store_id
 LEFT JOIN catalog.effective_sku_gtins g ON g.sku_id=i.sku_id
 WHERE o.provider_subject=subject AND o.store_id=target_store AND o.id=target_item;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.owner_gtin(subject uuid, target_store bigint, target_item bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.owner_gtin(subject uuid, target_store bigint, target_item bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.owner_gtin_items(subject uuid, target_store bigint, code text) RETURNS TABLE(item_id bigint)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT o.id FROM catalog.owner_items o JOIN catalog.store_items i ON i.id=o.id
 JOIN catalog.effective_sku_gtins g ON g.sku_id=i.sku_id AND g.store_id=o.store_id
 WHERE o.provider_subject=subject AND o.store_id=target_store AND g.gtin=code ORDER BY o.id;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.owner_gtin_items(subject uuid, target_store bigint, code text) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.owner_gtin_items(subject uuid, target_store bigint, code text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.public_gtin_catalogue(target bigint, code text, include_pickup boolean) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT coalesce(jsonb_agg(
        jsonb_build_object('id',i.id,'storeId',i.store_id,'title',p.title,'unit',i.unit,
            'priceMinor',i.price_minor,'currency',i.currency,
            'stockQty',CASE WHEN include_pickup THEN greatest(inventory.saleable_lot_qty(s.id,s.available_qty),b.max_qty) ELSE inventory.saleable_lot_qty(s.id,s.available_qty) END) || jsonb_strip_nulls(jsonb_build_object('category',catalog.public_offer_category(p.shared_variant_id),
            'comparisonPrice',catalog.fixed_pack_comparison(i.stock_id,i.price_minor)))
        || CASE WHEN include_pickup THEN jsonb_build_object('centralStockQty',inventory.saleable_lot_qty(s.id,s.available_qty),
            'pickupStock',coalesce(b.balances,'[]'::jsonb)) ELSE '{}'::jsonb END
        ORDER BY i.id), '[]'::jsonb)
    FROM catalog.effective_sku_gtins g
    JOIN catalog.store_skus k ON k.id=g.sku_id AND k.store_id=g.store_id
    JOIN catalog.store_items i ON i.sku_id=k.id AND i.store_id=k.store_id AND i.available AND NOT EXISTS (SELECT FROM inventory.variable_sale_units measured WHERE measured.stock_id=i.stock_id)
    JOIN merchants.published_stores store ON store.id=i.store_id
    JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
    JOIN catalog.effective_products p ON p.id=v.product_id AND p.store_id=v.store_id
    JOIN inventory.stock s ON s.id=i.stock_id
    CROSS JOIN LATERAL (
        SELECT max(inventory.saleable_lot_qty(located.id,located.available_qty)) AS max_qty,
            jsonb_agg(jsonb_build_object('branchId',located.branch_id,'stockQty',inventory.saleable_lot_qty(located.id,located.available_qty))
                      ORDER BY located.branch_id) AS balances
        FROM inventory.stock located
        JOIN merchants.available_pickup_branches pub ON pub.store_id=located.branch_store_id AND pub.id=located.branch_id
        WHERE include_pickup AND store.pickup_enabled AND located.parent_stock_id=s.id AND inventory.saleable_lot_qty(located.id,located.available_qty)>0
    ) b
    WHERE g.store_id=target AND g.gtin=code AND catalog.valid_gtin(code)
      AND (CASE WHEN include_pickup THEN greatest(inventory.saleable_lot_qty(s.id,s.available_qty),b.max_qty) ELSE inventory.saleable_lot_qty(s.id,s.available_qty) END)>0;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.public_gtin_catalogue(target bigint, code text, include_pickup boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.public_gtin_catalogue(target bigint, code text, include_pickup boolean) TO scope_runtime;
