-- +goose Up
-- The platform owns one category tree for shared and Store-scoped products.
ALTER TABLE catalog.product_categories
 ADD COLUMN parent_id bigint REFERENCES catalog.product_categories(id),
 ADD COLUMN sort_order integer NOT NULL DEFAULT 0 CHECK(sort_order BETWEEN 0 AND 10000),
 ADD COLUMN icon text NOT NULL DEFAULT 'grid' CHECK(icon IN ('grid','shopping-bag','shopping-cart','coffee','heart','smartphone','home','droplet','book','package','briefcase','gift','truck','map','plus-circle','sun','monitor','shirt','star','tool','layers','music','camera','tag')),
 ADD CONSTRAINT category_not_own_parent CHECK(parent_id IS DISTINCT FROM id);
CREATE INDEX product_categories_parent_order ON catalog.product_categories(parent_id,sort_order,id);
ALTER TABLE catalog.catalogue_proposals ADD COLUMN category_id bigint REFERENCES catalog.product_categories(id);
-- Install editable defaults when the platform has no active categories.
-- +goose StatementBegin
DO $$
DECLARE root record; child record; root_id bigint; child_id bigint; term_value text;
BEGIN
 IF EXISTS(SELECT FROM catalog.product_categories WHERE active) THEN RETURN; END IF;
 FOR root IN SELECT * FROM (VALUES
  ('الأغذية والمشروبات','Food and beverages','coffee',10),
  ('الصحة والعناية','Health and care','heart',20),
  ('الأزياء والإكسسوارات','Fashion and accessories','shopping-bag',30),
  ('الإلكترونيات','Electronics','smartphone',40),
  ('المنزل والمطبخ','Home and kitchen','home',50),
  ('الكتب والقرطاسية','Books and stationery','book',60),
  ('الألعاب والهوايات','Toys and hobbies','star',70),
  ('الهدايا والديكور','Gifts and decor','gift',80)
 ) AS seed(ar,en,icon,position) LOOP
  -- Preserve previously reserved names and aliases, including inactive ones.
  IF EXISTS(SELECT FROM catalog.product_category_terms WHERE term IN
   (catalog.category_term(root.ar),catalog.category_term(root.en))) THEN CONTINUE; END IF;
  INSERT INTO catalog.product_categories(name_ar,name_en,aliases,icon,sort_order)
   VALUES(root.ar,root.en,'{}',root.icon,root.position) RETURNING id INTO root_id;
  FOREACH term_value IN ARRAY ARRAY[catalog.category_term(root.ar),catalog.category_term(root.en)] LOOP
   INSERT INTO catalog.product_category_terms VALUES(term_value,root_id);
  END LOOP;
  IF root.position=10 THEN
   FOR child IN SELECT * FROM (VALUES
    ('الوجبات الجاهزة','Prepared meals','shopping-bag',10),
    ('الخضروات والفواكه','Fruit and vegetables','sun',20),
    ('الألبان والبيض','Dairy and eggs','droplet',30),
    ('اللحوم والأسماك','Meat and fish','tag',40),
    ('المخبوزات والحلويات','Baked goods and sweets','coffee',50),
    ('المشروبات','Drinks','droplet',60),
    ('الحبوب والبقول','Grains and pulses','layers',70)
   ) AS seed(ar,en,icon,position) LOOP
    IF EXISTS(SELECT FROM catalog.product_category_terms WHERE term IN
     (catalog.category_term(child.ar),catalog.category_term(child.en))) THEN CONTINUE; END IF;
    INSERT INTO catalog.product_categories(name_ar,name_en,aliases,parent_id,icon,sort_order)
     VALUES(child.ar,child.en,'{}',root_id,child.icon,child.position) RETURNING id INTO child_id;
    FOREACH term_value IN ARRAY ARRAY[catalog.category_term(child.ar),catalog.category_term(child.en)] LOOP
     INSERT INTO catalog.product_category_terms VALUES(term_value,child_id);
    END LOOP;
   END LOOP;
  END IF;
 END LOOP;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.category_json(c catalog.product_categories) RETURNS jsonb
