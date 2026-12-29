-- +goose Up
ALTER TABLE catalog.products ADD COLUMN content jsonb NOT NULL DEFAULT '{"nameEn":"","descriptionAr":"","descriptionEn":""}';
ALTER TABLE catalog.catalogue_proposals ADD COLUMN content jsonb NOT NULL DEFAULT '{"nameEn":"","descriptionAr":"","descriptionEn":""}';
-- +goose StatementBegin
CREATE FUNCTION catalog.valid_product_content(value jsonb) RETURNS boolean
 LANGUAGE sql IMMUTABLE SET search_path TO 'pg_catalog' AS $$
 SELECT CASE WHEN jsonb_typeof(value)='object' THEN
  (SELECT count(*)=3 FROM jsonb_object_keys(value))
  AND jsonb_typeof(value->'nameEn')='string' AND jsonb_typeof(value->'descriptionAr')='string'
  AND jsonb_typeof(value->'descriptionEn')='string'
  AND char_length(value->>'nameEn')<=120 AND value->>'nameEn'=btrim(value->>'nameEn',E' \n\r\t')
  AND (value->>'nameEn') !~ '[[:cntrl:]]'
  AND char_length(value->>'descriptionAr')<=2000 AND char_length(value->>'descriptionEn')<=2000
  AND value->>'descriptionAr'=btrim(value->>'descriptionAr',E' \n\r\t')
  AND value->>'descriptionEn'=btrim(value->>'descriptionEn',E' \n\r\t')
  AND translate((value->>'descriptionAr')||(value->>'descriptionEn'),chr(10),'') !~ '[[:cntrl:]]'
 ELSE false END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.valid_product_content(value jsonb) FROM PUBLIC;
