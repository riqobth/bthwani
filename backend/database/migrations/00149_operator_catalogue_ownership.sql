-- +goose Up
CREATE TABLE catalog.shared_variant_images (
 variant_id bigint PRIMARY KEY REFERENCES catalog.shared_variants(id),
 content bytea,
 digest text,
 CHECK ((content IS NULL AND digest IS NULL) OR
  (content IS NOT NULL AND digest IS NOT NULL AND octet_length(content) BETWEEN 16 AND 2097152
   AND substring(content FROM 1 FOR 3)=decode('ffd8ff','hex') AND digest=encode(sha256(content),'hex')))
);
REVOKE ALL ON catalog.shared_variant_images FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.operator_variant_image(subject uuid,variant bigint) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE result jsonb;
BEGIN
 IF NOT catalog.shared_operator(subject) THEN RETURN NULL; END IF;
 IF NOT EXISTS(SELECT FROM catalog.shared_variants WHERE id=variant) THEN RETURN '404'::jsonb; END IF;
 SELECT jsonb_build_object('digest',coalesce(i.digest,''),'base64',coalesce(replace(encode(i.content,'base64'),chr(10),''),'')) INTO result
 FROM catalog.shared_variant_images i WHERE i.variant_id=variant;
 RETURN coalesce(result,'{"digest":"","base64":""}'::jsonb);
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION catalog.set_operator_variant_image(subject uuid,variant bigint,expected text,content_value bytea) RETURNS integer
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE old_digest text; next_digest text;
BEGIN
 IF NOT catalog.shared_operator(subject) THEN RETURN 403; END IF;
 IF expected IS NULL OR (expected<>'' AND expected !~ '^[0-9a-f]{64}$') OR content_value IS NULL
 OR octet_length(content_value)>2097152 OR (octet_length(content_value)>0 AND
 (octet_length(content_value)<16 OR substring(content_value FROM 1 FOR 3)<>decode('ffd8ff','hex'))) THEN RETURN 400; END IF;
 PERFORM 1 FROM catalog.shared_variants WHERE id=variant FOR UPDATE;
 IF NOT FOUND THEN RETURN 404; END IF;
 SELECT digest INTO old_digest FROM catalog.shared_variant_images WHERE variant_id=variant;
 old_digest:=coalesce(old_digest,'');
 next_digest:=CASE WHEN octet_length(content_value)=0 THEN '' ELSE encode(sha256(content_value),'hex') END;
 IF old_digest<>next_digest AND old_digest<>expected THEN RETURN 409; END IF;
 INSERT INTO catalog.shared_variant_images(variant_id,content,digest)
 VALUES(variant,nullif(content_value,''::bytea),nullif(next_digest,''))
 ON CONFLICT(variant_id) DO UPDATE SET content=excluded.content,digest=excluded.digest;
 RETURN 200;
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION catalog.effective_item_images(target_store bigint)
RETURNS TABLE(item_id bigint,content bytea,digest text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT i.id,CASE WHEN shared.variant_id IS NOT NULL THEN shared.content ELSE local.content END,
 CASE WHEN shared.variant_id IS NOT NULL THEN shared.digest ELSE local.digest END
 FROM catalog.store_items i
 JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
 JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
 JOIN catalog.products p ON p.id=v.product_id AND p.store_id=v.store_id
 LEFT JOIN catalog.shared_variant_images shared ON shared.variant_id=p.shared_variant_id
 LEFT JOIN catalog.sku_images local ON local.sku_id=i.sku_id AND local.store_id=i.store_id
 WHERE i.store_id=target_store AND catalog.public_image_visible(target_store,i.id)
 AND (CASE WHEN shared.variant_id IS NOT NULL THEN shared.digest ELSE local.digest END) IS NOT NULL;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.public_item_images_for(target_store bigint,items bigint[]) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT coalesce(jsonb_agg(jsonb_build_object('itemId',im.item_id,'digest',im.digest) ORDER BY im.item_id),'[]'::jsonb)
 FROM catalog.effective_item_images(target_store) im WHERE cardinality(items) BETWEEN 1 AND 24 AND im.item_id=ANY(items);
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.public_item_images(target_store bigint) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT coalesce(jsonb_agg(jsonb_build_object('itemId',im.item_id,'digest',im.digest) ORDER BY im.item_id),'[]'::jsonb)
 FROM catalog.effective_item_images(target_store) im;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.public_item_image(target_store bigint,target_item bigint,version text) RETURNS bytea
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT im.content FROM catalog.effective_item_images(target_store) im WHERE im.item_id=target_item AND im.digest=version;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.operator_variant_image(uuid,bigint),catalog.set_operator_variant_image(uuid,bigint,text,bytea),
 catalog.effective_item_images(bigint) FROM PUBLIC,scope_runtime;
GRANT EXECUTE ON FUNCTION catalog.operator_variant_image(uuid,bigint),catalog.set_operator_variant_image(uuid,bigint,text,bytea) TO scope_runtime;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.update_item(
    subject uuid,
    target_store bigint,
    target_item bigint,
    expected bigint,
    item_title text,
    item_unit text,
    item_price bigint,
    item_currency text,
    item_stock integer,
    item_available boolean
)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    current_item catalog.store_items%ROWTYPE;
    current_stock integer;
    current_title text;
BEGIN
    -- Scope the initial stock lock; repeat authorization when locking the offer.
    PERFORM s.id
    FROM inventory.stock s
    JOIN catalog.store_items i ON i.stock_id=s.id
    JOIN merchants.store_owners o ON o.store_id=i.store_id
    JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
    JOIN identity.identity_links l ON l.person_id=m.person_id
    JOIN identity.store_access_grants g ON g.store_id=i.store_id AND g.person_id=m.person_id AND g.revoked_at IS NULL
    WHERE l.provider_subject=subject AND i.store_id=target_store AND i.id=target_item
    FOR UPDATE OF s;
    IF NOT FOUND THEN RETURN 0; END IF;
    SELECT i.* INTO current_item
    FROM catalog.store_items i
    JOIN merchants.store_owners o ON o.store_id = i.store_id
    JOIN merchants.merchants m ON m.id = o.merchant_id AND m.state = 'active'
    JOIN identity.identity_links l ON l.person_id = m.person_id
    JOIN identity.store_access_grants g ON g.store_id = i.store_id AND g.person_id = m.person_id AND g.revoked_at IS NULL
    WHERE l.provider_subject = subject AND i.store_id = target_store AND i.id = target_item
    FOR UPDATE OF i;
    IF NOT FOUND THEN RETURN 0; END IF;

    SELECT available_qty INTO STRICT current_stock FROM inventory.stock WHERE id = current_item.stock_id;
    SELECT p.title INTO STRICT current_title
    FROM catalog.store_items i
    JOIN catalog.store_skus k ON k.id = i.sku_id AND k.store_id = i.store_id
    JOIN catalog.variants v ON v.id = k.variant_id AND v.store_id = k.store_id
    JOIN catalog.effective_products p ON p.id = v.product_id AND p.store_id = v.store_id
    WHERE i.id = target_item;
    IF item_title<>current_title
    THEN RETURN -1; END IF;
    IF current_item.revision <> expected THEN
        IF current_item.revision - 1 = expected AND
           (current_title, current_item.unit, current_item.price_minor, current_item.currency, current_stock, current_item.available)
            = (item_title, item_unit, item_price, item_currency, item_stock, item_available)
        THEN
            RETURN current_item.revision;
        END IF;
        RETURN -1;
    END IF;

    -- A shared stock's unit cannot be changed by a single offer editor.
    IF item_unit <> current_item.unit THEN
        IF EXISTS (SELECT FROM catalog.store_items WHERE stock_id=current_item.stock_id AND id<>target_item)
           OR EXISTS (SELECT FROM inventory.stock WHERE parent_stock_id=current_item.stock_id)
           OR EXISTS (SELECT FROM inventory.reservations WHERE stock_id=current_item.stock_id AND state='held')
        THEN RETURN -1; END IF;
    END IF;
    UPDATE catalog.store_items
    SET unit = item_unit,
        price_minor = item_price,
        currency = item_currency,
        available = item_available
    WHERE id = target_item;
    PERFORM inventory.recount_available(current_item.stock_id, item_unit, item_stock);
    PERFORM catalog.bump_stock_offer_revisions(current_item.stock_id);
    RETURN expected + 1;
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION catalog.operator_link_shared_identity(subject uuid,target_store bigint,target_item bigint,variant bigint,expected bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE i catalog.store_items%ROWTYPE; p catalog.products%ROWTYPE; sku uuid; code text; shared_code text; product bigint;
BEGIN
 IF NOT catalog.shared_operator(subject) THEN RETURN NULL; END IF;
 SELECT v.product_id,v.gtin INTO product,shared_code FROM catalog.shared_variants v
 JOIN catalog.shared_products sp ON sp.id=v.product_id WHERE v.id=variant FOR SHARE OF v,sp;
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
-- +goose StatementBegin
CREATE FUNCTION catalog.operator_legacy_catalogue(subject uuid,after_id bigint) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE result jsonb;
BEGIN
 IF NOT catalog.shared_operator(subject) THEN RETURN NULL; END IF;
 IF after_id IS NULL OR after_id<0 THEN RETURN '400'::jsonb; END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('itemId',x.id,'storeId',x.store_id,'storeName',x.name,
  'title',x.title,'gtin',coalesce(x.gtin,''),'revision',x.revision::text) ORDER BY x.id),'[]'::jsonb) INTO result
 FROM (
  SELECT i.id,i.store_id,st.name,p.title,g.gtin,i.revision FROM catalog.store_items i
  JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
  JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
  JOIN catalog.products p ON p.id=v.product_id AND p.store_id=v.store_id
  JOIN merchants.stores st ON st.id=i.store_id
  LEFT JOIN catalog.sku_gtins g ON g.sku_id=k.id
  WHERE p.shared_variant_id IS NULL AND i.id>after_id ORDER BY i.id LIMIT 50
 ) x;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.operator_link_shared_identity(uuid,bigint,bigint,bigint,bigint),
 catalog.operator_legacy_catalogue(uuid,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION catalog.operator_link_shared_identity(uuid,bigint,bigint,bigint,bigint),
 catalog.operator_legacy_catalogue(uuid,bigint) TO scope_runtime;
-- Shared offer commands retain their original terms independently of mutable stock.
CREATE TABLE catalog.shared_catalogue_offer_intents (
 offer_id bigint PRIMARY KEY REFERENCES catalog.store_items(id),
 variant_id bigint NOT NULL REFERENCES catalog.shared_variants(id),
 unit text NOT NULL,
 price_minor bigint NOT NULL,
 currency text NOT NULL,
 stock_qty integer NOT NULL,
 available boolean NOT NULL
);
REVOKE ALL ON catalog.shared_catalogue_offer_intents FROM PUBLIC,scope_runtime;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.create_shared_catalogue_offer(subject uuid,target_store bigint,variant bigint,
 request_key uuid,unit text,price bigint,currency text,quantity integer,available boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE merchant bigint; code text; result bigint; intent record; product uuid; local_variant uuid; sku uuid; stock uuid;
BEGIN
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid OR unit IS NULL
 OR char_length(unit) NOT BETWEEN 1 AND 40 OR unit<>btrim(unit) OR unit ~ '[[:cntrl:]]'
 OR price IS NULL OR price NOT BETWEEN 0 AND 9007199254740991 OR currency IS NULL OR currency !~ '^[A-Z]{3}$'
 OR quantity IS NULL OR quantity<0 OR available IS NULL THEN RETURN '400'::jsonb; END IF;
 SELECT m.id INTO merchant FROM merchants.store_owners o JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 JOIN identity.identity_links l ON l.person_id=m.person_id
 JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
 WHERE l.provider_subject=subject AND o.store_id=target_store FOR UPDATE OF m FOR SHARE OF o,l,g;
 IF NOT FOUND THEN RETURN NULL; END IF;
 SELECT i.id,coalesce(n.variant_id,p.shared_variant_id) AS variant_id,
  CASE WHEN n.offer_id IS NOT NULL THEN 'shared' ELSE e.creation_scope END AS scope,
  coalesce(n.unit,e.unit) AS unit,coalesce(n.price_minor,e.price_minor) AS price_minor,
  coalesce(n.currency,e.currency) AS currency,coalesce(n.stock_qty,e.stock_qty) AS stock_qty,
  coalesce(n.available,e.available) AS available INTO intent
 FROM catalog.store_items i
 JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
 JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
 JOIN catalog.products p ON p.id=v.product_id AND p.store_id=v.store_id
 LEFT JOIN catalog.shared_catalogue_offer_intents n ON n.offer_id=i.id
 LEFT JOIN catalog.private_offer_intents e ON e.offer_id=i.id
 WHERE i.request_id=request_key AND i.store_id=target_store;
 IF FOUND THEN
  IF intent.scope IS DISTINCT FROM 'shared' OR intent.variant_id IS DISTINCT FROM variant OR
   (intent.unit,intent.price_minor,intent.currency,intent.stock_qty,intent.available)
   IS DISTINCT FROM (unit,price,currency,quantity,available) THEN RETURN '409'::jsonb; END IF;
  RETURN jsonb_build_object('storeId',target_store,'itemId',intent.id,'variantId',variant,'requestId',request_key);
 END IF;
 IF EXISTS(SELECT FROM catalog.store_items WHERE request_id=request_key) THEN RETURN '409'::jsonb; END IF;
 SELECT v.gtin INTO code FROM catalog.shared_variants v JOIN catalog.shared_products p ON p.id=v.product_id
 WHERE v.id=variant FOR SHARE OF v,p;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('catalog.gtin:'||target_store::text,0));
 IF EXISTS(SELECT FROM catalog.products WHERE store_id=target_store AND shared_variant_id=variant)
 OR (code IS NOT NULL AND EXISTS(SELECT FROM catalog.effective_sku_gtins WHERE store_id=target_store AND gtin=code))
 THEN RETURN '409'::jsonb; END IF;
 INSERT INTO catalog.products(store_id,shared_variant_id) VALUES(target_store,variant) RETURNING id INTO product;
 INSERT INTO catalog.variants(product_id,store_id) VALUES(product,target_store) RETURNING id INTO local_variant;
 INSERT INTO catalog.store_skus(variant_id,store_id) VALUES(local_variant,target_store) RETURNING id INTO sku;
 stock:=inventory.initialize_available(sku,unit,quantity);
 LOOP
  INSERT INTO catalog.store_items(id,store_id,request_id,sku_id,stock_id,unit,price_minor,currency,available)
  VALUES(nextval('catalog.item_ids'),target_store,request_key,sku,stock,unit,price,currency,available)
  ON CONFLICT(id) DO NOTHING RETURNING id INTO result;
  EXIT WHEN FOUND;
 END LOOP;
 INSERT INTO catalog.shared_catalogue_offer_intents(offer_id,variant_id,unit,price_minor,currency,stock_qty,available)
 VALUES(result,variant,unit,price,currency,quantity,available);
 RETURN jsonb_build_object('storeId',target_store,'itemId',result,'variantId',variant,'requestId',request_key);
EXCEPTION WHEN unique_violation THEN RETURN '409'::jsonb;
END;
$$;
-- +goose StatementEnd
-- Retire direct runtime access to private identity writes.

REVOKE EXECUTE ON FUNCTION catalog.create_item(uuid,bigint,uuid,text,text,bigint,text,integer,boolean),
 catalog.set_owner_gtin(uuid,bigint,bigint,text,text),catalog.set_owner_image(uuid,bigint,bigint,text,bytea),
 catalog.link_shared_identity(uuid,bigint,bigint,bigint,bigint) FROM scope_runtime;
-- +goose Down
-- Preserve existing identities, images and Store records during forward recovery.
