-- +goose Up
-- A proposed barcode must survive an explicit identity link.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.resolve_proposal(subject uuid,target bigint,action_value text,chosen bigint,note_value text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE p catalog.catalogue_proposals%ROWTYPE; product bigint; variant bigint; scope_id bigint; existing_scope bigint; existing_code text;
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
  SELECT id,scope_store_id,gtin INTO variant,existing_scope,existing_code FROM catalog.shared_variants WHERE id=chosen FOR SHARE;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  IF existing_scope IS DISTINCT FROM scope_id OR (p.gtin<>'' AND p.gtin IS DISTINCT FROM existing_code)
  THEN RETURN '409'::jsonb; END IF;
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
-- +goose Down
-- Preserve catalogue review history during forward recovery.
