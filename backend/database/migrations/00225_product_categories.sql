-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION catalog.category_term(value text) RETURNS text
LANGUAGE sql IMMUTABLE STRICT SET search_path=pg_catalog AS $$
 SELECT btrim(regexp_replace(regexp_replace(translate(lower(value),'أإآٱـ','اااا'),
 '[ً-ْٰ]','','g'),'[[:space:][:punct:]،؛؟]+',' ','g'));
$$;
-- +goose StatementEnd
CREATE TABLE catalog.product_categories (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 name_ar text NOT NULL CHECK(char_length(name_ar) BETWEEN 1 AND 120),
 name_en text NOT NULL CHECK(char_length(name_en)<=120),
 aliases text[] NOT NULL CHECK(cardinality(aliases)<=8),
 active boolean NOT NULL DEFAULT true,
 revision bigint NOT NULL DEFAULT 1 CHECK(revision>0)
);
CREATE TABLE catalog.product_category_terms (
 term text PRIMARY KEY,
 category_id bigint NOT NULL REFERENCES catalog.product_categories(id)
);
CREATE INDEX product_category_terms_category ON catalog.product_category_terms(category_id);
CREATE TABLE catalog.product_category_creations (
 request_id uuid PRIMARY KEY, actor uuid NOT NULL, payload jsonb NOT NULL, receipt jsonb NOT NULL
);
CREATE TABLE catalog.product_category_events (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 category_id bigint NOT NULL REFERENCES catalog.product_categories(id), actor uuid NOT NULL,
 previous jsonb, current_value jsonb NOT NULL, recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
ALTER TABLE catalog.shared_products ADD COLUMN category_id bigint REFERENCES catalog.product_categories(id);
REVOKE ALL ON catalog.product_categories,catalog.product_category_terms,catalog.product_category_creations,catalog.product_category_events FROM PUBLIC,scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION catalog.category_json(c catalog.product_categories) RETURNS jsonb
LANGUAGE sql STABLE SET search_path=pg_catalog AS $$
 SELECT jsonb_build_object('id',c.id,'nameAr',c.name_ar,'nameEn',c.name_en,'aliases',c.aliases,
 'active',c.active,'revision',c.revision::text);
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION catalog.lock_category_operator(subject uuid) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 PERFORM o.id FROM operators.operators o JOIN identity.identity_links l ON l.person_id=o.person_id
 WHERE l.provider_subject=subject AND o.state='active' FOR SHARE OF o,l;
 RETURN FOUND;
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION catalog.manage_product_category(subject uuid,action text,target bigint,request_key uuid,expected bigint,payload jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE c catalog.product_categories%ROWTYPE; old catalog.product_category_creations%ROWTYPE;
 ar text; en text; alias_values text[]; terms text[]; term text; enabled boolean; previous jsonb;
BEGIN
 IF NOT catalog.lock_category_operator(subject) THEN RETURN NULL; END IF;
 IF action NOT IN ('create','update') OR payload IS NULL OR jsonb_typeof(payload)<>'object'
 OR NOT payload ?& ARRAY['nameAr','nameEn','aliases','active']
 OR payload-ARRAY['nameAr','nameEn','aliases','active']<>'{}'::jsonb
 OR jsonb_typeof(payload->'nameAr')<>'string' OR jsonb_typeof(payload->'nameEn')<>'string'
 OR jsonb_typeof(payload->'aliases')<>'array' OR jsonb_typeof(payload->'active')<>'boolean'
 THEN RETURN '400'::jsonb; END IF;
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
  INSERT INTO catalog.product_categories(name_ar,name_en,aliases,active) VALUES(ar,en,alias_values,true) RETURNING * INTO c;
 ELSE
  SELECT * INTO c FROM catalog.product_categories WHERE id=target FOR UPDATE;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  IF expected IS NULL OR c.revision<>expected THEN RETURN '409'::jsonb; END IF;
  IF (c.name_ar,c.name_en,c.aliases,c.active)=(ar,en,alias_values,enabled) THEN RETURN catalog.category_json(c); END IF;
  IF EXISTS(SELECT FROM catalog.product_category_terms t WHERE t.term=ANY(terms) AND t.category_id<>target)
  THEN RETURN '409'::jsonb; END IF;
  previous:=catalog.category_json(c);
  UPDATE catalog.product_categories SET name_ar=ar,name_en=en,aliases=alias_values,active=enabled,revision=revision+1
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
CREATE FUNCTION catalog.product_category_page(subject uuid,after_id bigint) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF NOT catalog.shared_operator(subject) THEN RETURN NULL; END IF;
 IF after_id IS NULL OR after_id<0 THEN RETURN '400'::jsonb; END IF;
 RETURN coalesce((SELECT jsonb_agg(catalog.category_json(c) ORDER BY c.id)
 FROM (SELECT * FROM catalog.product_categories WHERE id>after_id ORDER BY id LIMIT 100) c),'[]'::jsonb);
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION catalog.assign_product_category(subject uuid,product bigint,expected bigint,category bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE p catalog.shared_products%ROWTYPE; c catalog.product_categories%ROWTYPE;
BEGIN
 IF NOT catalog.lock_category_operator(subject) THEN RETURN NULL; END IF;
 IF category IS NOT NULL THEN
  SELECT * INTO c FROM catalog.product_categories WHERE id=category FOR SHARE;
  IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
 END IF;
 SELECT * INTO p FROM catalog.shared_products WHERE id=product FOR UPDATE;
 IF NOT FOUND OR p.scope_store_id IS NOT NULL THEN RETURN '404'::jsonb; END IF;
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
CREATE FUNCTION catalog.suggest_product_categories(subject uuid,target_store bigint,titles jsonb) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE title jsonb; normalized text; result jsonb:='[]'; matches jsonb;
BEGIN
 IF NOT catalog.shared_store_access(subject,target_store) THEN RETURN NULL; END IF;
 IF titles IS NULL OR jsonb_typeof(titles)<>'array' THEN RETURN '400'::jsonb; END IF;
 IF jsonb_array_length(titles) NOT BETWEEN 1 AND 100 THEN RETURN '400'::jsonb; END IF;
 FOR title IN SELECT value FROM jsonb_array_elements(titles) LOOP
  IF jsonb_typeof(title)<>'string' OR char_length(title#>>'{}') NOT BETWEEN 1 AND 120
   OR title#>>'{}' ~ '[[:cntrl:]]' THEN RETURN '400'::jsonb; END IF;
  normalized:=catalog.category_term(title#>>'{}');
  SELECT coalesce(jsonb_agg(jsonb_build_object('id',x.id,'nameAr',x.name_ar,'nameEn',x.name_en)
    ORDER BY x.score DESC,x.id),'[]'::jsonb) INTO matches
  FROM (SELECT c.id,c.name_ar,c.name_en,max(char_length(t.term)) score
   FROM catalog.product_category_terms t JOIN catalog.product_categories c ON c.id=t.category_id
   WHERE c.active AND char_length(t.term)>=3 AND strpos(' '||normalized||' ',' '||t.term||' ')>0
   GROUP BY c.id,c.name_ar,c.name_en ORDER BY score DESC,c.id LIMIT 3) x;
  result:=result||jsonb_build_array(matches);
 END LOOP;
 RETURN result;
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.shared_variant_json(target bigint) RETURNS jsonb
LANGUAGE sql STABLE SET search_path=pg_catalog AS $$
 SELECT jsonb_build_object('productId',p.id,'variantId',v.id,'title',p.title,'brand',p.brand,
  'label',v.label,'attributes',v.attributes,'gtin',coalesce(v.gtin,''),'revision',p.revision::text,
  'scopeStoreId',p.scope_store_id,'categoryId',p.category_id)
 FROM catalog.shared_variants v JOIN catalog.shared_products p ON p.id=v.product_id WHERE v.id=target;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.lock_category_operator(uuid),catalog.category_term(text),catalog.category_json(catalog.product_categories),
 catalog.manage_product_category(uuid,text,bigint,uuid,bigint,jsonb),catalog.product_category_page(uuid,bigint),
 catalog.assign_product_category(uuid,bigint,bigint,bigint),catalog.suggest_product_categories(uuid,bigint,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION catalog.manage_product_category(uuid,text,bigint,uuid,bigint,jsonb),
 catalog.product_category_page(uuid,bigint),catalog.assign_product_category(uuid,bigint,bigint,bigint),
 catalog.suggest_product_categories(uuid,bigint,jsonb) TO scope_runtime;
-- +goose Down
-- Preserve category identities and assignments through forward recovery.
