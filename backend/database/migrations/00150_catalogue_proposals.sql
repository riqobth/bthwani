-- +goose Up
-- A single catalogue holds both public identities and identities restricted to one Store.
ALTER TABLE catalog.shared_products ADD COLUMN scope_store_id bigint REFERENCES merchants.stores(id);
DROP INDEX catalog.shared_product_name;
CREATE UNIQUE INDEX catalogue_product_name_scope ON catalog.shared_products
 (coalesce(scope_store_id,0),lower(title),lower(brand));
ALTER TABLE catalog.shared_variants ADD COLUMN scope_store_id bigint REFERENCES merchants.stores(id);
ALTER TABLE catalog.shared_variants DROP CONSTRAINT shared_variants_gtin_key;
CREATE UNIQUE INDEX catalogue_gtin_scope ON catalog.shared_variants(coalesce(scope_store_id,0),gtin) WHERE gtin IS NOT NULL;
-- +goose StatementBegin
CREATE FUNCTION catalog.set_variant_scope() RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog AS $$
BEGIN
 SELECT scope_store_id INTO NEW.scope_store_id FROM catalog.shared_products WHERE id=NEW.product_id;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
CREATE TRIGGER catalogue_variant_scope BEFORE INSERT OR UPDATE OF product_id,scope_store_id ON catalog.shared_variants
 FOR EACH ROW EXECUTE FUNCTION catalog.set_variant_scope();

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.shared_variant_json(target bigint) RETURNS jsonb
LANGUAGE sql STABLE SET search_path=pg_catalog AS $$
 SELECT jsonb_build_object('productId',p.id,'variantId',v.id,'title',p.title,'brand',p.brand,
  'label',v.label,'attributes',v.attributes,'gtin',coalesce(v.gtin,''),'revision',p.revision::text,
  'scopeStoreId',p.scope_store_id)
 FROM catalog.shared_variants v JOIN catalog.shared_products p ON p.id=v.product_id WHERE v.id=target;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.shared_catalogue_page(subject uuid,target_store bigint,term text,after_id bigint)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE result jsonb;
BEGIN
 IF (target_store IS NULL AND NOT catalog.shared_operator(subject)) OR
    (target_store IS NOT NULL AND NOT catalog.shared_store_access(subject,target_store)) THEN RETURN NULL; END IF;
 IF term IS NULL OR char_length(term)>120 OR after_id IS NULL OR after_id<0 THEN RETURN NULL; END IF;
 SELECT coalesce(jsonb_agg(catalog.shared_variant_json(x.id) ORDER BY x.id),'[]'::jsonb) INTO result
 FROM (SELECT v.id FROM catalog.shared_variants v JOIN catalog.shared_products p ON p.id=v.product_id
 WHERE (p.scope_store_id IS NULL OR p.scope_store_id=target_store) AND v.id>after_id
 AND (term='' OR strpos(lower(p.title||' '||p.brand||' '||v.label),lower(term))>0 OR v.gtin=term)
 ORDER BY v.id LIMIT 50) x;
 RETURN result;
END;
$$;
-- +goose StatementEnd
CREATE TABLE catalog.catalogue_proposals (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 store_id bigint NOT NULL REFERENCES merchants.stores(id),
 request_id uuid NOT NULL,
 submitted_by uuid NOT NULL,
 scope text NOT NULL CHECK(scope IN ('shared','store')),
 title text NOT NULL CHECK(char_length(title) BETWEEN 1 AND 120),
 brand text NOT NULL CHECK(char_length(brand)<=120),
 label text NOT NULL CHECK(char_length(label) BETWEEN 1 AND 120),
 attributes jsonb NOT NULL CHECK(jsonb_typeof(attributes)='object'),
 gtin text NOT NULL CHECK(gtin='' OR catalog.valid_gtin(gtin)),
 state text NOT NULL DEFAULT 'pending' CHECK(state IN ('pending','approved','rejected')),
 variant_id bigint REFERENCES catalog.shared_variants(id),
 promotion_product_id bigint REFERENCES catalog.shared_products(id),
 promotion_snapshot jsonb,
 consent_at timestamptz,
 decision text CHECK(decision IN ('create','link','reject')),
 note text NOT NULL DEFAULT '',
 reviewed_by uuid,
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 reviewed_at timestamptz,
 UNIQUE(store_id,request_id),
 CHECK((promotion_product_id IS NULL AND promotion_snapshot IS NULL AND consent_at IS NULL)
 OR (scope='shared' AND promotion_product_id IS NOT NULL AND promotion_snapshot IS NOT NULL AND consent_at IS NOT NULL)),
 CHECK((state='pending' AND decision IS NULL AND reviewed_by IS NULL AND reviewed_at IS NULL AND variant_id IS NULL)
 OR (state='approved' AND decision IN ('create','link') AND reviewed_by IS NOT NULL AND reviewed_at IS NOT NULL AND variant_id IS NOT NULL)
 OR (state='rejected' AND decision='reject' AND reviewed_by IS NOT NULL AND reviewed_at IS NOT NULL AND variant_id IS NULL))
);
CREATE UNIQUE INDEX catalogue_pending_name ON catalog.catalogue_proposals
 (store_id,scope,lower(title),lower(brand),lower(label)) WHERE state='pending';
