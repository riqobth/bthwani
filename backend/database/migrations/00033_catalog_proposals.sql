-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION catalog.promotion_snapshot(product bigint) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('variants',coalesce(jsonb_agg(catalog.shared_variant_json(v.id) ORDER BY v.id),'[]'::jsonb),
  'images',coalesce(jsonb_agg(jsonb_build_object('id',v.id,'digest',i.digest) ORDER BY v.id),'[]'::jsonb))
 FROM catalog.shared_variants v LEFT JOIN catalog.shared_variant_images i ON i.variant_id=v.id WHERE v.product_id=product;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.promotion_snapshot(product bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION catalog.proposal_candidates(subject uuid, target bigint, term text, after_id bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION catalog.proposal_candidates(subject uuid, target bigint, term text, after_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.proposal_candidates(subject uuid, target bigint, term text, after_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.proposal_json(target bigint) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('id',p.id,'storeId',p.store_id,'storeName',s.name,'scope',p.scope,'title',p.title,
 'brand',p.brand,'label',p.label,'attributes',p.attributes,'gtin',p.gtin,'state',p.state,'note',p.note,
 'categoryId',coalesce(p.category_id,(SELECT category_id FROM catalog.shared_products WHERE id=p.promotion_product_id)),
 'promotionVariants',p.promotion_snapshot->'variants',
 'promotionImages',CASE WHEN p.promotion_snapshot IS NULL THEN NULL ELSE
  (SELECT coalesce(jsonb_agg(jsonb_build_object('variantId',(im->>'id')::bigint,
    'digest',coalesce(im->>'digest','')) ORDER BY ord),'[]'::jsonb)
   FROM jsonb_array_elements(p.promotion_snapshot->'images') WITH ORDINALITY AS images(im,ord)) END,
 'variant',CASE WHEN p.variant_id IS NULL THEN NULL ELSE catalog.shared_variant_json(p.variant_id) END)
 FROM catalog.catalogue_proposals p JOIN merchants.stores s ON s.id=p.store_id WHERE p.id=target;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.proposal_json(target bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION catalog.proposal_page(subject uuid, target_store bigint, after_id bigint, pending_only boolean DEFAULT false) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION catalog.proposal_page(subject uuid, target_store bigint, after_id bigint, pending_only boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.proposal_page(subject uuid, target_store bigint, after_id bigint, pending_only boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.request_promotion(subject uuid, target_store bigint, request_key uuid, source_variant bigint, consent boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION catalog.request_promotion(subject uuid, target_store bigint, request_key uuid, source_variant bigint, consent boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.request_promotion(subject uuid, target_store bigint, request_key uuid, source_variant bigint, consent boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.resolve_proposal(subject uuid, target bigint, action_value text, chosen bigint, note_value text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE p catalog.catalogue_proposals%ROWTYPE; product bigint; variant bigint; scope_id bigint; existing_scope bigint; existing_code text; existing_category bigint;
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
  -- A publication must retain an active platform classification.
  PERFORM 1 FROM catalog.product_categories c JOIN catalog.shared_products sp ON sp.category_id=c.id
   WHERE sp.id=p.promotion_product_id AND c.active FOR SHARE OF c;
  IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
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
 IF action_value<>'reject' AND p.promotion_product_id IS NULL AND p.category_id IS NULL THEN RETURN '409'::jsonb; END IF;
 IF action_value<>'reject' AND p.category_id IS NOT NULL THEN
  PERFORM 1 FROM catalog.product_categories WHERE id=p.category_id AND active FOR SHARE;
  IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
 END IF;
 scope_id:=CASE WHEN p.scope='store' THEN p.store_id ELSE NULL END;
 IF action_value='link' THEN
  SELECT v.id,v.scope_store_id,v.gtin,sp.category_id INTO variant,existing_scope,existing_code,existing_category
  FROM catalog.shared_variants v JOIN catalog.shared_products sp ON sp.id=v.product_id WHERE v.id=chosen FOR SHARE OF v,sp;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  IF (p.category_id IS NOT NULL AND existing_category IS DISTINCT FROM p.category_id) OR existing_scope IS DISTINCT FROM scope_id OR (p.gtin<>'' AND p.gtin IS DISTINCT FROM existing_code)
  THEN RETURN '409'::jsonb; END IF;
 ELSIF action_value='create' THEN
  -- Reuse a matching identity only through an explicit operator link.
  IF EXISTS(SELECT FROM catalog.shared_variants v JOIN catalog.shared_products sp ON sp.id=v.product_id
   WHERE (sp.scope_store_id IS NULL OR sp.scope_store_id=p.store_id) AND
   ((p.gtin<>'' AND v.gtin=p.gtin) OR (lower(sp.title)=lower(p.title) AND lower(sp.brand)=lower(p.brand)
   AND lower(v.label)=lower(p.label)))) THEN RETURN '409'::jsonb; END IF;
  SELECT id,category_id INTO product,existing_category FROM catalog.shared_products WHERE scope_store_id IS NOT DISTINCT FROM scope_id
   AND lower(title)=lower(p.title) AND lower(brand)=lower(p.brand) FOR UPDATE;
  IF NOT FOUND THEN
   INSERT INTO catalog.shared_products(title,brand,scope_store_id,category_id) VALUES(p.title,p.brand,scope_id,p.category_id) RETURNING id INTO product;
  ELSE
   IF existing_category IS DISTINCT FROM p.category_id THEN RETURN '409'::jsonb; END IF;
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
REVOKE ALL ON FUNCTION catalog.resolve_proposal(subject uuid, target bigint, action_value text, chosen bigint, note_value text) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.resolve_proposal(subject uuid, target bigint, action_value text, chosen bigint, note_value text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.review_shared_catalogue(subject uuid, term_title text, term_brand text, term_label text, term_code text, excluded bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION catalog.review_shared_catalogue(subject uuid, term_title text, term_brand text, term_label text, term_code text, excluded bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.review_shared_catalogue(subject uuid, term_title text, term_brand text, term_label text, term_code text, excluded bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.submit_proposal(subject uuid, target_store bigint, request_key uuid, scope_value text, title_value text, brand_value text, label_value text, attrs jsonb, code text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION catalog.submit_proposal(subject uuid, target_store bigint, request_key uuid, scope_value text, title_value text, brand_value text, label_value text, attrs jsonb, code text) FROM PUBLIC;
