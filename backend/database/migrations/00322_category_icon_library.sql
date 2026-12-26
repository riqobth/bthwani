-- +goose Up
-- Immutable, rights-recorded PNGs shared by the two platform category owners.
CREATE TABLE content.category_icons (
 digest text PRIMARY KEY CHECK(digest ~ '^[0-9a-f]{64}$'),
 image bytea NOT NULL CHECK(octet_length(image) BETWEEN 16 AND 1100000
  AND substring(image from 1 for 8)=decode('89504e470d0a1a0a','hex')),
 label text NOT NULL CHECK(char_length(label) BETWEEN 1 AND 80 AND label=btrim(label) AND label !~ '[[:cntrl:]]'),
 rights_reference text NOT NULL CHECK(char_length(rights_reference) BETWEEN 1 AND 240 AND rights_reference=btrim(rights_reference) AND rights_reference !~ '[[:cntrl:]]'),
 actor uuid NOT NULL,
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK(digest=encode(sha256(image),'hex'))
);
REVOKE ALL ON content.category_icons FROM PUBLIC;
ALTER TABLE catalog.product_categories DROP CONSTRAINT product_categories_icon_check;
ALTER TABLE catalog.product_categories ADD CONSTRAINT product_categories_icon_check CHECK
 (icon IN ('grid','shopping-bag','shopping-cart','coffee','heart','smartphone','home','droplet','book','package','briefcase','gift','truck','map','plus-circle','sun','monitor','shirt','star','tool','layers','music','camera','tag')
  OR icon ~ '^image:[0-9a-f]{64}$');
ALTER TABLE merchants.discovery_categories DROP CONSTRAINT discovery_categories_icon_check;
ALTER TABLE merchants.discovery_categories ADD CONSTRAINT discovery_categories_icon_check CHECK
 (icon IN ('grid','shopping-bag','shopping-cart','coffee','heart','smartphone','home','droplet','book','package','briefcase','gift','truck','map','plus-circle','sun','monitor','shirt','star','tool','layers','music','camera','tag','restaurant','produce','meat','pharmacy','bakery','perfume','clothing','electronics','groceries','stationery','household','parcel','ride','cleaning','accessories','honey')
  OR icon ~ '^image:[0-9a-f]{64}$');