CREATE UNIQUE INDEX catalogue_pending_gtin ON catalog.catalogue_proposals
 (store_id,scope,gtin) WHERE state='pending' AND gtin<>'';
REVOKE ALL ON catalog.catalogue_proposals FROM PUBLIC,scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION catalog.proposal_json(target bigint) RETURNS jsonb LANGUAGE sql STABLE SET search_path=pg_catalog AS $$
 SELECT jsonb_build_object('id',p.id,'storeId',p.store_id,'storeName',s.name,'scope',p.scope,'title',p.title,
 'brand',p.brand,'label',p.label,'attributes',p.attributes,'gtin',p.gtin,'state',p.state,'note',p.note,
 'promotionVariants',p.promotion_snapshot->'variants',
 'variant',CASE WHEN p.variant_id IS NULL THEN NULL ELSE catalog.shared_variant_json(p.variant_id) END)
 FROM catalog.catalogue_proposals p JOIN merchants.stores s ON s.id=p.store_id WHERE p.id=target;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION catalog.submit_proposal(subject uuid,target_store bigint,request_key uuid,scope_value text,
 title_value text,brand_value text,label_value text,attrs jsonb,code text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE p catalog.catalogue_proposals%ROWTYPE; result bigint;
BEGIN
 IF NOT catalog.shared_store_access(subject,target_store) THEN RETURN NULL; END IF;
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid
 OR scope_value IS NULL OR scope_value NOT IN ('shared','store')
 OR title_value IS NULL OR char_length(title_value) NOT BETWEEN 1 AND 120 OR title_value<>btrim(title_value)
 OR brand_value IS NULL OR char_length(brand_value)>120 OR brand_value<>btrim(brand_value)
 OR label_value IS NULL OR char_length(label_value) NOT BETWEEN 1 AND 120 OR label_value<>btrim(label_value)
 OR char_length(title_value)+char_length(label_value)+3>120
 OR (title_value||brand_value||label_value) ~ '[[:cntrl:]]'
 OR attrs IS NULL OR jsonb_typeof(attrs)<>'object' OR octet_length(attrs::text)>2048
 OR EXISTS(SELECT FROM jsonb_each(attrs) a WHERE jsonb_typeof(a.value) NOT IN ('string','number','boolean'))
 OR code IS NULL OR (code<>'' AND NOT catalog.valid_gtin(code)) THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('catalog.proposals:'||target_store::text,0));
 SELECT * INTO p FROM catalog.catalogue_proposals WHERE store_id=target_store AND request_id=request_key;
 IF FOUND THEN
  IF (p.scope,p.title,p.brand,p.label,p.attributes,p.gtin) IS DISTINCT FROM
   (scope_value,title_value,brand_value,label_value,attrs,code) THEN RETURN '409'::jsonb; END IF;
  RETURN catalog.proposal_json(p.id);
 END IF;
 IF EXISTS(SELECT FROM catalog.shared_variants v JOIN catalog.shared_products sp ON sp.id=v.product_id
 WHERE (sp.scope_store_id IS NULL OR sp.scope_store_id=target_store) AND
 ((code<>'' AND v.gtin=code) OR (lower(sp.title)=lower(title_value) AND lower(sp.brand)=lower(brand_value)
 AND lower(v.label)=lower(label_value)))) THEN RETURN '409'::jsonb; END IF;
 INSERT INTO catalog.catalogue_proposals(store_id,request_id,submitted_by,scope,title,brand,label,attributes,gtin)
 VALUES(target_store,request_key,subject,scope_value,title_value,brand_value,label_value,attrs,code) RETURNING id INTO result;
 RETURN catalog.proposal_json(result);