ALTER TABLE catalog.products ADD CONSTRAINT product_content_valid CHECK (catalog.valid_product_content(content) IS TRUE);
ALTER TABLE catalog.catalogue_proposals ADD CONSTRAINT proposal_content_valid CHECK (catalog.valid_product_content(content) IS TRUE);
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.variant_json(target bigint) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('productId',p.id,'variantId',v.id,'title',p.title,'brand',p.brand,
  'label',v.label,'attributes',v.attributes,'gtin',coalesce(v.gtin,''),'revision',p.revision::text,
  'scopeStoreId',p.scope_store_id,'categoryId',p.category_id,'content',p.content)
 FROM catalog.variants v JOIN catalog.products p ON p.id=v.product_id WHERE v.id=target;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.variant_json(target bigint) FROM PUBLIC;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.proposal_json(target bigint) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('id',p.id,'storeId',p.store_id,'storeName',s.name,'scope',p.scope,'title',p.title,
 'content',p.content,'brand',p.brand,'label',p.label,'attributes',p.attributes,'gtin',p.gtin,'state',p.state,'note',p.note,
 'categoryId',coalesce(p.category_id,(SELECT category_id FROM catalog.products WHERE id=p.promotion_product_id)),
 'promotionVariants',p.promotion_snapshot->'variants',
 'promotionImages',CASE WHEN p.promotion_snapshot IS NULL THEN NULL ELSE
  (SELECT coalesce(jsonb_agg(jsonb_build_object('variantId',(im->>'id')::bigint,
    'digest',coalesce(im->>'digest','')) ORDER BY ord),'[]'::jsonb)
   FROM jsonb_array_elements(p.promotion_snapshot->'images') WITH ORDINALITY AS images(im,ord)) END,
 'variant',CASE WHEN p.variant_id IS NULL THEN NULL ELSE catalog.variant_json(p.variant_id) END)
 FROM catalog.catalogue_proposals p JOIN merchants.stores s ON s.id=p.store_id WHERE p.id=target;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.proposal_json(target bigint) FROM PUBLIC;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.promotion_snapshot(product bigint) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('product',(SELECT jsonb_build_object('title',p.title,'brand',p.brand,'categoryId',p.category_id,'revision',p.revision::text,'content',p.content) FROM catalog.products p WHERE p.id=product),
  'variants',coalesce(jsonb_agg(catalog.variant_json(v.id) ORDER BY v.id),'[]'::jsonb),
  'images',coalesce(jsonb_agg(jsonb_build_object('id',v.id,'digest',i.digest) ORDER BY v.id),'[]'::jsonb))
 FROM catalog.variants v LEFT JOIN catalog.variant_images i ON i.variant_id=v.id WHERE v.product_id=product;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.promotion_snapshot(product bigint) FROM PUBLIC;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.request_promotion(subject uuid, target_store bigint, request_key uuid, source_variant bigint, consent boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE p catalog.products%ROWTYPE; v catalog.variants%ROWTYPE; prior catalog.catalogue_proposals%ROWTYPE;
 result bigint; snapshot jsonb;
BEGIN
 IF NOT catalog.store_access(subject,target_store) THEN RETURN NULL; END IF;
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
 SELECT sp.* INTO p FROM catalog.products sp JOIN catalog.variants sv ON sv.product_id=sp.id
 WHERE sv.id=source_variant AND sp.scope_store_id=target_store FOR UPDATE OF sp;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 PERFORM 1 FROM catalog.variants WHERE product_id=p.id ORDER BY id FOR SHARE;
 SELECT * INTO v FROM catalog.variants WHERE id=source_variant;
 snapshot:=catalog.promotion_snapshot(p.id);
 IF EXISTS(SELECT FROM catalog.catalogue_proposals WHERE promotion_product_id=p.id AND state='pending')
 THEN RETURN '409'::jsonb; END IF;
 INSERT INTO catalog.catalogue_proposals(store_id,request_id,submitted_by,scope,title,brand,label,attributes,gtin,
  promotion_product_id,promotion_snapshot,consent_at,content)
 VALUES(target_store,request_key,subject,'shared',p.title,p.brand,v.label,v.attributes,coalesce(v.gtin,''),p.id,snapshot,clock_timestamp(),p.content)
 RETURNING id INTO result;
 RETURN catalog.proposal_json(result);
EXCEPTION WHEN unique_violation THEN RETURN '409'::jsonb;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.request_promotion(subject uuid, target_store bigint, request_key uuid, source_variant bigint, consent boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.request_promotion(subject uuid, target_store bigint, request_key uuid, source_variant bigint, consent boolean) TO scope_runtime;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.resolve_proposal(subject uuid, target bigint, action_value text, chosen bigint, note_value text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE p catalog.catalogue_proposals%ROWTYPE; product bigint; variant bigint; scope_id bigint; existing_scope bigint; existing_code text; existing_category bigint; existing_content jsonb;
BEGIN
 IF NOT catalog.is_operator(subject) THEN RETURN NULL; END IF;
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
  -- A publication must retain an active platform classification.
  PERFORM 1 FROM catalog.product_categories c JOIN catalog.products sp ON sp.category_id=c.id
   WHERE sp.id=p.promotion_product_id AND c.active FOR SHARE OF c;
  IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
  PERFORM 1 FROM catalog.products WHERE id=p.promotion_product_id AND scope_store_id=p.store_id FOR UPDATE;
  IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
  PERFORM 1 FROM catalog.variants WHERE product_id=p.promotion_product_id ORDER BY id FOR UPDATE;
  IF catalog.promotion_snapshot(p.promotion_product_id) IS DISTINCT FROM p.promotion_snapshot THEN RETURN '409'::jsonb; END IF;
  -- Changing the scope publishes every reviewed variant and image together.
  UPDATE catalog.products SET scope_store_id=NULL,revision=revision+1 WHERE id=p.promotion_product_id;
  UPDATE catalog.store_items i SET revision=i.revision+1 FROM catalog.store_skus k
   JOIN catalog.variant_details sp ON sp.id=k.variant_id
   JOIN catalog.variants sv ON sv.id=sp.id
   WHERE i.sku_id=k.id AND sv.product_id=p.promotion_product_id;
  SELECT id INTO variant FROM catalog.variants WHERE product_id=p.promotion_product_id
   AND label=p.label;
  IF NOT FOUND THEN RAISE EXCEPTION 'Missing promoted variant'; END IF;
  INSERT INTO catalog.catalogue_events(product_id,actor,action,details)
  VALUES(p.promotion_product_id,subject,'publish_store_product',jsonb_build_object('proposalId',p.id,'storeId',p.store_id));
  UPDATE catalog.catalogue_proposals SET state='approved',variant_id=variant,decision='create',note=note_value,
   reviewed_by=subject,reviewed_at=clock_timestamp() WHERE id=target;
  RETURN catalog.proposal_json(target);
 END IF;
 IF action_value<>'reject' AND p.promotion_product_id IS NULL AND p.category_id IS NULL THEN RETURN '409'::jsonb; END IF;
 IF action_value<>'reject' AND p.category_id IS NOT NULL THEN
  PERFORM 1 FROM catalog.product_categories WHERE id=p.category_id AND active FOR SHARE;
  IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
 END IF;
 scope_id:=CASE WHEN p.scope='store' THEN p.store_id ELSE NULL END;
 IF action_value='link' THEN
  SELECT v.id,sp.scope_store_id,v.gtin,sp.category_id INTO variant,existing_scope,existing_code,existing_category
  FROM catalog.variants v JOIN catalog.products sp ON sp.id=v.product_id WHERE v.id=chosen FOR SHARE OF v,sp;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  IF (p.category_id IS NOT NULL AND existing_category IS DISTINCT FROM p.category_id) OR existing_scope IS DISTINCT FROM scope_id OR (p.gtin<>'' AND p.gtin IS DISTINCT FROM existing_code)
  THEN RETURN '409'::jsonb; END IF;
 ELSIF action_value='create' THEN
  -- Reuse a matching identity only through an explicit operator link.
  IF EXISTS(SELECT FROM catalog.variants v JOIN catalog.products sp ON sp.id=v.product_id
   WHERE (sp.scope_store_id IS NULL OR sp.scope_store_id=p.store_id) AND
   ((p.gtin<>'' AND v.gtin=p.gtin) OR (lower(sp.title)=lower(p.title) AND lower(sp.brand)=lower(p.brand)
   AND lower(v.label)=lower(p.label)))) THEN RETURN '409'::jsonb; END IF;
  SELECT id,category_id,content INTO product,existing_category,existing_content FROM catalog.products WHERE scope_store_id IS NOT DISTINCT FROM scope_id
   AND lower(title)=lower(p.title) AND lower(brand)=lower(p.brand) FOR UPDATE;
  IF NOT FOUND THEN
   INSERT INTO catalog.products(title,brand,scope_store_id,category_id,content) VALUES(p.title,p.brand,scope_id,p.category_id,p.content) RETURNING id INTO product;
  ELSE
   IF existing_category IS DISTINCT FROM p.category_id OR existing_content IS DISTINCT FROM p.content THEN RETURN '409'::jsonb; END IF;
   UPDATE catalog.products SET revision=revision+1 WHERE id=product;
  END IF;
  INSERT INTO catalog.variants(product_id,label,attributes,gtin)
   VALUES(product,p.label,p.attributes,nullif(p.gtin,'')) RETURNING id INTO variant;
 END IF;
 UPDATE catalog.catalogue_proposals SET state=CASE WHEN action_value='reject' THEN 'rejected' ELSE 'approved' END,
  variant_id=variant,decision=action_value,note=note_value,reviewed_by=subject,reviewed_at=clock_timestamp() WHERE id=target;
 RETURN catalog.proposal_json(target);
EXCEPTION WHEN unique_violation THEN RETURN '409'::jsonb;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.resolve_proposal(subject uuid, target bigint, action_value text, chosen bigint, note_value text) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.resolve_proposal(subject uuid, target bigint, action_value text, chosen bigint, note_value text) TO scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION catalog.submit_proposal_content(subject uuid,target_store bigint,request_key uuid,scope_value text,title_value text,brand_value text,label_value text,attrs jsonb,code text,category bigint,content_value jsonb) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE prior catalog.catalogue_proposals%ROWTYPE; result jsonb;
BEGIN
 IF NOT catalog.store_access(subject,target_store) THEN RETURN NULL; END IF;
 IF catalog.valid_product_content(content_value) IS NOT TRUE THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('catalog.proposals:'||target_store::text,0));
 SELECT * INTO prior FROM catalog.catalogue_proposals WHERE store_id=target_store AND request_id=request_key;
 IF FOUND AND (prior.promotion_product_id IS NOT NULL OR prior.content IS DISTINCT FROM content_value) THEN RETURN '409'::jsonb; END IF;
 result:=catalog.submit_categorized_proposal(subject,target_store,request_key,scope_value,title_value,brand_value,label_value,attrs,code,category);
 IF jsonb_typeof(result)='object' THEN
  UPDATE catalog.catalogue_proposals SET content=content_value WHERE id=(result->>'id')::bigint;
  RETURN catalog.proposal_json((result->>'id')::bigint);
 END IF;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.submit_proposal_content(subject uuid,target_store bigint,request_key uuid,scope_value text,title_value text,brand_value text,label_value text,attrs jsonb,code text,category bigint,content_value jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.submit_proposal_content(subject uuid,target_store bigint,request_key uuid,scope_value text,title_value text,brand_value text,label_value text,attrs jsonb,code text,category bigint,content_value jsonb) TO scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION catalog.update_product_content(subject uuid,target_store bigint,product bigint,expected bigint,value jsonb) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE p catalog.products%ROWTYPE;
BEGIN
 IF target_store IS NULL THEN
  IF NOT catalog.lock_category_operator(subject) THEN RETURN NULL; END IF;
 ELSE
  IF NOT catalog.store_access(subject,target_store) THEN RETURN NULL; END IF;
 END IF;
 IF catalog.valid_product_content(value) IS NOT TRUE OR expected IS NULL OR expected<1 THEN RETURN '400'::jsonb; END IF;
 SELECT * INTO p FROM catalog.products WHERE id=product AND scope_store_id IS NOT DISTINCT FROM target_store FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF p.revision<>expected THEN
  IF p.revision=expected+1 AND p.content=value THEN RETURN jsonb_build_object('revision',p.revision::text); END IF;
  RETURN '409'::jsonb;
 END IF;
 IF p.content=value THEN RETURN jsonb_build_object('revision',p.revision::text); END IF;
 UPDATE catalog.products SET content=value,revision=revision+1 WHERE id=product;
 UPDATE catalog.store_items i SET revision=i.revision+1 FROM catalog.store_skus k
 JOIN catalog.variants v ON v.id=k.variant_id WHERE i.sku_id=k.id AND v.product_id=product;
 INSERT INTO catalog.catalogue_events(product_id,actor,action,details)
 VALUES(product,subject,'update_product_content',jsonb_build_object('content',value));
 RETURN jsonb_build_object('revision',(p.revision+1)::text);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.update_product_content(subject uuid,target_store bigint,product bigint,expected bigint,value jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.update_product_content(subject uuid,target_store bigint,product bigint,expected bigint,value jsonb) TO scope_runtime;
CREATE OR REPLACE VIEW catalog.public_store_items AS
 SELECT i.id,i.store_id,p.title,i.unit,i.price_minor,i.currency,
  greatest(q.central_qty,b.max_qty) AS stock_qty,q.central_qty AS central_stock_qty,
  jsonb_build_object('id',i.id,'storeId',i.store_id,'title',p.title,
   'content',(SELECT sp.content FROM catalog.products sp JOIN catalog.variants sv ON sv.product_id=sp.id WHERE sv.id=p.id),
   'unit',i.unit,'priceMinor',i.price_minor,'currency',i.currency,
   'stockQty',greatest(q.central_qty,b.max_qty),'centralStockQty',q.central_qty,
   'pickupStock',coalesce(b.balances,'[]'::jsonb))
   || jsonb_strip_nulls(jsonb_build_object('category',catalog.public_offer_category(p.id),
      'comparisonPrice',catalog.fixed_pack_comparison(i.stock_id,i.price_minor)))
   || jsonb_strip_nulls(jsonb_build_object('purchaseLimit',i.purchase_limit,'orderingHours',i.ordering_hours,'orderingHoursOpen',catalog.offer_hours_open(i.ordering_hours),'preparationNoteAllowed',CASE WHEN catalog.offer_preparation_note_allowed(i.store_id,i.id) THEN true END,'preparationNoteIdentityVersion',CASE WHEN catalog.offer_preparation_note_allowed(i.store_id,i.id) THEN catalog.allergen_identity_version(i.id) END)) AS offer
 FROM merchants.published_stores store
 JOIN catalog.store_items i ON i.store_id=store.id AND i.available
  AND NOT EXISTS (SELECT FROM inventory.variable_sale_units measured WHERE measured.stock_id=i.stock_id)
 JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
 JOIN catalog.variant_details p ON p.id=k.variant_id
 JOIN inventory.stock s ON s.id=i.stock_id
 CROSS JOIN LATERAL (SELECT inventory.saleable_lot_qty(s.id,s.available_qty) AS central_qty) q
 CROSS JOIN LATERAL (
  SELECT max(inventory.saleable_lot_qty(located.id,located.available_qty)) AS max_qty,
   jsonb_agg(jsonb_build_object('branchId',located.branch_id,
    'stockQty',inventory.saleable_lot_qty(located.id,located.available_qty))
    ORDER BY located.branch_id) AS balances
  FROM inventory.stock located
  JOIN merchants.available_pickup_branches pub ON pub.store_id=located.branch_store_id AND pub.id=located.branch_id
  WHERE store.pickup_enabled AND located.parent_stock_id=s.id
   AND inventory.saleable_lot_qty(located.id,located.available_qty)>0
 ) b
 WHERE greatest(q.central_qty,b.max_qty)>0;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.public_variable_offer(target_store bigint, target_item bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('storeId',i.store_id,'itemId',i.id,'title',p.title,'kind',v.kind,
  'content',(SELECT sp.content FROM catalog.products sp JOIN catalog.variants sv ON sv.product_id=sp.id WHERE sv.id=p.id),
  'baseUnit',inventory.measured_base_unit(v.kind),'basisBase',v.basis_base,
  'rateMinor',i.price_minor,'currency',i.currency,'revision',terms.revision::text,
  'availableBase',greatest(inventory.saleable_lot_qty(s.id,s.available_qty),b.max_qty),
  'centralAvailableBase',inventory.saleable_lot_qty(s.id,s.available_qty),
  'pickupStock',coalesce(b.balances,'[]'::jsonb))
  || jsonb_strip_nulls(jsonb_build_object('purchaseLimit',i.purchase_limit,'orderingHours',i.ordering_hours,'orderingHoursOpen',catalog.offer_hours_open(i.ordering_hours),'preparationNoteAllowed',CASE WHEN catalog.offer_preparation_note_allowed(i.store_id,i.id) THEN true END,'preparationNoteIdentityVersion',CASE WHEN catalog.offer_preparation_note_allowed(i.store_id,i.id) THEN catalog.allergen_identity_version(i.id) END))
 FROM merchants.published_stores store
 JOIN catalog.store_items i ON i.store_id=store.id AND i.available
 JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
 JOIN catalog.variant_details p ON p.id=k.variant_id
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
CREATE FUNCTION catalog.search_product_title(item bigint,title text) RETURNS text
 LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $$
 SELECT coalesce(title,'')||' '||coalesce((SELECT p.content->>'nameEn' FROM catalog.store_items i
 JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
 JOIN catalog.variants v ON v.id=k.variant_id JOIN catalog.products p ON p.id=v.product_id WHERE i.id=item),'');
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.search_product_title(item bigint,title text) FROM PUBLIC;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.discovery_search_offers(query text, page_offset bigint) RETURNS jsonb
 LANGUAGE sql STABLE STRICT SECURITY DEFINER
 SET search_path TO 'pg_catalog'
 AS $$
 SELECT coalesce(jsonb_agg(page.offer ORDER BY page.rank DESC,page.id),'[]'::jsonb)
 FROM (
  SELECT i.offer,score.rank,i.id
  FROM catalog.public_offer_search_query(query) q
  CROSS JOIN catalog.discovery_offers i
  CROSS JOIN LATERAL (SELECT greatest(
   catalog.offer_search_score(i.id,i.title,i.unit,i.category,q.needle,q.terms),
   catalog.offer_search_score(i.id,catalog.search_product_title(i.id,i.title),i.unit,i.category,q.needle,q.terms)
  ) AS rank) score
  WHERE q.needle<>'' AND score.rank IS NOT NULL
  ORDER BY score.rank DESC,i.id LIMIT 24 OFFSET page_offset
 ) page;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.discovery_search_offers(query text, page_offset bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.discovery_search_offers(query text, page_offset bigint) TO scope_runtime;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.search_public_store_catalogue(target bigint, query text) RETURNS jsonb
    LANGUAGE sql STABLE STRICT SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT coalesce(jsonb_agg(entry.offer ORDER BY score.rank DESC,(entry.offer->>'id')::bigint),'[]'::jsonb)
 FROM catalog.public_offer_search_query(query) q
 CROSS JOIN LATERAL jsonb_array_elements(catalog.public_catalogue(target)) entry(offer)
 CROSS JOIN LATERAL (SELECT greatest(
  catalog.offer_search_score((entry.offer->>'id')::bigint,entry.offer->>'title',entry.offer->>'unit',entry.offer->'category',q.needle,q.terms),
  catalog.offer_search_score((entry.offer->>'id')::bigint,catalog.search_product_title((entry.offer->>'id')::bigint,entry.offer->>'title'),entry.offer->>'unit',entry.offer->'category',q.needle,q.terms)
 ) AS rank) score
 WHERE score.rank IS NOT NULL;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.search_public_store_catalogue(target bigint, query text) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.search_public_store_catalogue(target bigint, query text) TO scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION catalog.request_promotion_checked(subject uuid,target_store bigint,request_key uuid,source_variant bigint,consent boolean,expected bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE prior catalog.catalogue_proposals%ROWTYPE; current_revision bigint;
BEGIN
 IF NOT catalog.store_access(subject,target_store) THEN RETURN NULL; END IF;
 IF expected IS NULL OR expected<1 THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('catalog.proposals:'||target_store::text,0));
 SELECT * INTO prior FROM catalog.catalogue_proposals WHERE store_id=target_store AND request_id=request_key;
 IF FOUND THEN
  IF prior.promotion_snapshot->'product'->>'revision' IS DISTINCT FROM expected::text THEN RETURN '409'::jsonb; END IF;
  RETURN catalog.request_promotion(subject,target_store,request_key,source_variant,consent);
 END IF;
 SELECT p.revision INTO current_revision FROM catalog.products p JOIN catalog.variants v ON v.product_id=p.id
 WHERE v.id=source_variant AND p.scope_store_id=target_store FOR UPDATE OF p;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF current_revision<>expected THEN RETURN '409'::jsonb; END IF;
 RETURN catalog.request_promotion(subject,target_store,request_key,source_variant,consent);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.request_promotion_checked(subject uuid,target_store bigint,request_key uuid,source_variant bigint,consent boolean,expected bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.request_promotion_checked(subject uuid,target_store bigint,request_key uuid,source_variant bigint,consent boolean,expected bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.catalogue_page(subject uuid, target_store bigint, term text, after_id bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result jsonb;
BEGIN
 IF (target_store IS NULL AND NOT catalog.is_operator(subject)) OR
    (target_store IS NOT NULL AND NOT catalog.store_access(subject,target_store)) THEN RETURN NULL; END IF;
 IF term IS NULL OR char_length(term)>120 OR after_id IS NULL OR after_id<0 THEN RETURN NULL; END IF;
 SELECT coalesce(jsonb_agg(catalog.variant_json(x.id) ORDER BY x.id),'[]'::jsonb) INTO result
 FROM (SELECT v.id FROM catalog.variants v JOIN catalog.products p ON p.id=v.product_id
 WHERE (p.scope_store_id IS NULL OR p.scope_store_id=target_store) AND v.id>after_id
 AND (term='' OR strpos(lower(p.title||' '||p.brand||' '||v.label),lower(term))>0 OR strpos(lower(p.content->>'nameEn'),lower(term))>0 OR v.gtin=term)
 ORDER BY v.id LIMIT 50) x;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.catalogue_page(subject uuid, target_store bigint, term text, after_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.catalogue_page(subject uuid, target_store bigint, term text, after_id bigint) TO scope_runtime;
