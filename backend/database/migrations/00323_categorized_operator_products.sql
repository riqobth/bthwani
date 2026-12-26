-- +goose Up
-- Operator creation and its category are one durable, replayable command.
CREATE TABLE catalog.shared_product_creations (
 request_id uuid PRIMARY KEY, actor uuid NOT NULL, payload jsonb NOT NULL, receipt jsonb NOT NULL,
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
REVOKE ALL ON catalog.shared_product_creations FROM PUBLIC,scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION catalog.create_categorized_shared_product(subject uuid,request_key uuid,category bigint,
 product_title text,product_brand text,variant_label text,attrs jsonb,code text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE prior catalog.shared_product_creations%ROWTYPE; payload_value jsonb; result jsonb; assigned jsonb;
BEGIN
 IF NOT catalog.lock_category_operator(subject) THEN RETURN NULL; END IF;
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000' OR category IS NULL OR category<1
 THEN RETURN '400'::jsonb; END IF;
 payload_value:=jsonb_build_object('category',category,'title',product_title,'brand',product_brand,
  'label',variant_label,'attributes',attrs,'gtin',code);
 PERFORM pg_advisory_xact_lock(hashtextextended('catalog.shared-product-create:'||request_key::text,0));
 SELECT * INTO prior FROM catalog.shared_product_creations WHERE request_id=request_key;
 IF FOUND THEN
  IF prior.actor<>subject OR prior.payload<>payload_value THEN RETURN '409'::jsonb; END IF;
  RETURN prior.receipt;
 END IF;
 PERFORM 1 FROM catalog.product_categories WHERE id=category AND active FOR SHARE;
 IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
 result:=catalog.save_shared_product(subject,0,0,product_title,product_brand,variant_label,attrs,code);
 IF jsonb_typeof(result)<>'object' OR result IS NULL THEN RETURN result; END IF;
 assigned:=catalog.assign_product_category(subject,(result->>'productId')::bigint,
  (result->>'revision')::bigint,category);
 IF jsonb_typeof(assigned)<>'object' OR assigned IS NULL THEN
  RAISE EXCEPTION 'Category assignment failed during product creation';
 END IF;
 result:=catalog.shared_variant_json((result->>'variantId')::bigint);
 INSERT INTO catalog.shared_product_creations(request_id,actor,payload,receipt)
 VALUES(request_key,subject,payload_value,result);
 RETURN result;
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION catalog.add_shared_product_variant(subject uuid,target_product bigint,expected bigint,
 product_title text,product_brand text,variant_label text,attrs jsonb,code text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
REVOKE ALL ON FUNCTION catalog.save_shared_product(uuid,bigint,bigint,text,text,text,jsonb,text) FROM PUBLIC,scope_runtime;
REVOKE ALL ON FUNCTION catalog.create_categorized_shared_product(uuid,uuid,bigint,text,text,text,jsonb,text),
 catalog.add_shared_product_variant(uuid,bigint,bigint,text,text,text,jsonb,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION catalog.create_categorized_shared_product(uuid,uuid,bigint,text,text,text,jsonb,text),
 catalog.add_shared_product_variant(uuid,bigint,bigint,text,text,text,jsonb,text) TO scope_runtime;
-- +goose Down
-- Preserve product identities and creation receipts through forward recovery.