EXCEPTION WHEN unique_violation THEN RETURN '409'::jsonb;
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION catalog.proposal_page(subject uuid,target_store bigint,after_id bigint,pending_only boolean DEFAULT false) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE result jsonb;
BEGIN
 IF (target_store IS NULL AND NOT catalog.shared_operator(subject)) OR
 (target_store IS NOT NULL AND NOT catalog.shared_store_access(subject,target_store)) THEN RETURN NULL; END IF;
 IF after_id IS NULL OR after_id<0 THEN RETURN '400'::jsonb; END IF;
 SELECT coalesce(jsonb_agg(catalog.proposal_json(x.id) ORDER BY x.id),'[]'::jsonb) INTO result
 FROM (SELECT id FROM catalog.catalogue_proposals WHERE id>after_id AND (target_store IS NULL OR store_id=target_store) AND (NOT pending_only OR state='pending')
 ORDER BY id LIMIT 50) x;
 RETURN result;
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION catalog.promotion_snapshot(product bigint) RETURNS jsonb
LANGUAGE sql STABLE SET search_path=pg_catalog AS $$
 SELECT jsonb_build_object('variants',coalesce(jsonb_agg(catalog.shared_variant_json(v.id) ORDER BY v.id),'[]'::jsonb),
  'images',coalesce(jsonb_agg(jsonb_build_object('id',v.id,'digest',i.digest) ORDER BY v.id),'[]'::jsonb))
 FROM catalog.shared_variants v LEFT JOIN catalog.shared_variant_images i ON i.variant_id=v.id WHERE v.product_id=product;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION catalog.request_promotion(subject uuid,target_store bigint,request_key uuid,source_variant bigint,consent boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE p catalog.shared_products%ROWTYPE; v catalog.shared_variants%ROWTYPE; prior catalog.catalogue_proposals%ROWTYPE;
 result bigint; snapshot jsonb;
BEGIN
 IF NOT catalog.shared_store_access(subject,target_store) THEN RETURN NULL; END IF;
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid OR consent IS DISTINCT FROM true
 OR source_variant IS NULL OR source_variant<1 THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('catalog.proposals:'||target_store::text,0));
 SELECT * INTO prior FROM catalog.catalogue_proposals WHERE store_id=target_store AND request_id=request_key;
 IF FOUND THEN
  IF prior.promotion_product_id IS NOT NULL AND EXISTS(SELECT FROM jsonb_array_elements(prior.promotion_snapshot->'variants') x
   WHERE (x->>'variantId')::bigint=source_variant)
  THEN RETURN catalog.proposal_json(prior.id); END IF;
  RETURN '409'::jsonb;
 END IF;
 SELECT sp.* INTO p FROM catalog.shared_products sp JOIN catalog.shared_variants sv ON sv.product_id=sp.id
 WHERE sv.id=source_variant AND sp.scope_store_id=target_store FOR UPDATE OF sp;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 PERFORM 1 FROM catalog.shared_variants WHERE product_id=p.id ORDER BY id FOR SHARE;
 SELECT * INTO v FROM catalog.shared_variants WHERE id=source_variant;
 snapshot:=catalog.promotion_snapshot(p.id);
 IF EXISTS(SELECT FROM catalog.catalogue_proposals WHERE promotion_product_id=p.id AND state='pending')
 THEN RETURN '409'::jsonb; END IF;
 INSERT INTO catalog.catalogue_proposals(store_id,request_id,submitted_by,scope,title,brand,label,attributes,gtin,
  promotion_product_id,promotion_snapshot,consent_at)
 VALUES(target_store,request_key,subject,'shared',p.title,p.brand,v.label,v.attributes,coalesce(v.gtin,''),p.id,snapshot,clock_timestamp())
 RETURNING id INTO result;
 RETURN catalog.proposal_json(result);
