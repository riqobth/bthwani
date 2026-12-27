-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION catalog.add_shared_product_variant(subject uuid, target_product bigint, expected bigint, product_title text, product_brand text, variant_label text, attrs jsonb, code text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE category bigint; current_category bigint;
BEGIN
 IF NOT catalog.lock_category_operator(subject) THEN RETURN NULL; END IF;
 IF target_product IS NULL OR target_product<1 THEN RETURN '400'::jsonb; END IF;
 SELECT category_id INTO category FROM catalog.shared_products WHERE id=target_product AND scope_store_id IS NULL;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF category IS NULL THEN RETURN '409'::jsonb; END IF;
 PERFORM 1 FROM catalog.product_categories WHERE id=category AND active FOR SHARE;
 IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
 SELECT category_id INTO current_category FROM catalog.shared_products
 WHERE id=target_product AND scope_store_id IS NULL FOR UPDATE;
 IF NOT FOUND OR current_category IS DISTINCT FROM category THEN RETURN '409'::jsonb; END IF;
 RETURN catalog.save_shared_product(subject,target_product,expected,product_title,product_brand,variant_label,attrs,code);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.add_shared_product_variant(subject uuid, target_product bigint, expected bigint, product_title text, product_brand text, variant_label text, attrs jsonb, code text) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.add_shared_product_variant(subject uuid, target_product bigint, expected bigint, product_title text, product_brand text, variant_label text, attrs jsonb, code text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.save_shared_product(subject uuid, target_product bigint, expected bigint, product_title text, product_brand text, variant_label text, attrs jsonb, code text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE product bigint; variant bigint; rev bigint;
BEGIN
 IF NOT catalog.shared_operator(subject) THEN RETURN NULL; END IF;
 IF product_title IS NULL OR char_length(product_title) NOT BETWEEN 1 AND 120 OR product_title<>btrim(product_title)
 OR product_brand IS NULL OR char_length(product_brand)>120 OR product_brand<>btrim(product_brand)
 OR product_title ~ '[[:cntrl:]]' OR product_brand ~ '[[:cntrl:]]'
 OR variant_label IS NULL OR char_length(variant_label) NOT BETWEEN 1 AND 120 OR variant_label<>btrim(variant_label)
 OR char_length(product_title)+char_length(variant_label)+3>120
 OR variant_label ~ '[[:cntrl:]]' OR attrs IS NULL OR jsonb_typeof(attrs)<>'object' OR octet_length(attrs::text)>2048
 OR EXISTS(SELECT FROM jsonb_each(attrs) a WHERE jsonb_typeof(a.value) NOT IN ('string','number','boolean'))
 OR code IS NULL OR (code<>'' AND NOT catalog.valid_gtin(code)) THEN RETURN '400'::jsonb; END IF;
 IF target_product=0 THEN
  INSERT INTO catalog.shared_products(title,brand) VALUES(product_title,product_brand) RETURNING id INTO product;
 ELSE
  SELECT id,revision INTO product,rev FROM catalog.shared_products WHERE id=target_product FOR UPDATE;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  IF expected IS NULL OR expected<>rev THEN RETURN '409'::jsonb; END IF;
  IF NOT EXISTS(SELECT FROM catalog.shared_products WHERE id=product AND title=product_title AND brand=product_brand)
  THEN RETURN '409'::jsonb; END IF;
 END IF;
 INSERT INTO catalog.shared_variants(product_id,label,attributes,gtin)
 VALUES(product,variant_label,attrs,nullif(code,'')) RETURNING id INTO variant;
 IF target_product<>0 THEN UPDATE catalog.shared_products SET revision=revision+1 WHERE id=product; END IF;
 INSERT INTO catalog.shared_catalogue_events(product_id,actor,action,details)
 VALUES(product,subject,'create_variant',catalog.shared_variant_json(variant));
 RETURN catalog.shared_variant_json(variant);
EXCEPTION WHEN unique_violation THEN RETURN '409'::jsonb;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.save_shared_product(subject uuid, target_product bigint, expected bigint, product_title text, product_brand text, variant_label text, attrs jsonb, code text) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION catalog.set_variant_scope() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 SELECT scope_store_id INTO NEW.scope_store_id FROM catalog.shared_products WHERE id=NEW.product_id;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.set_variant_scope() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION catalog.shared_variant_json(target bigint) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('productId',p.id,'variantId',v.id,'title',p.title,'brand',p.brand,
  'label',v.label,'attributes',v.attributes,'gtin',coalesce(v.gtin,''),'revision',p.revision::text,
  'scopeStoreId',p.scope_store_id,'categoryId',p.category_id)
 FROM catalog.shared_variants v JOIN catalog.shared_products p ON p.id=v.product_id WHERE v.id=target;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.shared_variant_json(target bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION catalog.shared_variant_stores(subject uuid, target bigint, after_id bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result jsonb;
BEGIN
 IF NOT catalog.shared_operator(subject) THEN RETURN NULL; END IF;
 IF NOT EXISTS(SELECT FROM catalog.shared_variants WHERE id=target) THEN RETURN '404'::jsonb; END IF;
 IF after_id IS NULL OR after_id<0 THEN RETURN '400'::jsonb; END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('storeId',s.id,'name',s.name) ORDER BY s.id),'[]'::jsonb)
 INTO result FROM (SELECT st.id,st.name FROM merchants.stores st
 JOIN catalog.products p ON p.store_id=st.id AND p.shared_variant_id=target
 WHERE st.id>after_id ORDER BY st.id LIMIT 50) s;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.shared_variant_stores(subject uuid, target bigint, after_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.shared_variant_stores(subject uuid, target bigint, after_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.update_shared_product(subject uuid, target bigint, expected bigint, new_title text, new_brand text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE p catalog.shared_products%ROWTYPE;
BEGIN
 IF NOT catalog.shared_operator(subject) THEN RETURN NULL; END IF;
 IF new_title IS NULL OR char_length(new_title) NOT BETWEEN 1 AND 120 OR new_title<>btrim(new_title)
 OR new_brand IS NULL OR char_length(new_brand)>120 OR new_brand<>btrim(new_brand)
 OR new_title ~ '[[:cntrl:]]' OR new_brand ~ '[[:cntrl:]]' THEN RETURN '400'::jsonb; END IF;
 SELECT * INTO p FROM catalog.shared_products WHERE id=target FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF expected IS NULL OR expected<>p.revision THEN RETURN '409'::jsonb; END IF;
 IF EXISTS(SELECT FROM catalog.shared_variants WHERE product_id=target AND char_length(new_title)+char_length(label)+3>120)
 THEN RETURN '400'::jsonb; END IF;
 IF (p.title,p.brand)=(new_title,new_brand) THEN RETURN jsonb_build_object('revision',p.revision::text); END IF;
 UPDATE catalog.shared_products SET title=new_title,brand=new_brand,revision=revision+1 WHERE id=target;
 UPDATE catalog.store_items i SET revision=i.revision+1 FROM catalog.store_skus k
 JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
 JOIN catalog.products pr ON pr.id=v.product_id AND pr.store_id=v.store_id
 JOIN catalog.shared_variants sv ON sv.id=pr.shared_variant_id
 WHERE i.sku_id=k.id AND sv.product_id=target;
 INSERT INTO catalog.shared_catalogue_events(product_id,actor,action,details)
 VALUES(target,subject,'update_product',jsonb_build_object('title',new_title,'brand',new_brand));
 RETURN jsonb_build_object('revision',(p.revision+1)::text);
EXCEPTION WHEN unique_violation THEN RETURN '409'::jsonb;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.update_shared_product(subject uuid, target bigint, expected bigint, new_title text, new_brand text) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.update_shared_product(subject uuid, target bigint, expected bigint, new_title text, new_brand text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.update_shared_variant(subject uuid, target bigint, expected bigint, new_label text, attrs jsonb, code text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE v catalog.shared_variants%ROWTYPE; p catalog.shared_products%ROWTYPE; store bigint;
BEGIN
 IF NOT catalog.shared_operator(subject) THEN RETURN NULL; END IF;
 IF new_label IS NULL OR char_length(new_label) NOT BETWEEN 1 AND 120 OR new_label<>btrim(new_label)
 OR new_label ~ '[[:cntrl:]]' OR attrs IS NULL OR jsonb_typeof(attrs)<>'object' OR octet_length(attrs::text)>2048
 OR EXISTS(SELECT FROM jsonb_each(attrs) a WHERE jsonb_typeof(a.value) NOT IN ('string','number','boolean'))
 OR code IS NULL OR (code<>'' AND NOT catalog.valid_gtin(code)) THEN RETURN '400'::jsonb; END IF;
 SELECT * INTO v FROM catalog.shared_variants WHERE id=target;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO p FROM catalog.shared_products WHERE id=v.product_id FOR UPDATE;
 SELECT * INTO v FROM catalog.shared_variants WHERE id=target FOR UPDATE;
 IF expected IS NULL OR expected<>p.revision THEN RETURN '409'::jsonb; END IF;
 IF char_length(p.title)+char_length(new_label)+3>120 THEN RETURN '400'::jsonb; END IF;
 IF (v.label,v.attributes,coalesce(v.gtin,''))=(new_label,attrs,code) THEN RETURN catalog.shared_variant_json(target); END IF;
 FOR store IN SELECT DISTINCT store_id FROM catalog.products WHERE shared_variant_id=target ORDER BY store_id LOOP
  PERFORM pg_advisory_xact_lock(hashtextextended('catalog.gtin:'||store::text,0));
  IF code<>'' AND EXISTS(SELECT FROM catalog.effective_sku_gtins g
   JOIN catalog.store_skus k ON k.id=g.sku_id
   JOIN catalog.variants sv ON sv.id=k.variant_id AND sv.store_id=k.store_id
   JOIN catalog.products sp ON sp.id=sv.product_id AND sp.store_id=sv.store_id
   WHERE g.store_id=store AND g.gtin=code AND sp.shared_variant_id IS DISTINCT FROM target)
  THEN RETURN '409'::jsonb; END IF;
 END LOOP;
 UPDATE catalog.shared_variants SET label=new_label,attributes=attrs,gtin=nullif(code,'') WHERE id=target;
 UPDATE catalog.shared_products SET revision=revision+1 WHERE id=p.id;
 UPDATE catalog.store_items i SET revision=i.revision+1 FROM catalog.store_skus k
 JOIN catalog.variants sv ON sv.id=k.variant_id AND sv.store_id=k.store_id
 JOIN catalog.products sp ON sp.id=sv.product_id AND sp.store_id=sv.store_id
 WHERE i.sku_id=k.id AND sp.shared_variant_id=target;
 INSERT INTO catalog.shared_catalogue_events(product_id,actor,action,details)
 VALUES(p.id,subject,'update_variant',catalog.shared_variant_json(target));
 RETURN catalog.shared_variant_json(target);
EXCEPTION WHEN unique_violation THEN RETURN '409'::jsonb;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.update_shared_variant(subject uuid, target bigint, expected bigint, new_label text, attrs jsonb, code text) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.update_shared_variant(subject uuid, target bigint, expected bigint, new_label text, attrs jsonb, code text) TO scope_runtime;