-- +goose StatementBegin
CREATE FUNCTION content.lock_category_icon_operator(subject uuid) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 PERFORM 1 FROM operators.operators o JOIN identity.identity_links l ON l.person_id=o.person_id
 WHERE l.provider_subject=subject AND o.state='active' FOR SHARE OF o,l;
 RETURN FOUND;
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION content.save_category_icon(subject uuid, image bytea, label text, rights text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE d text; existing content.category_icons%ROWTYPE;
BEGIN
 IF NOT content.lock_category_icon_operator(subject) THEN RETURN NULL; END IF;
 IF image IS NULL OR octet_length(image) NOT BETWEEN 16 AND 1100000
  OR substring(image from 1 for 8)<>decode('89504e470d0a1a0a','hex')
  OR label IS NULL OR char_length(label) NOT BETWEEN 1 AND 80 OR label<>btrim(label) OR label ~ '[[:cntrl:]]'
  OR rights IS NULL OR char_length(rights) NOT BETWEEN 1 AND 240 OR rights<>btrim(rights) OR rights ~ '[[:cntrl:]]'
 THEN RETURN '400'::jsonb; END IF;
 d:=encode(sha256(image),'hex');
 PERFORM pg_advisory_xact_lock(hashtextextended('content.category-icons',0));
 SELECT * INTO existing FROM content.category_icons WHERE digest=d;
 IF FOUND THEN
  IF existing.label<>label OR existing.rights_reference<>rights THEN RETURN '409'::jsonb; END IF;
 ELSE
  IF (SELECT count(*) FROM content.category_icons)>=1000 THEN RETURN '409'::jsonb; END IF;
  INSERT INTO content.category_icons(digest,image,label,rights_reference,actor) VALUES(d,image,label,rights,subject);
 END IF;
 RETURN jsonb_build_object('digest',d,'label',label,'rightsReference',rights);
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION content.list_category_icons(subject uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF NOT content.lock_category_icon_operator(subject) THEN RETURN NULL; END IF;
 RETURN coalesce((SELECT jsonb_agg(jsonb_build_object('digest',digest,'label',label,'rightsReference',rights_reference)
  ORDER BY created_at DESC,digest) FROM content.category_icons),'[]'::jsonb);
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION content.operator_category_icon(subject uuid, version text) RETURNS bytea
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF NOT content.lock_category_icon_operator(subject) THEN RETURN NULL; END IF;
 RETURN (SELECT image FROM content.category_icons WHERE digest=version);
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION content.public_category_icon(version text) RETURNS bytea
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT i.image FROM content.category_icons i WHERE i.digest=version AND (
  EXISTS(SELECT FROM catalog.product_categories c WHERE c.active AND c.icon='image:'||version)
  OR EXISTS(SELECT FROM merchants.discovery_categories c WHERE c.active AND c.icon='image:'||version)
 );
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
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION merchants.manage_discovery_category(subject uuid,target bigint,request_key uuid,expected bigint,payload jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE c merchants.discovery_categories%ROWTYPE; prior merchants.discovery_category_creations%ROWTYPE;
 ar text; icon_value text; destination_value text; position_value integer; enabled boolean; previous jsonb;
BEGIN
 IF NOT merchants.lock_category_operator(subject) THEN RETURN NULL; END IF;
 IF payload IS NULL OR jsonb_typeof(payload)<>'object' OR NOT payload ?& ARRAY['nameAr','destination','icon','sortOrder','active']
 OR payload-ARRAY['nameAr','destination','icon','sortOrder','active']<>'{}'::jsonb
 OR jsonb_typeof(payload->'nameAr')<>'string' OR jsonb_typeof(payload->'icon')<>'string'
 OR jsonb_typeof(payload->'destination')<>'string' OR payload->>'destination' NOT IN ('stores','parcels','rides')
 OR jsonb_typeof(payload->'sortOrder')<>'number' OR (payload->>'sortOrder') !~ '^[0-9]{1,5}$'
 OR jsonb_typeof(payload->'active')<>'boolean' THEN RETURN '400'::jsonb; END IF;
 ar:=payload->>'nameAr'; icon_value:=payload->>'icon'; destination_value:=payload->>'destination'; position_value:=(payload->>'sortOrder')::integer;
 enabled:=(payload->>'active')::boolean;
 IF char_length(ar) NOT BETWEEN 1 AND 80 OR ar<>btrim(ar) OR ar ~ '[[:cntrl:]]' OR position_value>10000
 OR (icon_value NOT IN ('grid','shopping-bag','shopping-cart','coffee','heart','smartphone','home','droplet','book','package','briefcase','gift','truck','map','plus-circle','sun','monitor','shirt','star','tool','layers','music','camera','tag','restaurant','produce','meat','pharmacy','bakery','perfume','clothing','electronics','groceries','stationery','household','parcel','ride','cleaning','accessories','honey') AND icon_value !~ '^image:[0-9a-f]{64}$')
 THEN RETURN '400'::jsonb; END IF;
 IF icon_value LIKE 'image:%' AND NOT EXISTS(SELECT FROM content.category_icons WHERE digest=substring(icon_value from 7)) THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('merchants.store-categories',0));
 IF target=0 THEN
  IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000' OR NOT enabled THEN RETURN '400'::jsonb; END IF;
  SELECT * INTO prior FROM merchants.discovery_category_creations WHERE request_id=request_key;
  IF FOUND THEN
   IF prior.actor<>subject OR prior.payload<>payload THEN RETURN '409'::jsonb; END IF;
   RETURN prior.receipt;
  END IF;
  IF (SELECT count(*) FROM merchants.discovery_categories)>=100 THEN RETURN '409'::jsonb; END IF;
  INSERT INTO merchants.discovery_categories(name_ar,destination,icon,sort_order,active) VALUES(ar,destination_value,icon_value,position_value,true) RETURNING * INTO c;
 ELSE
  SELECT * INTO c FROM merchants.discovery_categories WHERE id=target FOR UPDATE;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  IF expected IS NULL OR c.revision<>expected THEN RETURN '409'::jsonb; END IF;
  IF destination_value<>'stores' AND EXISTS(SELECT FROM merchants.store_drafts WHERE category_id=target) THEN RETURN '409'::jsonb; END IF;
  IF (c.name_ar,c.destination,c.icon,c.sort_order,c.active)=(ar,destination_value,icon_value,position_value,enabled) THEN RETURN merchants.discovery_category_json(c); END IF;
  previous:=merchants.discovery_category_json(c);
  UPDATE merchants.discovery_categories SET name_ar=ar,destination=destination_value,icon=icon_value,sort_order=position_value,active=enabled,revision=revision+1
   WHERE id=target RETURNING * INTO c;
 END IF;
 INSERT INTO merchants.discovery_category_events(category_id,actor,previous,current_value)
 VALUES(c.id,subject,previous,merchants.discovery_category_json(c));
 IF target=0 THEN INSERT INTO merchants.discovery_category_creations VALUES(request_key,subject,payload,merchants.discovery_category_json(c)); END IF;
 RETURN merchants.discovery_category_json(c);
EXCEPTION WHEN unique_violation THEN RETURN '409'::jsonb;
END;
$$;
-- +goose StatementEnd

REVOKE ALL ON FUNCTION content.lock_category_icon_operator(uuid),content.save_category_icon(uuid,bytea,text,text),
 content.list_category_icons(uuid),content.operator_category_icon(uuid,text),content.public_category_icon(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION content.save_category_icon(uuid,bytea,text,text),content.list_category_icons(uuid),
 content.operator_category_icon(uuid,text),content.public_category_icon(text) TO scope_runtime;
-- +goose Down
-- Preserve uploaded images and category audit history for forward recovery.