EXCEPTION WHEN unique_violation THEN RETURN '409'::jsonb;
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION catalog.resolve_proposal(subject uuid,target bigint,action_value text,chosen bigint,note_value text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE p catalog.catalogue_proposals%ROWTYPE; product bigint; variant bigint; scope_id bigint; existing_scope bigint;
BEGIN
 IF NOT catalog.shared_operator(subject) THEN RETURN NULL; END IF;
 IF action_value IS NULL OR action_value NOT IN ('create','link','reject') OR chosen IS NULL OR chosen<0
 OR (action_value='link' AND chosen=0) OR (action_value<>'link' AND chosen<>0)
 OR note_value IS NULL OR char_length(note_value)>500 OR note_value ~ '[[:cntrl:]]'
 OR (action_value='reject' AND btrim(note_value)='') THEN RETURN '400'::jsonb; END IF;
 SELECT * INTO p FROM catalog.catalogue_proposals WHERE id=target FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF p.state<>'pending' THEN
  IF p.decision=action_value AND p.note=note_value AND (action_value<>'link' OR p.variant_id=chosen) THEN
   RETURN catalog.proposal_json(target);
  END IF;
  RETURN '409'::jsonb;
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('catalog.proposals:'||p.store_id::text,0));
 IF p.promotion_product_id IS NOT NULL AND action_value<>'reject' THEN
  IF action_value<>'create' THEN RETURN '409'::jsonb; END IF;
  PERFORM 1 FROM catalog.shared_products WHERE id=p.promotion_product_id AND scope_store_id=p.store_id FOR UPDATE;
  IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
  PERFORM 1 FROM catalog.shared_variants WHERE product_id=p.promotion_product_id ORDER BY id FOR UPDATE;
  IF catalog.promotion_snapshot(p.promotion_product_id) IS DISTINCT FROM p.promotion_snapshot THEN RETURN '409'::jsonb; END IF;
  -- Changing the scope publishes every reviewed variant and image together.
  UPDATE catalog.shared_products SET scope_store_id=NULL,revision=revision+1 WHERE id=p.promotion_product_id;
  UPDATE catalog.shared_variants SET scope_store_id=NULL WHERE product_id=p.promotion_product_id;
  UPDATE catalog.store_items i SET revision=i.revision+1 FROM catalog.store_skus k
   JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
   JOIN catalog.products sp ON sp.id=v.product_id AND sp.store_id=v.store_id
   JOIN catalog.shared_variants sv ON sv.id=sp.shared_variant_id
   WHERE i.sku_id=k.id AND sv.product_id=p.promotion_product_id;
  SELECT id INTO variant FROM catalog.shared_variants WHERE product_id=p.promotion_product_id
   AND label=p.label;
  IF NOT FOUND THEN RAISE EXCEPTION 'Missing promoted variant'; END IF;
  INSERT INTO catalog.shared_catalogue_events(product_id,actor,action,details)
  VALUES(p.promotion_product_id,subject,'publish_store_product',jsonb_build_object('proposalId',p.id,'storeId',p.store_id));
  UPDATE catalog.catalogue_proposals SET state='approved',variant_id=variant,decision='create',note=note_value,
   reviewed_by=subject,reviewed_at=clock_timestamp() WHERE id=target;
  RETURN catalog.proposal_json(target);
 END IF;
 scope_id:=CASE WHEN p.scope='store' THEN p.store_id ELSE NULL END;
 IF action_value='link' THEN
  SELECT id,scope_store_id INTO variant,existing_scope FROM catalog.shared_variants WHERE id=chosen FOR SHARE;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  IF existing_scope IS DISTINCT FROM scope_id THEN RETURN '409'::jsonb; END IF;
 ELSIF action_value='create' THEN
  -- Reuse a matching identity only through an explicit operator link.
  IF EXISTS(SELECT FROM catalog.shared_variants v JOIN catalog.shared_products sp ON sp.id=v.product_id
   WHERE (sp.scope_store_id IS NULL OR sp.scope_store_id=p.store_id) AND
   ((p.gtin<>'' AND v.gtin=p.gtin) OR (lower(sp.title)=lower(p.title) AND lower(sp.brand)=lower(p.brand)
   AND lower(v.label)=lower(p.label)))) THEN RETURN '409'::jsonb; END IF;
  SELECT id INTO product FROM catalog.shared_products WHERE scope_store_id IS NOT DISTINCT FROM scope_id
   AND lower(title)=lower(p.title) AND lower(brand)=lower(p.brand) FOR UPDATE;
  IF NOT FOUND THEN
   INSERT INTO catalog.shared_products(title,brand,scope_store_id) VALUES(p.title,p.brand,scope_id) RETURNING id INTO product;
  ELSE
   UPDATE catalog.shared_products SET revision=revision+1 WHERE id=product;
  END IF;
  INSERT INTO catalog.shared_variants(product_id,label,attributes,gtin)
   VALUES(product,p.label,p.attributes,nullif(p.gtin,'')) RETURNING id INTO variant;
 END IF;
 UPDATE catalog.catalogue_proposals SET state=CASE WHEN action_value='reject' THEN 'rejected' ELSE 'approved' END,
  variant_id=variant,decision=action_value,note=note_value,reviewed_by=subject,reviewed_at=clock_timestamp() WHERE id=target;
 RETURN catalog.proposal_json(target);
