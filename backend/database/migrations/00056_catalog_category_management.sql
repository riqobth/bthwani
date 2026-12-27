-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION catalog.assign_product_category(subject uuid, product bigint, expected bigint, category bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION catalog.assign_product_category(subject uuid, product bigint, expected bigint, category bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.assign_product_category(subject uuid, product bigint, expected bigint, category bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.category_json(c catalog.product_categories) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('id',c.id,'nameAr',c.name_ar,'nameEn',c.name_en,'aliases',c.aliases,
  'active',c.active,'revision',c.revision::text,'parentId',c.parent_id,'sortOrder',c.sort_order,'icon',c.icon);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.category_json(c catalog.product_categories) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION catalog.category_term(value text) RETURNS text
    LANGUAGE sql IMMUTABLE STRICT
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT btrim(regexp_replace(regexp_replace(translate(lower(value),'أإآٱـ','اااا'),
 '[ً-ْٰ]','','g'),'[[:space:][:punct:]،؛؟]+',' ','g'));
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.category_term(value text) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION catalog.create_categorized_shared_product(subject uuid, request_key uuid, category bigint, product_title text, product_brand text, variant_label text, attrs jsonb, code text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION catalog.create_categorized_shared_product(subject uuid, request_key uuid, category bigint, product_title text, product_brand text, variant_label text, attrs jsonb, code text) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.create_categorized_shared_product(subject uuid, request_key uuid, category bigint, product_title text, product_brand text, variant_label text, attrs jsonb, code text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.lock_category_operator(subject uuid) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 PERFORM o.id FROM operators.operators o JOIN identity.identity_links l ON l.person_id=o.person_id
 WHERE l.provider_subject=subject AND o.state='active' FOR SHARE OF o,l;
 RETURN FOUND;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.lock_category_operator(subject uuid) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION catalog.lock_variant_category(target_store bigint, variant bigint) RETURNS boolean
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 PERFORM 1 FROM catalog.shared_variants v JOIN catalog.shared_products p ON p.id=v.product_id
  JOIN catalog.product_categories c ON c.id=p.category_id AND c.active
  WHERE v.id=variant AND (p.scope_store_id IS NULL OR p.scope_store_id=target_store) FOR SHARE OF p,c;
 RETURN FOUND;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.lock_variant_category(target_store bigint, variant bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION catalog.manage_product_category(subject uuid, action text, target bigint, request_key uuid, expected bigint, payload jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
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
 OR jsonb_typeof(payload->'icon')<>'string' OR ((payload->>'icon') NOT IN ('grid','shopping-bag','shopping-cart','coffee','heart','smartphone','home','droplet','book','package','briefcase','gift','truck','map','plus-circle','sun','monitor','shirt','star','tool','layers','music','camera','tag') AND (payload->>'icon') !~ '^image:[0-9a-f]{64}$')
 THEN RETURN '400'::jsonb; END IF;
 parent:=(payload->>'parentId')::bigint; position_value:=(payload->>'sortOrder')::integer; icon_value:=payload->>'icon';
 IF icon_value LIKE 'image:%' AND NOT EXISTS(SELECT FROM content.category_icons WHERE digest=substring(icon_value from 7)) THEN RETURN '400'::jsonb; END IF;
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
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.manage_product_category(subject uuid, action text, target bigint, request_key uuid, expected bigint, payload jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.manage_product_category(subject uuid, action text, target bigint, request_key uuid, expected bigint, payload jsonb) TO scope_runtime;