LANGUAGE sql STABLE SET search_path=pg_catalog AS $$
 SELECT jsonb_build_object('id',c.id,'nameAr',c.name_ar,'nameEn',c.name_en,'aliases',c.aliases,
  'active',c.active,'revision',c.revision::text,'parentId',c.parent_id,'sortOrder',c.sort_order,'icon',c.icon);
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.manage_product_category(subject uuid,action text,target bigint,request_key uuid,expected bigint,payload jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE c catalog.product_categories%ROWTYPE; old catalog.product_category_creations%ROWTYPE;
 ar text; en text; alias_values text[]; terms text[]; term text; enabled boolean; previous jsonb; parent bigint; position_value integer; icon_value text;
BEGIN
 IF NOT catalog.lock_category_operator(subject) THEN RETURN NULL; END IF;
 IF action NOT IN ('create','update') OR payload IS NULL OR jsonb_typeof(payload)<>'object'
 OR NOT payload ?& ARRAY['nameAr','nameEn','aliases','active','parentId','sortOrder','icon']
 OR payload-ARRAY['nameAr','nameEn','aliases','active','parentId','sortOrder','icon']<>'{}'::jsonb
 OR jsonb_typeof(payload->'nameAr')<>'string' OR jsonb_typeof(payload->'nameEn')<>'string'
 OR jsonb_typeof(payload->'aliases')<>'array' OR jsonb_typeof(payload->'active')<>'boolean'
 OR jsonb_typeof(payload->'parentId') NOT IN ('null','number')
 OR coalesce(payload->>'parentId','1') !~ '^[1-9][0-9]{0,15}$'
 OR jsonb_typeof(payload->'sortOrder')<>'number' OR (payload->>'sortOrder') !~ '^[0-9]{1,5}$'
 OR jsonb_typeof(payload->'icon')<>'string' OR (payload->>'icon') NOT IN ('grid','shopping-bag','shopping-cart','coffee','heart','smartphone','home','droplet','book','package','briefcase','gift','truck','map','plus-circle','sun','monitor','shirt','star','tool','layers','music','camera','tag')
 THEN RETURN '400'::jsonb; END IF;
 parent:=(payload->>'parentId')::bigint; position_value:=(payload->>'sortOrder')::integer; icon_value:=payload->>'icon';
 IF parent>9007199254740991 OR position_value>10000 THEN RETURN '400'::jsonb; END IF;
 ar:=payload->>'nameAr'; en:=payload->>'nameEn'; enabled:=(payload->>'active')::boolean;
 IF char_length(ar) NOT BETWEEN 1 AND 120 OR char_length(en)>120 OR ar<>btrim(ar) OR en<>btrim(en)
 OR ar ~ '[[:cntrl:]]' OR en ~ '[[:cntrl:]]' OR catalog.category_term(ar)=''
 OR (en<>'' AND catalog.category_term(en)='') OR jsonb_array_length(payload->'aliases')>8
 THEN RETURN '400'::jsonb; END IF;
 IF EXISTS(SELECT FROM jsonb_array_elements(payload->'aliases') x WHERE jsonb_typeof(x)<>'string'
 OR char_length(x#>>'{}') NOT BETWEEN 3 AND 80 OR x#>>'{}'<>btrim(x#>>'{}')
 OR x#>>'{}' ~ '[[:cntrl:]]' OR catalog.category_term(x#>>'{}')='') THEN RETURN '400'::jsonb; END IF;
 SELECT coalesce(array_agg(x#>>'{}' ORDER BY ord),'{}') INTO alias_values
 FROM jsonb_array_elements(payload->'aliases') WITH ORDINALITY a(x,ord);
 SELECT array_agg(catalog.category_term(x)) INTO terms FROM unnest(ARRAY[ar]||
 CASE WHEN en='' THEN '{}'::text[] ELSE ARRAY[en] END||alias_values) x;
 IF cardinality(terms)<>(SELECT count(DISTINCT x) FROM unnest(terms) x) THEN RETURN '400'::jsonb; END IF;
 -- Serialize edits to the term index and creation receipts.
 PERFORM pg_advisory_xact_lock(hashtextextended('catalog.product-categories',0));
 IF parent IS NOT NULL THEN
  IF NOT EXISTS(SELECT FROM catalog.product_categories WHERE id=parent AND active) THEN RETURN '409'::jsonb; END IF;
  IF action='update' AND EXISTS(
   WITH RECURSIVE ancestors AS (
    SELECT id,parent_id FROM catalog.product_categories WHERE id=parent
    UNION ALL SELECT node.id,node.parent_id FROM catalog.product_categories node JOIN ancestors a ON node.id=a.parent_id
   ) SELECT FROM ancestors WHERE id=target
  ) THEN RETURN '409'::jsonb; END IF;
 END IF;
 IF action='update' AND NOT enabled AND EXISTS(SELECT FROM catalog.product_categories WHERE parent_id=target AND active)
 THEN RETURN '409'::jsonb; END IF;
 IF action='create' THEN
  IF target<>0 OR request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000' OR NOT enabled
  THEN RETURN '400'::jsonb; END IF;
  SELECT * INTO old FROM catalog.product_category_creations WHERE request_id=request_key;
  IF FOUND THEN
   IF old.actor<>subject OR old.payload<>payload THEN RETURN '409'::jsonb; END IF;
   RETURN old.receipt;
  END IF;
  IF (SELECT count(*) FROM catalog.product_categories)>=1000 THEN RETURN '409'::jsonb; END IF;
  IF EXISTS(SELECT FROM catalog.product_category_terms WHERE product_category_terms.term=ANY(terms))
  THEN RETURN '409'::jsonb; END IF;
  INSERT INTO catalog.product_categories(name_ar,name_en,aliases,active,parent_id,sort_order,icon) VALUES(ar,en,alias_values,true,parent,position_value,icon_value) RETURNING * INTO c;
 ELSE
  SELECT * INTO c FROM catalog.product_categories WHERE id=target FOR UPDATE;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  IF expected IS NULL OR c.revision<>expected THEN RETURN '409'::jsonb; END IF;
  IF (c.name_ar,c.name_en,c.aliases,c.active,c.parent_id,c.sort_order,c.icon) IS NOT DISTINCT FROM (ar,en,alias_values,enabled,parent,position_value,icon_value) THEN RETURN catalog.category_json(c); END IF;
  IF EXISTS(SELECT FROM catalog.product_category_terms t WHERE t.term=ANY(terms) AND t.category_id<>target)
  THEN RETURN '409'::jsonb; END IF;
  previous:=catalog.category_json(c);
  UPDATE catalog.product_categories SET name_ar=ar,name_en=en,aliases=alias_values,active=enabled,parent_id=parent,sort_order=position_value,icon=icon_value,revision=revision+1
   WHERE id=target RETURNING * INTO c;
  DELETE FROM catalog.product_category_terms WHERE category_id=target;
 END IF;
 FOREACH term IN ARRAY terms LOOP
  INSERT INTO catalog.product_category_terms(term,category_id) VALUES(term,c.id);
 END LOOP;
 INSERT INTO catalog.product_category_events(category_id,actor,previous,current_value)
 VALUES(c.id,subject,previous,catalog.category_json(c));
 IF action='create' THEN
  INSERT INTO catalog.product_category_creations VALUES(request_key,subject,payload,catalog.category_json(c));
 END IF;
 RETURN catalog.category_json(c);
EXCEPTION WHEN unique_violation THEN RETURN '409'::jsonb;
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.assign_product_category(subject uuid,product bigint,expected bigint,category bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE p catalog.shared_products%ROWTYPE; c catalog.product_categories%ROWTYPE;
BEGIN
 IF NOT catalog.lock_category_operator(subject) THEN RETURN NULL; END IF;
 IF category IS NULL THEN RETURN '400'::jsonb; END IF;
 IF category IS NOT NULL THEN
  SELECT * INTO c FROM catalog.product_categories WHERE id=category FOR SHARE;
  IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
 END IF;
 SELECT * INTO p FROM catalog.shared_products WHERE id=product FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF expected IS NULL OR expected<>p.revision THEN RETURN '409'::jsonb; END IF;
 IF p.category_id IS NOT DISTINCT FROM category THEN RETURN jsonb_build_object('revision',p.revision::text); END IF;
 IF category IS NOT NULL AND NOT c.active THEN RETURN '409'::jsonb; END IF;
 UPDATE catalog.shared_products SET category_id=category,revision=revision+1 WHERE id=product;
 UPDATE catalog.store_items i SET revision=i.revision+1 FROM catalog.store_skus k
 JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
 JOIN catalog.products pr ON pr.id=v.product_id AND pr.store_id=v.store_id
 JOIN catalog.shared_variants sv ON sv.id=pr.shared_variant_id
 WHERE i.sku_id=k.id AND sv.product_id=product;
 INSERT INTO catalog.shared_catalogue_events(product_id,actor,action,details)
 VALUES(product,subject,'assign_category',jsonb_build_object('previous',p.category_id,'categoryId',category));
 RETURN jsonb_build_object('revision',(p.revision+1)::text);
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.public_offer_category(shared_variant bigint) RETURNS jsonb
LANGUAGE sql STABLE SET search_path=pg_catalog AS $$
 SELECT jsonb_build_object('id',c.id,'nameAr',c.name_ar,'nameEn',c.name_en,'aliases',c.aliases,
  'parentId',c.parent_id,'sortOrder',c.sort_order,'icon',c.icon)
 FROM catalog.shared_variants v JOIN catalog.shared_products p ON p.id=v.product_id
 JOIN catalog.product_categories c ON c.id=p.category_id AND c.active WHERE v.id=shared_variant;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION catalog.public_product_categories(after_id bigint) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT coalesce(jsonb_agg(catalog.category_json(c)-'revision'-'active' ORDER BY c.id),'[]'::jsonb)
 FROM (SELECT * FROM catalog.product_categories WHERE active AND id>after_id ORDER BY id LIMIT 100) c
 WHERE after_id BETWEEN 0 AND 9007199254740991;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.proposal_json(target bigint) RETURNS jsonb
LANGUAGE sql STABLE SET search_path=pg_catalog AS $$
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
-- +goose StatementBegin
CREATE FUNCTION catalog.submit_categorized_proposal(subject uuid,target_store bigint,request_key uuid,scope_value text,
 title_value text,brand_value text,label_value text,attrs jsonb,code text,category bigint) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE result jsonb; p catalog.catalogue_proposals%ROWTYPE;
BEGIN
 IF NOT catalog.shared_store_access(subject,target_store) THEN RETURN NULL; END IF;
 IF category IS NULL THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('catalog.proposals:'||target_store::text,0));
 SELECT * INTO p FROM catalog.catalogue_proposals WHERE store_id=target_store AND request_id=request_key;
 IF FOUND THEN
  IF p.category_id IS DISTINCT FROM category THEN RETURN '409'::jsonb; END IF;
 ELSE
  PERFORM 1 FROM catalog.product_categories WHERE id=category AND active FOR SHARE;
  IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
 END IF;
 result:=catalog.submit_proposal(subject,target_store,request_key,scope_value,title_value,brand_value,label_value,attrs,code);
 IF jsonb_typeof(result)='object' THEN
  UPDATE catalog.catalogue_proposals SET category_id=category WHERE id=(result->>'id')::bigint AND category_id IS NULL;
  RETURN catalog.proposal_json((result->>'id')::bigint);
 END IF;
 RETURN result;
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.resolve_proposal(subject uuid,target bigint,action_value text,chosen bigint,note_value text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
-- +goose StatementBegin
CREATE FUNCTION catalog.lock_variant_category(target_store bigint,variant bigint) RETURNS boolean
LANGUAGE plpgsql SET search_path=pg_catalog AS $$
BEGIN
 PERFORM 1 FROM catalog.shared_variants v JOIN catalog.shared_products p ON p.id=v.product_id
  JOIN catalog.product_categories c ON c.id=p.category_id AND c.active
  WHERE v.id=variant AND (p.scope_store_id IS NULL OR p.scope_store_id=target_store) FOR SHARE OF p,c;
 RETURN FOUND;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.lock_variant_category(bigint,bigint) FROM PUBLIC;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.create_shared_catalogue_offer(subject uuid,target_store bigint,variant bigint,
 request_key uuid,unit text,price bigint,currency text,quantity integer,available boolean) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF NOT catalog.shared_store_access(subject,target_store) THEN RETURN NULL; END IF;
 IF EXISTS(SELECT FROM catalog.store_items i JOIN inventory.variable_sale_units v ON v.stock_id=i.stock_id
  WHERE i.store_id=target_store AND i.request_id=request_key) THEN RETURN '404'::jsonb; END IF;
 -- Retrying an existing offer still returns its original receipt after category retirement.
 IF NOT EXISTS(SELECT FROM catalog.store_items WHERE store_id=target_store AND request_id=request_key) THEN
  IF NOT catalog.lock_variant_category(target_store,variant) THEN RETURN '409'::jsonb; END IF;
 END IF;
 RETURN catalog.create_shared_catalogue_offer_legacy(subject,target_store,variant,request_key,unit,price,currency,quantity,available);
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.create_shared_offer(subject uuid,target_store bigint,target_item bigint,request_key uuid,
 expected bigint,item_price bigint,item_currency text,item_available boolean) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF NOT catalog.shared_store_access(subject,target_store) THEN RETURN 0; END IF;
 IF inventory.is_variable_offer(target_store,target_item) THEN RETURN 0; END IF;
 IF NOT EXISTS(SELECT FROM catalog.store_items WHERE store_id=target_store AND request_id=request_key) THEN
  PERFORM 1 FROM catalog.store_items i JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
   JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
   JOIN catalog.products p ON p.id=v.product_id AND p.store_id=v.store_id
   JOIN catalog.shared_variants sv ON sv.id=p.shared_variant_id JOIN catalog.shared_products sp ON sp.id=sv.product_id
   JOIN catalog.product_categories c ON c.id=sp.category_id AND c.active
   WHERE i.id=target_item AND i.store_id=target_store FOR SHARE OF sp,c;
  IF NOT FOUND THEN RETURN -1; END IF;
 END IF;
 RETURN catalog.create_shared_offer_legacy(subject,target_store,target_item,request_key,expected,item_price,item_currency,item_available);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.create_variable_sale_offer(
 subject uuid,target_store bigint,variant bigint,request_key uuid,kind text,rate bigint,currency text,
 available_base integer,available boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
 result:=catalog.create_shared_catalogue_offer_legacy(subject,target_store,variant,request_key,
  inventory.measured_base_unit(kind),rate,currency,available_base,available);
 IF jsonb_typeof(result)='object' AND prior IS NULL THEN
  SELECT stock_id INTO STRICT stock FROM catalog.store_items
   WHERE id=(result->>'itemId')::bigint AND store_id=target_store;
  INSERT INTO inventory.variable_sale_units(stock_id,kind,basis_base) VALUES(stock,kind,1000);
  INSERT INTO catalog.variable_offer_terms(item_id) VALUES((result->>'itemId')::bigint);
 END IF;
 RETURN result;
END;
$$;
-- +goose StatementEnd

REVOKE ALL ON FUNCTION catalog.public_product_categories(bigint),
 catalog.submit_categorized_proposal(uuid,bigint,uuid,text,text,text,text,jsonb,text,bigint) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION catalog.submit_proposal(uuid,bigint,uuid,text,text,text,text,jsonb,text) FROM scope_runtime;
GRANT EXECUTE ON FUNCTION catalog.public_product_categories(bigint),
 catalog.submit_categorized_proposal(uuid,bigint,uuid,text,text,text,text,jsonb,text,bigint) TO scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION catalog.marketplace_category_offers(category bigint,page_offset bigint) RETURNS jsonb
LANGUAGE sql STABLE STRICT SECURITY DEFINER SET search_path=pg_catalog AS $$
 WITH RECURSIVE subtree AS (
  SELECT id FROM catalog.product_categories WHERE id=category AND active
  UNION ALL SELECT c.id FROM catalog.product_categories c JOIN subtree t ON c.parent_id=t.id WHERE c.active
 ), matches AS MATERIALIZED (
  SELECT i.id,i.store_id FROM merchants.published_stores store
  JOIN catalog.store_items i ON i.store_id=store.id AND i.available
  JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
  JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
  JOIN catalog.products p ON p.id=v.product_id AND p.store_id=v.store_id
  JOIN catalog.shared_variants sv ON sv.id=p.shared_variant_id
  JOIN catalog.shared_products sp ON sp.id=sv.product_id JOIN subtree t ON t.id=sp.category_id
  WHERE page_offset BETWEEN 0 AND 1000
    AND NOT EXISTS(SELECT FROM inventory.variable_sale_units m WHERE m.stock_id=i.stock_id)
 ), entries AS (
  SELECT x.id,x.store_id,entry.offer FROM matches x
  CROSS JOIN LATERAL jsonb_array_elements(catalog.public_catalogue_selection(x.store_id,0,ARRAY[x.id])) entry(offer)
  ORDER BY x.id LIMIT 24 OFFSET greatest(0,least(page_offset,1000))
 )
 SELECT coalesce(jsonb_agg(offer ORDER BY id),'[]'::jsonb) FROM entries;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.marketplace_category_offers(bigint,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION catalog.marketplace_category_offers(bigint,bigint) TO scope_runtime;
-- +goose Down
-- Category identities and assignments are retained by forward recovery.