EXCEPTION WHEN unique_violation THEN RETURN '409'::jsonb;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.set_variant_scope(),catalog.proposal_json(bigint),catalog.promotion_snapshot(bigint),
 catalog.request_promotion(uuid,bigint,uuid,bigint,boolean),
 catalog.submit_proposal(uuid,bigint,uuid,text,text,text,text,jsonb,text),catalog.proposal_page(uuid,bigint,bigint,boolean),
 catalog.resolve_proposal(uuid,bigint,text,bigint,text) FROM PUBLIC,scope_runtime;
GRANT EXECUTE ON FUNCTION catalog.request_promotion(uuid,bigint,uuid,bigint,boolean),catalog.submit_proposal(uuid,bigint,uuid,text,text,text,text,jsonb,text),
 catalog.proposal_page(uuid,bigint,bigint,boolean),catalog.resolve_proposal(uuid,bigint,text,bigint,text) TO scope_runtime;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.operator_link_shared_identity(subject uuid,target_store bigint,target_item bigint,variant bigint,expected bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
 WHERE v.id=variant AND (p.scope_store_id IS NULL OR p.scope_store_id=target_store) FOR SHARE OF v,p;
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
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.review_shared_catalogue(subject uuid,term_title text,term_brand text,term_label text,term_code text,excluded bigint)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE result jsonb;
BEGIN
 IF NOT catalog.shared_operator(subject) THEN RETURN NULL; END IF;
 IF term_title IS NULL OR char_length(term_title) NOT BETWEEN 1 AND 120 OR term_title<>btrim(term_title)
 OR term_brand IS NULL OR char_length(term_brand)>120 OR term_brand<>btrim(term_brand)
 OR term_label IS NULL OR char_length(term_label)>120 OR term_label<>btrim(term_label)
 OR (term_title||term_brand||term_label) ~ '[[:cntrl:]]'
 OR term_code IS NULL OR (term_code<>'' AND NOT catalog.valid_gtin(term_code))
 OR excluded IS NULL OR excluded NOT BETWEEN 0 AND 9007199254740991 THEN RETURN '400'::jsonb; END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('reason',x.reason,'variant',catalog.shared_variant_json(x.id))
  ORDER BY x.priority,x.id),'[]'::jsonb) INTO result
 FROM (
  SELECT v.id,
   CASE WHEN term_code<>'' AND v.gtin=term_code THEN 'gtin'
    WHEN term_label<>'' AND lower(v.label)=lower(term_label) THEN 'variant' ELSE 'product' END AS reason,
   CASE WHEN term_code<>'' AND v.gtin=term_code THEN 0
    WHEN term_label<>'' AND lower(v.label)=lower(term_label) THEN 1 ELSE 2 END AS priority
  FROM catalog.shared_variants v JOIN catalog.shared_products p ON p.id=v.product_id
  WHERE p.scope_store_id IS NULL AND v.id<>excluded AND ((term_code<>'' AND v.gtin=term_code)
   OR (lower(p.title)=lower(term_title) AND lower(p.brand)=lower(term_brand)))
  ORDER BY priority,v.id LIMIT 50
 ) x;
 RETURN result;
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION catalog.proposal_candidates(subject uuid,target bigint,term text,after_id bigint) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE p catalog.catalogue_proposals%ROWTYPE; result jsonb;
BEGIN
 IF NOT catalog.shared_operator(subject) THEN RETURN NULL; END IF;
 SELECT * INTO p FROM catalog.catalogue_proposals WHERE id=target;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF term IS NULL OR char_length(term)>120 OR after_id IS NULL OR after_id<0 THEN RETURN '400'::jsonb; END IF;
 SELECT coalesce(jsonb_agg(catalog.shared_variant_json(x.id) ORDER BY x.id),'[]'::jsonb) INTO result
 FROM (SELECT v.id FROM catalog.shared_variants v JOIN catalog.shared_products sp ON sp.id=v.product_id
 WHERE sp.scope_store_id IS NOT DISTINCT FROM CASE WHEN p.scope='store' THEN p.store_id ELSE NULL END
 AND v.id>after_id AND (term='' OR strpos(lower(sp.title||' '||sp.brand||' '||v.label),lower(term))>0 OR v.gtin=term)
 ORDER BY v.id LIMIT 50) x;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.proposal_candidates(uuid,bigint,text,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION catalog.proposal_candidates(uuid,bigint,text,bigint) TO scope_runtime;
-- +goose Down
-- Preserve catalogue identities and review history during forward recovery.
