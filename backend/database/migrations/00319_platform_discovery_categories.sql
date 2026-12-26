-- +goose Up
-- Discovery destinations are platform owned. Only Store destinations can be
-- assigned to Stores.
CREATE TABLE merchants.discovery_categories (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 name_ar text NOT NULL CHECK(char_length(name_ar) BETWEEN 1 AND 80 AND name_ar=btrim(name_ar)),
 destination text NOT NULL CHECK(destination IN ('stores','parcels','rides')),
 icon text NOT NULL CHECK(icon IN ('grid','shopping-bag','shopping-cart','coffee','heart','smartphone','home','droplet','book','package','briefcase','gift','truck','map','plus-circle','sun','monitor','shirt','star','tool','layers','music','camera','tag')),
 sort_order integer NOT NULL CHECK(sort_order BETWEEN 0 AND 10000),
 active boolean NOT NULL DEFAULT true,
 revision bigint NOT NULL DEFAULT 1 CHECK(revision>0)
);
CREATE UNIQUE INDEX discovery_category_name ON merchants.discovery_categories(lower(name_ar));
CREATE TABLE merchants.discovery_category_creations(request_id uuid PRIMARY KEY,actor uuid NOT NULL,payload jsonb NOT NULL,receipt jsonb NOT NULL);
CREATE TABLE merchants.discovery_category_events(
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 category_id bigint NOT NULL REFERENCES merchants.discovery_categories(id),actor uuid NOT NULL,
 store_id bigint REFERENCES merchants.stores(id),previous jsonb,current_value jsonb NOT NULL,
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
ALTER TABLE merchants.store_drafts ADD COLUMN category_id bigint REFERENCES merchants.discovery_categories(id);
REVOKE ALL ON merchants.discovery_categories,merchants.discovery_category_creations,merchants.discovery_category_events FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
DO $$
BEGIN
 INSERT INTO merchants.discovery_categories(name_ar,icon,sort_order,destination)
 SELECT name_ar,icon,sort_order,'stores' FROM (VALUES
  ('المطاعم','shopping-bag',10),('البقالات والسوبر ماركت','shopping-cart',20),
  ('الخضروات والفواكه','sun',30),('المخابز والحلويات','coffee',40),
  ('الصيدليات','plus-circle',50),('العطور والتجميل','droplet',60),
  ('الملابس والإكسسوارات','shopping-bag',70),('الإلكترونيات','smartphone',80),
  ('المنزل والأدوات','home',90),('الكتب والقرطاسية','book',100),('الهدايا','gift',110)
 ) AS seed(name_ar,icon,sort_order);
 INSERT INTO merchants.discovery_categories(name_ar,icon,sort_order,destination) VALUES
  ('وصل لي','package',120,'parcels'),('نقل الركاب','map',130,'rides');
 -- Only exact matches are carried forward. Unmatched Stores remain available
 -- for explicit Operator classification.
 UPDATE merchants.store_drafts d SET category_id=c.id FROM merchants.discovery_categories c
 WHERE c.destination='stores' AND lower(btrim(d.activity))=lower(c.name_ar);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION merchants.discovery_category_json(c merchants.discovery_categories) RETURNS jsonb
LANGUAGE sql STABLE SET search_path=pg_catalog AS $$
 SELECT jsonb_build_object('id',c.id,'nameAr',c.name_ar,'destination',c.destination,'icon',c.icon,'sortOrder',c.sort_order,
  'active',c.active,'revision',c.revision::text);
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION merchants.lock_category_operator(subject uuid) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 PERFORM 1 FROM operators.operators o JOIN identity.identity_links l ON l.person_id=o.person_id
 WHERE l.provider_subject=subject AND o.state='active' FOR SHARE OF o,l;
 RETURN FOUND;
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION merchants.discovery_category_page(subject uuid,include_inactive boolean) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF include_inactive AND NOT EXISTS(SELECT FROM operators.operators o JOIN identity.identity_links l
  ON l.person_id=o.person_id WHERE l.provider_subject=subject AND o.state='active') THEN RETURN NULL; END IF;
 RETURN coalesce((SELECT jsonb_agg(merchants.discovery_category_json(c) ORDER BY c.sort_order,c.id)
  FROM merchants.discovery_categories c WHERE include_inactive OR c.active),'[]'::jsonb);
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION merchants.manage_discovery_category(subject uuid,target bigint,request_key uuid,expected bigint,payload jsonb)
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
 OR icon_value NOT IN ('grid','shopping-bag','shopping-cart','coffee','heart','smartphone','home','droplet','book','package','briefcase','gift','truck','map','plus-circle','sun','monitor','shirt','star','tool','layers','music','camera','tag')
 THEN RETURN '400'::jsonb; END IF;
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

CREATE OR REPLACE VIEW merchants.owner_drafts AS
 SELECT l.provider_subject,s.id,s.name,d.city,d.address,coalesce((SELECT name_ar FROM merchants.discovery_categories WHERE id=d.category_id),'') AS activity,d.stage,d.revision,d.category_id
 FROM merchants.store_drafts d JOIN merchants.stores s ON s.id=d.store_id
 JOIN merchants.store_owners o ON o.store_id=s.id
 JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 JOIN identity.identity_links l ON l.person_id=m.person_id
 JOIN identity.store_access_grants g ON g.store_id=s.id AND g.person_id=m.person_id AND g.revoked_at IS NULL;
CREATE OR REPLACE VIEW operators.submitted_stores AS
 SELECT s.id,s.name,d.city,d.address,coalesce(c.name_ar,'') AS activity,d.stage,d.revision,d.review_note,d.category_id
 FROM merchants.store_drafts d JOIN merchants.stores s ON s.id=d.store_id
 JOIN merchants.store_owners o ON o.store_id=s.id JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 LEFT JOIN merchants.discovery_categories c ON c.id=d.category_id WHERE d.stage='submitted';
CREATE OR REPLACE VIEW operators.reviewable_stores AS
 SELECT s.id,s.name,d.city,d.address,coalesce(c.name_ar,'') AS activity,d.stage,d.revision,d.review_note,d.category_id
 FROM merchants.store_drafts d JOIN merchants.stores s ON s.id=d.store_id
 JOIN merchants.store_owners o ON o.store_id=s.id JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 LEFT JOIN merchants.discovery_categories c ON c.id=d.category_id;

CREATE OR REPLACE VIEW merchants.direct_stores AS
    SELECT s.id, s.name, d.city, d.address, coalesce(sc.name_ar,'') AS activity, a.accepting_orders, a.pause_reason,
           a.pickup_enabled, a.delivery_enabled, a.schedule_enabled,
           merchants.store_schedule_open(a.store_id, now()) AS open_now,
           'Asia/Aden'::text AS time_zone, a.weekly_hours,
           COALESCE((
               SELECT jsonb_agg(
                   jsonb_build_object(
                       'cityId', c.id,
                       'countryCode', c.country_code,
                       'cityName', c.name,
                       'serviceAreaId', sa.id,
                       'serviceAreaName', sa.name
                   )
                   ORDER BY c.country_code, lower(c.name), c.id, lower(sa.name), sa.id
               )
               FROM merchants.store_service_areas ssa
               JOIN geography.service_areas sa ON sa.id = ssa.service_area_id AND sa.active
               JOIN geography.cities c ON c.id = sa.city_id AND c.active
               WHERE ssa.store_id = s.id
           ), '[]'::jsonb) AS service_areas,
           a.store_delivery_enabled,
           a.platform_delivery_enabled, d.category_id
    FROM merchants.store_drafts d
    JOIN merchants.stores s ON s.id = d.store_id
    JOIN merchants.store_owners o ON o.store_id = s.id
    JOIN merchants.merchants m ON m.id = o.merchant_id AND m.state = 'active'
    JOIN merchants.store_availability a ON a.store_id = s.id
    LEFT JOIN merchants.discovery_categories sc ON sc.id=d.category_id
    WHERE d.stage = 'published';
CREATE OR REPLACE VIEW merchants.published_stores AS
 SELECT p.* FROM merchants.direct_stores p JOIN merchants.store_drafts d ON d.store_id=p.id WHERE d.marketplace_consent IS TRUE;

-- The old free-text activity is replaced by the platform category identity.
DROP FUNCTION merchants.save_draft(uuid,bigint,bigint,text,text,text,text,text);
ALTER TABLE merchants.store_drafts DROP CONSTRAINT submitted_profile_complete;
ALTER TABLE merchants.store_drafts DROP COLUMN activity;
ALTER TABLE merchants.store_drafts ADD CONSTRAINT submitted_profile_complete
 CHECK(stage='draft' OR (btrim(city)<>'' AND btrim(address)<>''));

-- +goose StatementBegin
CREATE FUNCTION merchants.save_categorized_draft(subject uuid,target bigint,expected bigint,display_name text,new_city text,
 new_address text,category bigint,new_stage text) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE current_profile merchants.owner_drafts%ROWTYPE; category_active boolean;
BEGIN
 IF new_stage IS NULL OR new_stage NOT IN ('draft','submitted') OR
  (new_stage='submitted' AND (category IS NULL OR coalesce(btrim(new_city),'')='' OR coalesce(btrim(new_address),'')=''))
 THEN RETURN -1; END IF;
 IF NOT EXISTS(SELECT FROM merchants.owner_drafts WHERE provider_subject=subject AND id=target) THEN RETURN 0; END IF;
 IF category IS NOT NULL THEN
  SELECT active INTO category_active FROM merchants.discovery_categories WHERE id=category AND destination='stores' FOR SHARE;
  IF NOT FOUND THEN RETURN -1; END IF;
 END IF;
 SELECT * INTO current_profile FROM merchants.owner_drafts WHERE provider_subject=subject AND id=target FOR UPDATE;
 IF NOT FOUND THEN RETURN 0; END IF;
 IF expected IS NULL OR current_profile.revision<>expected THEN
  IF current_profile.revision-1=expected AND
   (current_profile.name,current_profile.city,current_profile.address,current_profile.category_id,current_profile.stage)
    IS NOT DISTINCT FROM (display_name,new_city,new_address,category,new_stage)
  THEN RETURN current_profile.revision; END IF;
  RETURN -1;
 END IF;
 IF category IS NOT NULL AND category_active IS DISTINCT FROM true AND
  (new_stage='submitted' OR current_profile.category_id IS DISTINCT FROM category) THEN RETURN -1; END IF;
 IF current_profile.stage='published' OR
  (current_profile.stage='submitted' AND (new_stage<>'draft' OR
   (current_profile.name,current_profile.city,current_profile.address,current_profile.category_id)
    IS DISTINCT FROM (display_name,new_city,new_address,category))) THEN RETURN -1; END IF;
 UPDATE merchants.stores SET name=display_name WHERE id=target;
 UPDATE merchants.store_drafts SET city=new_city,address=new_address,category_id=category,
  stage=new_stage,review_note='',revision=revision+1 WHERE store_id=target;
 RETURN expected+1;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION merchants.review_submission(operator_subject uuid, target bigint, expected bigint, decision text, note text)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    op_id bigint;
    current_draft merchants.store_drafts%ROWTYPE;
BEGIN
    SELECT o.id INTO op_id
    FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id
    WHERE l.provider_subject = operator_subject AND o.state = 'active'
    FOR SHARE OF o, l;
    IF NOT FOUND THEN RETURN -2; END IF;

    IF decision='publish' AND NOT EXISTS(
      SELECT FROM merchants.store_drafts d JOIN merchants.discovery_categories c ON c.id=d.category_id AND c.active AND c.destination='stores'
      WHERE d.store_id=target FOR SHARE OF c
    ) THEN RETURN -1; END IF;

    IF decision NOT IN ('publish', 'return_to_draft') OR (decision = 'return_to_draft' AND btrim(note) = '') THEN
        RETURN -1;
    END IF;

    SELECT d.* INTO current_draft
    FROM merchants.store_drafts d
    JOIN merchants.store_owners so ON so.store_id = d.store_id
    JOIN merchants.merchants m ON m.id = so.merchant_id AND m.state = 'active'
    WHERE d.store_id = target
    FOR UPDATE OF d;
    IF NOT FOUND THEN RETURN 0; END IF;

    IF current_draft.revision <> expected THEN
        IF current_draft.revision - 1 = expected AND
           ((decision = 'publish' AND current_draft.stage = 'published') OR
            (decision = 'return_to_draft' AND current_draft.stage = 'draft')) AND
           current_draft.review_note = note
        THEN
            RETURN current_draft.revision;
        END IF;
        RETURN -1;
    END IF;

    IF current_draft.stage <> 'submitted' THEN
        RETURN -1;
    END IF;

    IF decision = 'publish' THEN
        UPDATE merchants.store_drafts
        SET stage = 'published', published_at = now(), review_note = note, revision = revision + 1
        WHERE store_id = target;
    ELSE
        UPDATE merchants.store_drafts
        SET stage = 'draft', published_at = NULL, review_note = note, revision = revision + 1
        WHERE store_id = target;
    END IF;

    RETURN expected + 1;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION merchants.store_category_assignments(subject uuid,after_id bigint) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF NOT EXISTS(SELECT FROM operators.operators o JOIN identity.identity_links l ON l.person_id=o.person_id
  WHERE l.provider_subject=subject AND o.state='active') THEN RETURN NULL; END IF;
 IF after_id IS NULL OR after_id<0 THEN RETURN '400'::jsonb; END IF;
 RETURN coalesce((SELECT jsonb_agg(jsonb_build_object('id',x.store_id,'name',x.name,'categoryId',x.category_id,
  'revision',x.revision::text) ORDER BY x.store_id) FROM
  (SELECT d.store_id,s.name,d.category_id,d.revision FROM merchants.store_drafts d JOIN merchants.stores s ON s.id=d.store_id
   WHERE d.store_id>after_id ORDER BY d.store_id LIMIT 100) x),'[]'::jsonb);
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION merchants.assign_store_category(subject uuid,target bigint,expected bigint,category bigint) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE d merchants.store_drafts%ROWTYPE; c merchants.discovery_categories%ROWTYPE;
BEGIN
 IF NOT merchants.lock_category_operator(subject) THEN RETURN NULL; END IF;
 SELECT * INTO c FROM merchants.discovery_categories WHERE id=category AND active AND destination='stores' FOR SHARE;
 IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
 SELECT * INTO d FROM merchants.store_drafts WHERE store_id=target FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF expected IS NULL OR d.revision<>expected THEN RETURN '409'::jsonb; END IF;
 IF d.category_id IS NOT DISTINCT FROM category THEN RETURN jsonb_build_object('revision',d.revision::text); END IF;
 UPDATE merchants.store_drafts SET category_id=category,revision=revision+1 WHERE store_id=target;
 INSERT INTO merchants.discovery_category_events(category_id,actor,store_id,previous,current_value)
 VALUES(category,subject,target,jsonb_build_object('categoryId',d.category_id),jsonb_build_object('categoryId',category));
 RETURN jsonb_build_object('revision',(d.revision+1)::text);
END;
$$;
-- +goose StatementEnd

REVOKE ALL ON FUNCTION merchants.discovery_category_json(merchants.discovery_categories),merchants.lock_category_operator(uuid),
 merchants.discovery_category_page(uuid,boolean),merchants.manage_discovery_category(uuid,bigint,uuid,bigint,jsonb),
 merchants.save_categorized_draft(uuid,bigint,bigint,text,text,text,bigint,text),
 merchants.review_submission(uuid,bigint,bigint,text,text),merchants.store_category_assignments(uuid,bigint),
 merchants.assign_store_category(uuid,bigint,bigint,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION merchants.discovery_category_page(uuid,boolean),
 merchants.manage_discovery_category(uuid,bigint,uuid,bigint,jsonb),
 merchants.save_categorized_draft(uuid,bigint,bigint,text,text,text,bigint,text),
 merchants.review_submission(uuid,bigint,bigint,text,text),merchants.store_category_assignments(uuid,bigint),
 merchants.assign_store_category(uuid,bigint,bigint,bigint) TO scope_runtime;
-- +goose Down
-- Recover category assignments through a reviewed forward migration.
