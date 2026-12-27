-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION catalog.advance_variable_offer_terms() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF (NEW.price_minor,NEW.currency,NEW.available,NEW.unit) IS DISTINCT FROM
    (OLD.price_minor,OLD.currency,OLD.available,OLD.unit) THEN
  UPDATE catalog.variable_offer_terms SET revision=revision+1 WHERE item_id=NEW.id;
 END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.advance_variable_offer_terms() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION catalog.create_measured_shared_offer(subject uuid, target_store bigint, variant bigint, request_key uuid, unit text, price bigint, currency text, quantity integer, available boolean, kind text, base_amount bigint, available_base bigint, rate_minor bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE merchant bigint; prior record; result jsonb; stock uuid; suffix text;
BEGIN
 IF kind IS NULL OR kind NOT IN ('mass','volume','length')
 OR base_amount IS NULL OR base_amount NOT BETWEEN 1 AND 9007199254740991
 OR available_base IS NULL OR available_base NOT BETWEEN 0 AND 9007199254740991
 OR rate_minor IS NULL OR rate_minor NOT BETWEEN 0 AND 9007199254740991
 THEN RETURN '400'::jsonb; END IF;
 suffix:=CASE kind WHEN 'mass' THEN 'غ' WHEN 'volume' THEN 'مل' ELSE 'مم' END;
 IF unit IS DISTINCT FROM ('عبوة '||base_amount::text||' '||suffix)
 OR available_base % base_amount<>0 OR available_base/base_amount>2147483647
 OR catalog.measured_price_minor(rate_minor,base_amount) IS NULL
 OR quantity IS DISTINCT FROM (available_base/base_amount)::bigint
 OR price IS DISTINCT FROM catalog.measured_price_minor(rate_minor,base_amount)
 THEN RETURN '400'::jsonb; END IF;
 -- Match the existing creator's lock order and authorization.
 SELECT m.id INTO merchant FROM merchants.store_owners o
 JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 JOIN identity.identity_links l ON l.person_id=m.person_id
 JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
 WHERE l.provider_subject=subject AND o.store_id=target_store FOR UPDATE OF m FOR SHARE OF o,l,g;
 IF NOT FOUND THEN RETURN NULL; END IF;
 SELECT i.stock_id,f.kind,f.base_amount INTO prior FROM catalog.store_items i
 LEFT JOIN inventory.fixed_sale_packs f ON f.stock_id=i.stock_id
 WHERE i.request_id=request_key AND i.store_id=target_store;
 IF FOUND AND (prior.kind IS DISTINCT FROM kind OR prior.base_amount IS DISTINCT FROM base_amount)
 THEN RETURN '409'::jsonb; END IF;
 result:=catalog.create_shared_catalogue_offer(subject,target_store,variant,request_key,unit,price,currency,quantity,available);
 IF jsonb_typeof(result)='object' AND prior.stock_id IS NULL THEN
  SELECT stock_id INTO STRICT stock FROM catalog.store_items WHERE id=(result->>'itemId')::bigint AND store_id=target_store;
  INSERT INTO inventory.fixed_sale_packs(stock_id,kind,base_amount) VALUES(stock,kind,base_amount);
 END IF;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.create_measured_shared_offer(subject uuid, target_store bigint, variant bigint, request_key uuid, unit text, price bigint, currency text, quantity integer, available boolean, kind text, base_amount bigint, available_base bigint, rate_minor bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.create_measured_shared_offer(subject uuid, target_store bigint, variant bigint, request_key uuid, unit text, price bigint, currency text, quantity integer, available boolean, kind text, base_amount bigint, available_base bigint, rate_minor bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.create_variable_sale_offer(subject uuid, target_store bigint, variant bigint, request_key uuid, kind text, rate bigint, currency text, available_base integer, available boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE merchant bigint; prior uuid; prior_kind text; result jsonb; stock uuid;
BEGIN
 IF kind IS NULL OR kind NOT IN ('mass','volume','length') OR rate IS NULL OR rate NOT BETWEEN 0 AND 9007199254740991
  OR currency IS NULL OR currency !~ '^[A-Z]{3}$' OR available_base IS NULL OR available_base<0
  OR available IS NULL OR request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid
 THEN RETURN '400'::jsonb; END IF;
 SELECT m.id INTO merchant FROM merchants.store_owners o
 JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 JOIN identity.identity_links l ON l.person_id=m.person_id
 JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
 WHERE l.provider_subject=subject AND o.store_id=target_store FOR UPDATE OF m FOR SHARE OF o,l,g;
 IF NOT FOUND THEN RETURN NULL; END IF;
 SELECT i.stock_id,v.kind INTO prior,prior_kind FROM catalog.store_items i
 LEFT JOIN inventory.variable_sale_units v ON v.stock_id=i.stock_id
 WHERE i.request_id=request_key AND i.store_id=target_store;
 IF FOUND AND prior_kind IS DISTINCT FROM kind THEN RETURN '409'::jsonb; END IF;
 IF prior IS NULL AND NOT catalog.lock_variant_category(target_store,variant) THEN RETURN '409'::jsonb; END IF;
 result:=catalog.insert_shared_catalogue_offer(subject,target_store,variant,request_key,
  inventory.measured_base_unit(kind),rate,currency,available_base,available);
 IF jsonb_typeof(result)='object' AND prior IS NULL THEN
  SELECT stock_id INTO STRICT stock FROM catalog.store_items
   WHERE id=(result->>'itemId')::bigint AND store_id=target_store;
  INSERT INTO inventory.variable_sale_units(stock_id,kind,basis_base) VALUES(stock,kind,1000);
  INSERT INTO catalog.variable_offer_terms(item_id) VALUES((result->>'itemId')::bigint);
 END IF;
 RETURN result;
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.create_variable_sale_offer(subject uuid, target_store bigint, variant bigint, request_key uuid, kind text, rate bigint, currency text, available_base integer, available boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.create_variable_sale_offer(subject uuid, target_store bigint, variant bigint, request_key uuid, kind text, rate bigint, currency text, available_base integer, available boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.fixed_pack_comparison(stock uuid, price bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('kind',kind,'priceMinor',(price::numeric*1000/base_amount)::bigint)
 FROM inventory.fixed_sale_packs WHERE stock_id=stock
 AND mod(price::numeric*1000,base_amount)=0
 AND price::numeric*1000/base_amount BETWEEN 0 AND 9007199254740991;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.fixed_pack_comparison(stock uuid, price bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION catalog.marketplace_variable_barcode_offers(code text, after_id bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT coalesce(jsonb_agg(page.offer ORDER BY page.id),'[]'::jsonb)
 FROM (SELECT i.id,catalog.public_variable_offer(i.store_id,i.id) AS offer
  FROM catalog.effective_sku_gtins g
  JOIN merchants.published_stores store ON store.id=g.store_id
  JOIN catalog.store_items i ON i.store_id=g.store_id AND i.sku_id=g.sku_id
  JOIN inventory.variable_sale_units v ON v.stock_id=i.stock_id
  WHERE g.gtin=code AND catalog.valid_gtin(code) AND i.id>after_id
    AND catalog.public_variable_offer(i.store_id,i.id) IS NOT NULL
  ORDER BY i.id LIMIT 24) page;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.marketplace_variable_barcode_offers(code text, after_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.marketplace_variable_barcode_offers(code text, after_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.owner_variable_offer(subject uuid, target_store bigint, target_item bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('storeId',o.store_id,'itemId',o.id,'title',o.title,'kind',v.kind,
  'baseUnit',inventory.measured_base_unit(v.kind),'basisBase',v.basis_base,
  'rateMinor',o.price_minor,'currency',o.currency,'revision',terms.revision::text,
  'availableBase',greatest(inventory.saleable_lot_qty(s.id,s.available_qty),b.max_qty),
  'centralAvailableBase',inventory.saleable_lot_qty(s.id,s.available_qty),
  'pickupStock',coalesce(b.balances,'[]'::jsonb),'stockId',s.id,'available',o.available)
 FROM catalog.owner_items_all o JOIN catalog.store_items i ON i.id=o.id AND i.store_id=o.store_id
 JOIN inventory.stock s ON s.id=i.stock_id JOIN inventory.variable_sale_units v ON v.stock_id=s.id
 JOIN catalog.variable_offer_terms terms ON terms.item_id=i.id
 CROSS JOIN LATERAL (
  SELECT max(inventory.saleable_lot_qty(located.id,located.available_qty)) AS max_qty,
   jsonb_agg(jsonb_build_object('branchId',located.branch_id,
     'availableBase',inventory.saleable_lot_qty(located.id,located.available_qty)) ORDER BY located.branch_id) AS balances
  FROM inventory.stock located JOIN merchants.available_pickup_branches pub
   ON pub.store_id=located.branch_store_id AND pub.id=located.branch_id
  JOIN merchants.store_availability a ON a.store_id=pub.store_id AND a.pickup_enabled
  WHERE located.parent_stock_id=s.id AND inventory.saleable_lot_qty(located.id,located.available_qty)>0
 ) b
 WHERE o.provider_subject=subject AND o.store_id=target_store AND o.id=target_item;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.owner_variable_offer(subject uuid, target_store bigint, target_item bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.owner_variable_offer(subject uuid, target_store bigint, target_item bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.owner_variable_offers(subject uuid, target_store bigint, after_id bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT coalesce(jsonb_agg(page.offer ORDER BY page.id),'[]'::jsonb)
 FROM (SELECT o.id,catalog.owner_variable_offer(subject,target_store,o.id) AS offer
  FROM catalog.owner_items_all o JOIN catalog.store_items i ON i.id=o.id AND i.store_id=o.store_id
  JOIN inventory.variable_sale_units v ON v.stock_id=i.stock_id
  WHERE o.provider_subject=subject AND o.store_id=target_store AND o.id>after_id
  ORDER BY o.id LIMIT 24) page;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.owner_variable_offers(subject uuid, target_store bigint, after_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.owner_variable_offers(subject uuid, target_store bigint, after_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.public_variable_offer(target_store bigint, target_item bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('storeId',i.store_id,'itemId',i.id,'title',p.title,'kind',v.kind,
  'baseUnit',inventory.measured_base_unit(v.kind),'basisBase',v.basis_base,
  'rateMinor',i.price_minor,'currency',i.currency,'revision',terms.revision::text,
  'availableBase',greatest(inventory.saleable_lot_qty(s.id,s.available_qty),b.max_qty),
  'centralAvailableBase',inventory.saleable_lot_qty(s.id,s.available_qty),
  'pickupStock',coalesce(b.balances,'[]'::jsonb))
 FROM merchants.direct_stores store
 JOIN catalog.store_items i ON i.store_id=store.id AND i.available
 JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
 JOIN catalog.variants variant ON variant.id=k.variant_id AND variant.store_id=k.store_id
 JOIN catalog.effective_products p ON p.id=variant.product_id AND p.store_id=variant.store_id
 JOIN inventory.stock s ON s.id=i.stock_id
 JOIN inventory.variable_sale_units v ON v.stock_id=s.id
 JOIN catalog.variable_offer_terms terms ON terms.item_id=i.id
 CROSS JOIN LATERAL (
  SELECT max(inventory.saleable_lot_qty(located.id,located.available_qty)) AS max_qty,
   jsonb_agg(jsonb_build_object('branchId',located.branch_id,
     'availableBase',inventory.saleable_lot_qty(located.id,located.available_qty)) ORDER BY located.branch_id) AS balances
  FROM inventory.stock located JOIN merchants.available_pickup_branches pub
   ON pub.store_id=located.branch_store_id AND pub.id=located.branch_id
  WHERE store.pickup_enabled AND located.parent_stock_id=s.id
   AND inventory.saleable_lot_qty(located.id,located.available_qty)>0
 ) b
 WHERE store.id=target_store AND i.id=target_item
  AND greatest(inventory.saleable_lot_qty(s.id,s.available_qty),b.max_qty)>0;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.public_variable_offer(target_store bigint, target_item bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.public_variable_offer(target_store bigint, target_item bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.public_variable_offers(target_store bigint, after_id bigint, code text) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT coalesce(jsonb_agg(page.offer ORDER BY page.id),'[]'::jsonb)
 FROM (SELECT i.id,catalog.public_variable_offer(target_store,i.id) AS offer
  FROM catalog.store_items i JOIN inventory.variable_sale_units v ON v.stock_id=i.stock_id
  WHERE i.store_id=target_store AND i.id>after_id AND
    (code IS NULL OR (catalog.valid_gtin(code) AND EXISTS(SELECT FROM catalog.effective_sku_gtins g
      WHERE g.store_id=i.store_id AND g.sku_id=i.sku_id AND g.gtin=code)))
    AND catalog.public_variable_offer(target_store,i.id) IS NOT NULL
  ORDER BY i.id LIMIT 24) page;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.public_variable_offers(target_store bigint, after_id bigint, code text) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.public_variable_offers(target_store bigint, after_id bigint, code text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.update_variable_sale_offer(subject uuid, target_store bigint, target_item bigint, request_key uuid, expected_revision bigint, kind text, rate bigint, currency text, available boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE actor bigint; s inventory.stock%ROWTYPE; i catalog.store_items%ROWTYPE;
 prior catalog.variable_offer_update_receipts%ROWTYPE; title text; result bigint; terms_revision bigint;
BEGIN
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid
  OR expected_revision IS NULL OR expected_revision<1 OR kind IS NULL OR kind NOT IN ('mass','volume','length')
  OR rate IS NULL OR rate NOT BETWEEN 0 AND 9007199254740991 OR currency IS NULL OR currency !~ '^[A-Z]{3}$'
  OR available IS NULL THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('catalog.variable-update:'||request_key::text,0));
 SELECT m.person_id INTO actor FROM merchants.store_owners o
 JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 JOIN identity.identity_links l ON l.person_id=m.person_id
 JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
 WHERE l.provider_subject=subject AND o.store_id=target_store FOR SHARE OF o,m,l,g;
 IF NOT FOUND THEN RETURN NULL; END IF;
 SELECT * INTO prior FROM catalog.variable_offer_update_receipts WHERE request_id=request_key;
 IF FOUND THEN
  IF (prior.actor_id,prior.store_id,prior.item_id,prior.expected_revision,prior.kind,prior.rate_minor,prior.currency,prior.available)
    IS DISTINCT FROM (actor,target_store,target_item,expected_revision,kind,rate,currency,available)
  THEN RETURN '409'::jsonb; END IF;
  RETURN jsonb_build_object('requestId',request_key,'storeId',target_store,'itemId',target_item,'revision',prior.result_revision::text);
 END IF;
 SELECT stock.* INTO s FROM inventory.stock stock JOIN catalog.store_items offer ON offer.stock_id=stock.id
 JOIN inventory.variable_sale_units v ON v.stock_id=stock.id AND v.kind=$6
 WHERE offer.store_id=target_store AND offer.id=target_item FOR UPDATE OF stock;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO STRICT i FROM catalog.store_items WHERE id=target_item AND store_id=target_store FOR UPDATE;
 SELECT revision INTO STRICT terms_revision FROM catalog.variable_offer_terms WHERE item_id=i.id;
 IF terms_revision<>expected_revision OR terms_revision=9223372036854775807
   OR i.revision=9223372036854775807 THEN RETURN '409'::jsonb; END IF;
 SELECT p.title INTO STRICT title FROM catalog.store_skus k
 JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
 JOIN catalog.effective_products p ON p.id=v.product_id AND p.store_id=v.store_id
 WHERE k.id=i.sku_id AND k.store_id=target_store;
 IF (i.price_minor,i.currency,i.available) IS NOT DISTINCT FROM (rate,currency,available) THEN
  result:=terms_revision;
 ELSE
  result:=catalog.update_store_item(subject,target_store,target_item,i.revision,title,s.unit,rate,currency,s.available_qty,available);
  IF result<=0 THEN RETURN '409'::jsonb; END IF;
  SELECT revision INTO STRICT result FROM catalog.variable_offer_terms WHERE item_id=i.id;
 END IF;
 INSERT INTO catalog.variable_offer_update_receipts VALUES
  (request_key,actor,target_store,target_item,expected_revision,kind,rate,currency,available,result);
 RETURN jsonb_build_object('requestId',request_key,'storeId',target_store,'itemId',target_item,'revision',result::text);
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.update_variable_sale_offer(subject uuid, target_store bigint, target_item bigint, request_key uuid, expected_revision bigint, kind text, rate bigint, currency text, available boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.update_variable_sale_offer(subject uuid, target_store bigint, target_item bigint, request_key uuid, expected_revision bigint, kind text, rate bigint, currency text, available boolean) TO scope_runtime;
