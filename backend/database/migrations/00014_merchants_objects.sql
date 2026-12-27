-- +goose Up
SET LOCAL check_function_bodies = off;
-- +goose StatementBegin
CREATE FUNCTION merchants.appearance_access(subject uuid, target bigint, operator_mode boolean) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE person bigint;
BEGIN
 IF operator_mode THEN
  SELECT l.person_id INTO person FROM identity.identity_links l JOIN operators.operators o
   ON o.person_id=l.person_id AND o.state='active'
   JOIN merchants.store_owners s ON s.store_id=target
   WHERE l.provider_subject=subject FOR SHARE OF l,o;
 ELSE
  SELECT m.person_id INTO person FROM merchants.store_owners s
   JOIN merchants.merchants m ON m.id=s.merchant_id AND m.state='active'
   JOIN identity.identity_links l ON l.person_id=m.person_id
   JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=s.store_id AND g.revoked_at IS NULL
   WHERE s.store_id=target AND l.provider_subject=subject FOR SHARE OF m,l,g;
 END IF;
 RETURN person;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION merchants.assign_store_category(subject uuid, target bigint, expected bigint, category bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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

-- +goose StatementBegin
CREATE FUNCTION merchants.branch_pickup_listed(enabled boolean, public_address boolean, area_active boolean) RETURNS boolean
    LANGUAGE sql IMMUTABLE
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT coalesce(enabled AND public_address AND area_active,false);
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION merchants.change_appearance(subject uuid, target bigint, operator_mode boolean, expected bigint, command text, value jsonb, restore bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; a merchants.store_appearance%ROWTYPE; chosen jsonb; next_revision bigint; global_revision bigint;
BEGIN
 actor:=merchants.appearance_access(subject,target,operator_mode);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT coalesce(published_revision,0) INTO global_revision FROM appearance.applications WHERE app='stores' FOR SHARE;
 PERFORM 1 FROM merchants.store_owners WHERE store_id=target FOR UPDATE;
 SELECT * INTO a FROM merchants.store_appearance WHERE store_id=target;
 IF coalesce(a.revision,0)<>expected OR expected=9223372036854775807 THEN RETURN '409'::jsonb; END IF;
 IF expected IS NULL OR expected<0 THEN RETURN '400'::jsonb; END IF;
 next_revision:=expected+1;
 IF command='save' THEN
  IF NOT merchants.valid_appearance(value) OR value IS NULL OR restore IS NOT NULL THEN RETURN '400'::jsonb; END IF;
  chosen:=value;
 ELSIF command='submit' THEN
  IF a.revision IS NULL OR a.state<>'draft' OR value IS NOT NULL OR restore IS NOT NULL THEN RETURN '409'::jsonb; END IF;
  chosen:=a.draft;
 ELSIF command='publish' THEN
  IF NOT operator_mode OR a.revision IS NULL OR a.state<>'submitted' OR value IS NOT NULL OR restore IS NOT NULL THEN RETURN '409'::jsonb; END IF;
  chosen:=a.draft;
 ELSIF command='return' THEN
  IF NOT operator_mode OR a.revision IS NULL OR a.state<>'submitted' OR value IS NOT NULL OR restore IS NOT NULL THEN RETURN '409'::jsonb; END IF;
  chosen:=a.draft;
 ELSIF command='restore' THEN
  IF NOT operator_mode OR value IS NOT NULL OR restore IS NULL THEN RETURN '400'::jsonb; END IF;
  SELECT appearance INTO chosen FROM merchants.store_appearance_publications WHERE store_id=target AND revision=restore;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 ELSE RETURN '400'::jsonb;
 END IF;
 INSERT INTO merchants.store_appearance(store_id,revision,draft,state) VALUES(target,next_revision,chosen,
  CASE command WHEN 'submit' THEN 'submitted' WHEN 'publish' THEN 'published' WHEN 'restore' THEN 'published' ELSE 'draft' END)
 ON CONFLICT(store_id) DO UPDATE SET revision=excluded.revision,draft=excluded.draft,state=excluded.state;
 IF command IN ('publish','restore') THEN
  INSERT INTO merchants.store_appearance_publications(store_id,revision,appearance,actor,global_revision) VALUES(target,next_revision,chosen,actor,global_revision);
  UPDATE merchants.store_appearance SET published_revision=next_revision WHERE store_id=target;
 END IF;
 RETURN merchants.read_appearance(subject,target,operator_mode);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION merchants.change_store_media(subject uuid, target bigint, operator_mode boolean, expected bigint, command text, value jsonb, image bytea, restore bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; m merchants.store_media%ROWTYPE; chosen jsonb; v_kind text; d text; v_alt text; rights text; next_revision bigint;
BEGIN
 IF operator_mode IS NULL THEN RETURN '400'::jsonb; END IF;
 IF (command IN ('upload','remove','submit') AND operator_mode IS DISTINCT FROM FALSE) OR
    (command IN ('publish','return','restore') AND operator_mode IS DISTINCT FROM TRUE) THEN RETURN '404'::jsonb; END IF;
 actor:=merchants.appearance_access(subject,target,operator_mode);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 PERFORM 1 FROM merchants.store_owners WHERE store_id=target FOR UPDATE;
 SELECT * INTO m FROM merchants.store_media WHERE store_id=target;
 IF expected IS NULL OR expected<0 THEN RETURN '400'::jsonb; END IF;
 IF coalesce(m.revision,0)<>expected OR expected=9223372036854775807 THEN RETURN '409'::jsonb; END IF;
 next_revision:=expected+1;
 chosen:=coalesce(m.draft,'{"logo":null,"cover":null}'::jsonb);
 IF command IN ('submit','publish') AND EXISTS(
  SELECT FROM jsonb_each(chosen) e WHERE e.value<>'null'::jsonb AND NOT EXISTS(
   SELECT FROM merchants.store_media_attestations a WHERE a.store_id=target AND a.kind=e.key
    AND a.digest=e.value->>'digest' AND a.rights_reference=e.value->>'rightsReference')) THEN
  RETURN '409'::jsonb;
 END IF;
 IF command='upload' THEN
  v_kind:=value->>'kind'; v_alt:=value->>'alt'; rights:=value->>'rightsReference';
  IF value IS NULL OR jsonb_typeof(value)<>'object' OR (SELECT count(*) FROM jsonb_object_keys(value))<>4
   OR v_kind IS NULL OR v_kind NOT IN ('logo','cover') OR value->'rightsConfirmed' IS DISTINCT FROM 'true'::jsonb
   OR v_alt IS NULL OR char_length(v_alt) NOT BETWEEN 1 AND 120 OR v_alt<>btrim(v_alt) OR v_alt ~ '[[:cntrl:]]'
   OR rights IS NULL OR char_length(rights) NOT BETWEEN 1 AND 240 OR rights<>btrim(rights) OR rights ~ '[[:cntrl:]]'
   OR image IS NULL OR octet_length(image) NOT BETWEEN 16 AND 2097152 OR restore IS NOT NULL
   OR (v_kind='logo' AND (octet_length(image)>1100000 OR substring(image from 1 for 8)<>decode('89504e470d0a1a0a','hex')))
   OR (v_kind='cover' AND substring(image from 1 for 3)<>decode('ffd8ff','hex')) THEN RETURN '400'::jsonb; END IF;
  d:=encode(sha256(image),'hex');
  INSERT INTO merchants.store_media_assets(store_id,kind,digest,image) VALUES(target,v_kind,d,image) ON CONFLICT DO NOTHING;
  INSERT INTO merchants.store_media_attestations(store_id,revision,kind,digest,actor,rights_reference)
   VALUES(target,next_revision,v_kind,d,actor,rights);
  chosen:=jsonb_set(chosen,ARRAY[v_kind],jsonb_build_object('digest',d,'alt',v_alt,'rightsReference',rights));
 ELSIF command='remove' THEN
  v_kind:=value->>'kind';
  IF value IS NULL OR jsonb_typeof(value)<>'object' OR (SELECT count(*) FROM jsonb_object_keys(value))<>1
   OR v_kind IS NULL OR v_kind NOT IN ('logo','cover') OR image IS NOT NULL OR restore IS NOT NULL THEN RETURN '400'::jsonb; END IF;
  chosen:=jsonb_set(chosen,ARRAY[v_kind],'null'::jsonb);
 ELSIF command IN ('submit','publish','return') THEN
  IF value IS NOT NULL OR image IS NOT NULL OR restore IS NOT NULL THEN RETURN '400'::jsonb; END IF;
  IF m.revision IS NULL OR (command='submit' AND m.state<>'draft') OR
   (command IN ('publish','return') AND (operator_mode IS DISTINCT FROM TRUE OR m.state<>'submitted')) THEN RETURN '409'::jsonb; END IF;
 ELSIF command='restore' THEN
  IF operator_mode IS DISTINCT FROM TRUE OR value IS NOT NULL OR image IS NOT NULL OR restore IS NULL THEN RETURN '400'::jsonb; END IF;
  SELECT p.media INTO chosen FROM merchants.store_media_publications p WHERE p.store_id=target AND p.revision=restore;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 ELSE RETURN '400'::jsonb;
 END IF;
 INSERT INTO merchants.store_media(store_id,revision,draft,state) VALUES(target,next_revision,chosen,
  CASE command WHEN 'submit' THEN 'submitted' WHEN 'publish' THEN 'published' WHEN 'restore' THEN 'published' ELSE 'draft' END)
 ON CONFLICT(store_id) DO UPDATE SET revision=excluded.revision,draft=excluded.draft,state=excluded.state;
 IF command IN ('publish','restore') THEN
  INSERT INTO merchants.store_media_publications(store_id,revision,media,actor) VALUES(target,next_revision,chosen,actor);
  UPDATE merchants.store_media SET published_revision=next_revision WHERE store_id=target;
 END IF;
 -- Unsubmitted replacements may be discarded. Attested and published images
 -- retain their attestation. Published images remain available for recovery.
 DELETE FROM merchants.store_media_assets a WHERE a.store_id=target
  AND chosen->a.kind->>'digest' IS DISTINCT FROM a.digest
  AND NOT EXISTS(SELECT FROM merchants.store_media_publications p WHERE p.store_id=target
   AND p.media->a.kind->>'digest'=a.digest);
 RETURN merchants.read_store_media(subject,target,operator_mode);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION merchants.clear_store_discovery_location() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF (NEW.revision,NEW.stage,NEW.city,NEW.address) IS DISTINCT FROM (OLD.revision,OLD.stage,OLD.city,OLD.address) THEN
  UPDATE merchants.store_discovery_locations SET latitude=NULL,longitude=NULL,
   profile_revision=NEW.revision,revision=revision+1
  WHERE store_id=NEW.store_id AND latitude IS NOT NULL;
 END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION merchants.create_draft(subject uuid, request_key uuid, display_name text) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    merchant bigint;
    person bigint;
    result bigint;
BEGIN
    SELECT m.id, m.person_id INTO merchant, person
    FROM identity.identity_links AS l
    JOIN merchants.merchants AS m ON m.person_id = l.person_id
    WHERE l.provider_subject = subject AND m.state = 'active'
    FOR UPDATE OF m FOR SHARE OF l;
    IF NOT FOUND THEN RETURN 0; END IF;

    SELECT d.store_id INTO result FROM merchants.store_drafts AS d
    JOIN merchants.store_owners AS o ON o.store_id = d.store_id
    JOIN identity.store_access_grants AS g ON g.store_id = d.store_id
    WHERE d.request_id = request_key AND o.merchant_id = merchant
      AND g.person_id = person AND g.revoked_at IS NULL AND d.original_name = display_name
    FOR SHARE OF o, g;
    IF FOUND THEN RETURN result; END IF;
    IF EXISTS (SELECT FROM merchants.store_drafts WHERE request_id = request_key) THEN
        RETURN -1;
    END IF;

    -- Existing imported IDs can be sparse, including the maximum safe ID.
    LOOP
        INSERT INTO merchants.stores (id, name)
        VALUES (nextval('merchants.store_ids'), display_name)
        ON CONFLICT (id) DO NOTHING RETURNING id INTO result;
        EXIT WHEN FOUND;
    END LOOP;
    INSERT INTO merchants.store_owners VALUES (result, merchant);
    INSERT INTO merchants.store_drafts VALUES (result, request_key, display_name);
    INSERT INTO identity.store_access_grants (store_id, person_id) VALUES (result, person);
    RETURN result;
EXCEPTION WHEN unique_violation THEN
    -- Concurrent use by a different Merchant rolls back all effects.
    RETURN -1;
END;
$$;
-- +goose StatementEnd

CREATE TABLE merchants.discovery_categories (
    id bigint NOT NULL,
    name_ar text NOT NULL,
    destination text NOT NULL,
    icon text NOT NULL,
    sort_order integer NOT NULL,
    active boolean DEFAULT true NOT NULL,
    revision bigint DEFAULT 1 NOT NULL,
    CONSTRAINT discovery_categories_destination_check CHECK ((destination = ANY (ARRAY['stores'::text, 'parcels'::text, 'rides'::text, 'shopping'::text]))),
    CONSTRAINT discovery_categories_icon_check CHECK (((icon = ANY (ARRAY['grid'::text, 'shopping-bag'::text, 'shopping-cart'::text, 'coffee'::text, 'heart'::text, 'smartphone'::text, 'home'::text, 'droplet'::text, 'book'::text, 'package'::text, 'briefcase'::text, 'gift'::text, 'truck'::text, 'map'::text, 'plus-circle'::text, 'sun'::text, 'monitor'::text, 'shirt'::text, 'star'::text, 'tool'::text, 'layers'::text, 'music'::text, 'camera'::text, 'tag'::text, 'restaurant'::text, 'produce'::text, 'meat'::text, 'pharmacy'::text, 'bakery'::text, 'perfume'::text, 'clothing'::text, 'electronics'::text, 'groceries'::text, 'stationery'::text, 'household'::text, 'parcel'::text, 'ride'::text, 'cleaning'::text, 'accessories'::text, 'honey'::text])) OR (icon ~ '^image:[0-9a-f]{64}$'::text))),
    CONSTRAINT discovery_categories_name_ar_check CHECK (((char_length(name_ar) >= 1) AND (char_length(name_ar) <= 80) AND (name_ar = btrim(name_ar)))),
    CONSTRAINT discovery_categories_revision_check CHECK ((revision > 0)),
    CONSTRAINT discovery_categories_sort_order_check CHECK (((sort_order >= 0) AND (sort_order <= 10000)))
);

-- +goose StatementBegin
CREATE FUNCTION merchants.discovery_category_json(c merchants.discovery_categories) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('id',c.id,'nameAr',c.name_ar,'destination',c.destination,'icon',c.icon,'sortOrder',c.sort_order,
  'active',c.active,'revision',c.revision::text);
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION merchants.discovery_category_page(subject uuid, include_inactive boolean) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF include_inactive AND NOT EXISTS(SELECT FROM operators.operators o JOIN identity.identity_links l
  ON l.person_id=o.person_id WHERE l.provider_subject=subject AND o.state='active') THEN RETURN NULL; END IF;
 RETURN coalesce((SELECT jsonb_agg(merchants.discovery_category_json(c) ORDER BY c.sort_order,c.id)
  FROM merchants.discovery_categories c WHERE include_inactive OR c.active),'[]'::jsonb);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION merchants.ensure_store_availability() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    INSERT INTO merchants.store_availability (store_id)
    VALUES (NEW.id)
    ON CONFLICT (store_id) DO NOTHING;
    RETURN NEW;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION merchants.list_store_branches(subject uuid, target bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT (SELECT coalesce(jsonb_agg(b.detail ORDER BY b.detail->>'name',b.id),'[]'::jsonb)
            FROM merchants.branch_directory b WHERE b.store_id=o.store_id)
    FROM merchants.store_owners o
    JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
    JOIN identity.identity_links l ON l.person_id=m.person_id
    JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
    WHERE o.store_id=target AND l.provider_subject=subject;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION merchants.lock_category_operator(subject uuid) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 PERFORM 1 FROM operators.operators o JOIN identity.identity_links l ON l.person_id=o.person_id
 WHERE l.provider_subject=subject AND o.state='active' FOR SHARE OF o,l;
 RETURN FOUND;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION merchants.manage_discovery_category(subject uuid, target bigint, request_key uuid, expected bigint, payload jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE c merchants.discovery_categories%ROWTYPE; prior merchants.discovery_category_creations%ROWTYPE;
 ar text; icon_value text; destination_value text; position_value integer; enabled boolean; previous jsonb;
BEGIN
 IF NOT merchants.lock_category_operator(subject) THEN RETURN NULL; END IF;
 IF payload IS NULL OR jsonb_typeof(payload)<>'object' OR NOT payload ?& ARRAY['nameAr','destination','icon','sortOrder','active']
 OR payload-ARRAY['nameAr','destination','icon','sortOrder','active']<>'{}'::jsonb
 OR jsonb_typeof(payload->'nameAr')<>'string' OR jsonb_typeof(payload->'icon')<>'string'
 OR jsonb_typeof(payload->'destination')<>'string' OR payload->>'destination' NOT IN ('stores','parcels','rides','shopping')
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
  IF (SELECT count(*) FROM merchants.discovery_categories)>=101 THEN RETURN '409'::jsonb; END IF;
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
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION merchants.next_store_opening(target bigint, instant timestamp with time zone) RETURNS timestamp with time zone
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE schedule jsonb; candidate timestamptz;
BEGIN
 SELECT a.weekly_hours INTO schedule
 FROM merchants.store_availability a JOIN merchants.direct_stores s ON s.id=a.store_id
 WHERE a.store_id=target AND a.accepting_orders AND a.schedule_enabled;
 IF NOT FOUND OR instant IS NULL OR merchants.store_schedule_open(target,instant) THEN RETURN NULL; END IF;
 IF NOT EXISTS(SELECT FROM jsonb_array_elements(schedule) d WHERE jsonb_array_length(d)>0) THEN RETURN NULL; END IF;
 -- At most 366 saved closure dates plus one weekly cycle. Midnight also
 -- covers an overnight period that resumes after a closure.
 FOR candidate IN
  WITH days AS (
   SELECT (instant AT TIME ZONE 'Asia/Aden')::date+n AS day FROM generate_series(0,373) n
  ), boundaries AS (
   SELECT day::timestamp AS local_time FROM days
   UNION ALL
   SELECT day::timestamp+(p->>'opensAt')::time FROM days
   CROSS JOIN LATERAL jsonb_array_elements(schedule->extract(dow FROM day)::integer) p
  )
  SELECT DISTINCT local_time AT TIME ZONE 'Asia/Aden' FROM boundaries
  WHERE local_time > instant AT TIME ZONE 'Asia/Aden'
  ORDER BY 1
 LOOP
  IF merchants.store_schedule_open(target,candidate) THEN RETURN candidate; END IF;
 END LOOP;
 RETURN NULL;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION merchants.order_discovery_categories(subject uuid, ordered jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE entry jsonb; c merchants.discovery_categories%ROWTYPE; result jsonb;
 position_value integer; category bigint; expected bigint; seen bigint[]:='{}'; n integer:=0;
BEGIN
 IF NOT merchants.lock_category_operator(subject) THEN RETURN NULL; END IF;
 IF ordered IS NULL OR jsonb_typeof(ordered)<>'array' OR jsonb_array_length(ordered)>101
 THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('merchants.store-categories',0));
 IF jsonb_array_length(ordered)<>(SELECT count(*) FROM merchants.discovery_categories) THEN RETURN '409'::jsonb; END IF;
 FOR entry IN SELECT value FROM jsonb_array_elements(ordered) LOOP
  IF jsonb_typeof(entry)<>'object' OR NOT entry ?& ARRAY['id','revision']
   OR entry-ARRAY['id','revision']<>'{}'::jsonb
   OR jsonb_typeof(entry->'id')<>'number' OR (entry->>'id') !~ '^[1-9][0-9]{0,15}$'
   OR jsonb_typeof(entry->'revision')<>'string' OR (entry->>'revision') !~ '^[1-9][0-9]{0,17}$'
  THEN RETURN '400'::jsonb; END IF;
  category:=(entry->>'id')::bigint; expected:=(entry->>'revision')::bigint;
  IF category>9007199254740991 OR category=ANY(seen) THEN RETURN '400'::jsonb; END IF;
  seen:=array_append(seen,category);
  IF NOT EXISTS(SELECT FROM merchants.discovery_categories WHERE id=category AND revision=expected)
  THEN RETURN '409'::jsonb; END IF;
 END LOOP;
 FOR entry IN SELECT value FROM jsonb_array_elements(ordered) WITH ORDINALITY AS e(value,ord) ORDER BY ord LOOP
  n:=n+1; position_value:=(n-1)*100; category:=(entry->>'id')::bigint;
  SELECT * INTO STRICT c FROM merchants.discovery_categories WHERE id=category;
  IF c.sort_order<>position_value THEN
   result:=merchants.manage_discovery_category(subject,c.id,NULL,c.revision,
    jsonb_build_object('nameAr',c.name_ar,'destination',c.destination,'icon',c.icon,
     'sortOrder',position_value,'active',c.active));
   IF jsonb_typeof(result) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Category ordering failed'; END IF;
  END IF;
 END LOOP;
 RETURN merchants.discovery_category_page(subject,true);
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION merchants.preview_branch_pickup(subject uuid, target bigint, branch uuid, area bigint, enabled boolean, public_address boolean) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE pickup boolean; published boolean; active boolean; listed boolean; revision bigint;
BEGIN
 SELECT pickup_enabled INTO pickup FROM merchants.owner_availability
 WHERE provider_subject=subject AND store_id=target;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF branch IS NULL OR branch='00000000-0000-0000-0000-000000000000'::uuid
  OR area IS NULL OR area<1 OR area>9007199254740991 OR enabled IS NULL OR public_address IS NULL
 THEN RETURN '400'::jsonb; END IF;
 SELECT EXISTS(SELECT FROM merchants.direct_stores WHERE id=target) INTO published;
 SELECT EXISTS(SELECT FROM geography.active_service_areas WHERE service_area_id=area) INTO active;
 SELECT b.revision INTO revision FROM merchants.store_branches b WHERE b.store_id=target AND b.id=branch;
 SELECT EXISTS(SELECT FROM merchants.available_pickup_branches b
  WHERE b.store_id=target AND b.id=branch AND published AND pickup) INTO listed;
 RETURN jsonb_build_object('storePublished',published,'pickupEnabled',pickup,'areaActive',active,
  'savedListed',listed,'proposedListed',published AND pickup AND merchants.branch_pickup_listed(enabled,public_address,active),
  'revision',coalesce(revision,0)::text);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION merchants.preview_store_area(subject uuid, target bigint, area bigint, proposed bigint[]) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE saved_revision bigint; active boolean; covered boolean; valid boolean;
BEGIN
 SELECT revision INTO saved_revision FROM merchants.owner_availability
 WHERE provider_subject=subject AND store_id=target;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF area IS NULL OR area<1 OR area>9007199254740991 OR NOT merchants.valid_service_area_ids(proposed)
 THEN RETURN '400'::jsonb; END IF;
 SELECT EXISTS(SELECT FROM geography.active_service_areas WHERE service_area_id=area) INTO active;
 SELECT EXISTS(SELECT FROM merchants.store_service_areas s
  JOIN geography.active_service_areas a ON a.service_area_id=s.service_area_id
  WHERE s.store_id=target AND s.service_area_id=area) INTO covered;
 SELECT count(*)=cardinality(proposed) INTO valid
 FROM geography.active_service_areas WHERE service_area_id=ANY(proposed);
 RETURN jsonb_build_object('areaActive',active,'savedCovered',covered,
  'proposedCovered',active AND area=ANY(proposed),'proposalValid',valid,'revision',saved_revision::text);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION merchants.preview_store_schedule(subject uuid, target bigint, enabled boolean, hours jsonb, closures jsonb, instant timestamp with time zone) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE saved merchants.owner_availability%ROWTYPE;
BEGIN
 SELECT * INTO saved FROM merchants.owner_availability WHERE provider_subject=subject AND store_id=target;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF enabled IS NULL OR instant IS NULL OR NOT merchants.valid_weekly_hours(hours)
  OR NOT merchants.valid_schedule_closure_dates(closures) THEN RETURN '400'::jsonb; END IF;
 RETURN jsonb_build_object(
  'savedOpen',merchants.schedule_open_at(saved.schedule_enabled,saved.weekly_hours,
    ARRAY(SELECT x::date FROM jsonb_array_elements_text(saved.closed_dates) x),instant),
  'proposedOpen',merchants.schedule_open_at(enabled,hours,
    ARRAY(SELECT x::date FROM jsonb_array_elements_text(closures) x),instant),
  'revision',saved.revision::text);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION merchants.public_appearance(target bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT coalesce((SELECT p.appearance FROM merchants.store_appearance a
  JOIN merchants.store_appearance_publications p ON p.store_id=a.store_id AND p.revision=a.published_revision
  WHERE a.store_id=target AND p.global_revision=(SELECT coalesce(published_revision,0) FROM appearance.applications WHERE app='stores')),appearance.public_value('stores'))
 WHERE EXISTS(SELECT FROM merchants.direct_stores WHERE id=target);
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION merchants.public_pickup_locations(target bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT coalesce(jsonb_agg(p.location ORDER BY p.location->>'name',p.id),'[]'::jsonb)
 FROM merchants.available_pickup_branches p
 JOIN merchants.direct_stores s ON s.id=p.store_id AND s.pickup_enabled
 WHERE p.store_id=target;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION merchants.public_store_media(targets bigint[]) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT coalesce(jsonb_agg(jsonb_build_object('storeId',m.store_id,
  'logo',CASE WHEN p.media->'logo'='null'::jsonb THEN NULL ELSE (p.media->'logo')-'rightsReference' END,
  'cover',CASE WHEN p.media->'cover'='null'::jsonb THEN NULL ELSE (p.media->'cover')-'rightsReference' END) ORDER BY m.store_id),'[]'::jsonb)
 FROM merchants.store_media m JOIN merchants.store_media_publications p
  ON p.store_id=m.store_id AND p.revision=m.published_revision
 JOIN merchants.direct_stores s ON s.id=m.store_id
 WHERE m.store_id=ANY(targets) AND cardinality(targets) BETWEEN 1 AND 50
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION merchants.public_store_media_image(target bigint, kind text, digest text) RETURNS bytea
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
 SELECT a.image FROM merchants.store_media_assets a
 JOIN merchants.store_media m ON m.store_id=a.store_id
 JOIN merchants.store_media_publications p ON p.store_id=m.store_id AND p.revision=m.published_revision
 JOIN merchants.direct_stores s ON s.id=m.store_id
 WHERE a.store_id=$1 AND a.kind=$2 AND a.digest=$3 AND p.media->$2->>'digest'=$3
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION merchants.read_appearance(subject uuid, target bigint, operator_mode boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result jsonb;
BEGIN
 IF merchants.appearance_access(subject,target,operator_mode) IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT jsonb_build_object('revision',coalesce(a.revision,0)::text,'state',coalesce(a.state,'draft'),
  'draft',coalesce(a.draft,appearance.public_value('stores')),
  'publishedRevision',CASE WHEN EXISTS(SELECT FROM merchants.store_appearance_publications p WHERE p.store_id=target AND p.revision=a.published_revision AND p.global_revision=(SELECT coalesce(published_revision,0) FROM appearance.applications WHERE app='stores')) THEN a.published_revision::text ELSE NULL END,'history',coalesce((
   SELECT jsonb_agg(p.revision::text ORDER BY p.revision DESC) FROM merchants.store_appearance_publications p
   WHERE p.store_id=target),'[]'::jsonb)) INTO result
 FROM (SELECT 1) seed LEFT JOIN merchants.store_appearance a ON a.store_id=target;
 RETURN result;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION merchants.read_store_media(subject uuid, target bigint, operator_mode boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result jsonb;
BEGIN
 IF operator_mode IS NULL THEN RETURN '400'::jsonb; END IF;
 IF merchants.appearance_access(subject,target,operator_mode) IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT jsonb_build_object('revision',coalesce(m.revision,0)::text,'state',coalesce(m.state,'draft'),
  'draft',merchants.store_media_preview(target,coalesce(m.draft,'{"logo":null,"cover":null}'::jsonb)),
  'publishedRevision',m.published_revision::text,'history',coalesce((
   SELECT jsonb_agg(p.revision::text ORDER BY p.revision DESC) FROM (
    SELECT revision FROM merchants.store_media_publications WHERE store_id=target ORDER BY revision DESC LIMIT 50
   ) p),'[]'::jsonb)) INTO result
 FROM (SELECT 1) seed LEFT JOIN merchants.store_media m ON m.store_id=target;
 RETURN result;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION merchants.review_submission(operator_subject uuid, target bigint, expected bigint, decision text, note text) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
CREATE FUNCTION merchants.save_categorized_draft(subject uuid, target bigint, expected bigint, display_name text, new_city text, new_address text, category bigint, new_stage text) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
CREATE FUNCTION merchants.save_pickup_branch(subject uuid, target bigint, branch uuid, expected bigint, branch_name text, street text, area bigint, requested_enabled boolean, publish_pickup boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE prior merchants.store_branches%ROWTYPE; effective_public boolean;
BEGIN
    IF branch IS NULL OR branch='00000000-0000-0000-0000-000000000000'::uuid OR expected IS NULL OR expected<0 OR
       branch_name IS NULL OR char_length(branch_name) NOT BETWEEN 1 AND 100 OR branch_name<>btrim(branch_name) OR branch_name ~ '[[:cntrl:]]' OR
       street IS NULL OR char_length(street) NOT BETWEEN 1 AND 240 OR street<>btrim(street) OR street ~ '[[:cntrl:]]' OR
       area IS NULL OR requested_enabled IS NULL THEN
        RETURN '400'::jsonb;
    END IF;

    -- Serialize writers for the bounded directory and retain current owner,
    -- grant and merchant admission until the change commits.
    PERFORM 1 FROM merchants.store_owners o
    JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
    JOIN identity.identity_links l ON l.person_id=m.person_id
    JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
    WHERE o.store_id=target AND l.provider_subject=subject
    FOR UPDATE OF o FOR SHARE OF m,l,g;
    IF NOT FOUND THEN RETURN '404'::jsonb; END IF;

    SELECT * INTO prior FROM merchants.store_branches WHERE store_id=target AND id=branch;
    effective_public := coalesce(publish_pickup, prior.pickup_public, false);
    IF FOUND THEN
        IF prior.pickup_public=effective_public AND prior.name=branch_name AND prior.address=street AND prior.service_area_id=area AND prior.enabled=requested_enabled
           AND (prior.revision=expected OR prior.revision-1=expected) THEN
            RETURN (SELECT detail FROM merchants.branch_directory WHERE store_id=target AND id=branch);
        END IF;
        IF prior.revision<>expected OR prior.revision=9223372036854775807 THEN RETURN '409'::jsonb; END IF;
    ELSIF expected<>0 THEN
        RETURN '404'::jsonb;
    ELSIF (SELECT count(*) FROM merchants.store_branches WHERE store_id=target)>=30 THEN
        RETURN '409'::jsonb;
    END IF;

    -- Moving to a new area or switching the branch on requires a currently
    -- active geography. Deactivation and preservation of the saved address
    -- remain possible after an Operator retires its geography.
    IF prior.id IS NOT NULL AND (prior.service_area_id<>area OR prior.address<>street)
       AND EXISTS (SELECT FROM inventory.stock s WHERE s.branch_store_id=target AND s.branch_id=branch
          AND (s.available_qty>0 OR EXISTS (SELECT FROM inventory.reservations r WHERE r.stock_id=s.id AND r.state='held')))
    THEN RETURN '409'::jsonb; END IF;

    IF prior.id IS NULL OR prior.service_area_id<>area OR (requested_enabled AND NOT prior.enabled) OR (effective_public AND NOT prior.pickup_public) THEN
        PERFORM 1 FROM geography.service_areas sa JOIN geography.cities c ON c.id=sa.city_id
        WHERE sa.id=area AND sa.active AND c.active FOR SHARE OF sa,c;
        IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
    END IF;

    IF EXISTS (SELECT FROM merchants.store_branches b
        WHERE b.store_id=target AND b.id<>branch AND b.service_area_id=area AND lower(b.address)=lower(street)) THEN
        RETURN '409'::jsonb;
    END IF;
    INSERT INTO merchants.store_branches (store_id,id,name,address,service_area_id,enabled,pickup_public)
    VALUES (target,branch,branch_name,street,area,requested_enabled,effective_public)
    ON CONFLICT (store_id,id) DO UPDATE SET name=excluded.name,address=excluded.address,
        service_area_id=excluded.service_area_id,enabled=excluded.enabled,pickup_public=excluded.pickup_public,
        revision=store_branches.revision+1;
    RETURN (SELECT detail FROM merchants.branch_directory WHERE store_id=target AND id=branch);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION merchants.save_store_branch(subject uuid, target bigint, branch uuid, expected bigint, branch_name text, street text, area bigint, requested_enabled boolean) RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT merchants.save_pickup_branch(subject,target,branch,expected,branch_name,street,area,requested_enabled,NULL);
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION merchants.schedule_open_at(schedule_enabled boolean, schedule jsonb, closed_dates date[], instant timestamp with time zone) RETURNS boolean
    LANGUAGE plpgsql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    local_clock timestamp without time zone;
    weekday integer;
    prior_weekday integer;
    minute_of_day integer;
    period_json jsonb;
    opens integer;
    closes integer;
BEGIN
    IF instant IS NULL OR schedule_enabled IS NULL OR schedule IS NULL OR closed_dates IS NULL THEN RETURN false; END IF;
    IF NOT schedule_enabled THEN RETURN true; END IF;
    local_clock := instant AT TIME ZONE 'Asia/Aden';
    IF local_clock::date = ANY(closed_dates) THEN RETURN false; END IF;
    weekday := extract(dow FROM local_clock)::integer;
    prior_weekday := (weekday + 6) % 7;
    minute_of_day := extract(hour FROM local_clock)::integer * 60 + extract(minute FROM local_clock)::integer;

    FOR period_json IN SELECT value FROM jsonb_array_elements(schedule -> weekday)
    LOOP
        opens := split_part(period_json ->> 'opensAt', ':', 1)::integer * 60 + split_part(period_json ->> 'opensAt', ':', 2)::integer;
        closes := CASE WHEN period_json ->> 'closesAt' = '24:00' THEN 1440 ELSE
            split_part(period_json ->> 'closesAt', ':', 1)::integer * 60 + split_part(period_json ->> 'closesAt', ':', 2)::integer END;
        IF (opens < closes AND minute_of_day >= opens AND minute_of_day < closes) OR
           (opens > closes AND minute_of_day >= opens) THEN RETURN true; END IF;
    END LOOP;
    FOR period_json IN SELECT value FROM jsonb_array_elements(schedule -> prior_weekday)
    LOOP
        opens := split_part(period_json ->> 'opensAt', ':', 1)::integer * 60 + split_part(period_json ->> 'opensAt', ':', 2)::integer;
        closes := CASE WHEN period_json ->> 'closesAt' = '24:00' THEN 1440 ELSE
            split_part(period_json ->> 'closesAt', ':', 1)::integer * 60 + split_part(period_json ->> 'closesAt', ':', 2)::integer END;
        IF opens > closes AND minute_of_day < closes THEN RETURN true; END IF;
    END LOOP;
    RETURN false;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION merchants.set_marketplace_consent(subject uuid, target bigint, expected bigint, allowed boolean) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE current_revision bigint; current_consent boolean;
BEGIN
 IF expected IS NULL OR expected<1 OR allowed IS NULL THEN RETURN -1; END IF;
 PERFORM 1 FROM merchants.store_owners o
 JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 JOIN identity.identity_links l ON l.person_id=m.person_id
 JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
 WHERE o.store_id=target AND l.provider_subject=subject
 FOR UPDATE OF o FOR SHARE OF m,l,g;
 IF NOT FOUND THEN RETURN 0; END IF;
 SELECT consent_revision,marketplace_consent INTO current_revision,current_consent
 FROM merchants.store_drafts WHERE store_id=target FOR UPDATE;
 IF NOT FOUND THEN RETURN 0; END IF;
 IF current_revision<>expected THEN
  IF current_revision-1=expected AND current_consent IS NOT DISTINCT FROM allowed THEN RETURN current_revision; END IF;
  RETURN -1;
 END IF;
 IF current_consent IS NOT DISTINCT FROM allowed THEN RETURN current_revision; END IF;
 IF current_revision=9223372036854775807 THEN RETURN -1; END IF;
 UPDATE merchants.store_drafts SET marketplace_consent=allowed,consent_revision=consent_revision+1 WHERE store_id=target;
 RETURN current_revision+1;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION merchants.set_store_availability(subject uuid, target bigint, expected bigint, accepting boolean, reason text, pickup boolean, delivery boolean, next_schedule_enabled boolean DEFAULT NULL::boolean, next_weekly_hours jsonb DEFAULT NULL::jsonb, next_closed_dates jsonb DEFAULT NULL::jsonb, next_service_area_ids bigint[] DEFAULT NULL::bigint[], next_store_delivery_enabled boolean DEFAULT NULL::boolean, next_platform_delivery_enabled boolean DEFAULT NULL::boolean) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    current_row merchants.store_availability%ROWTYPE;
    matched_areas integer;
    effective_store_delivery boolean;
    effective_platform_delivery boolean;
BEGIN
    IF expected IS NULL OR expected < 1 OR accepting IS NULL OR reason IS NULL OR
       ((next_schedule_enabled IS NULL) <> (next_weekly_hours IS NULL)) OR
       (next_weekly_hours IS NOT NULL AND NOT merchants.valid_weekly_hours(next_weekly_hours)) OR
       (next_closed_dates IS NOT NULL AND NOT merchants.valid_schedule_closure_dates(next_closed_dates)) OR
       (next_service_area_ids IS NOT NULL AND NOT merchants.valid_service_area_ids(next_service_area_ids)) OR
       pickup IS NULL OR delivery IS NULL OR (NOT pickup AND NOT delivery) OR
       char_length(reason) > 200 OR btrim(reason) <> reason OR (accepting AND reason <> '') THEN
        RETURN -3;
    END IF;

    PERFORM 1
    FROM identity.identity_links l
    JOIN merchants.merchants m ON m.person_id = l.person_id
    WHERE l.provider_subject = subject AND m.state = 'active'
    FOR SHARE OF m, l;
    IF NOT FOUND THEN RETURN -2; END IF;

    SELECT a.* INTO current_row
    FROM merchants.store_availability a
    JOIN merchants.store_owners o ON o.store_id = a.store_id
    JOIN merchants.merchants m ON m.id = o.merchant_id AND m.state = 'active'
    JOIN identity.identity_links l ON l.person_id = m.person_id
    JOIN identity.store_access_grants g ON g.store_id = a.store_id AND g.person_id = m.person_id AND g.revoked_at IS NULL
    WHERE l.provider_subject = subject AND a.store_id = target
    FOR UPDATE OF a FOR SHARE OF o, m, l, g;
    IF NOT FOUND THEN RETURN 0; END IF;

    IF current_row.revision <> expected THEN RETURN -1; END IF;

    effective_store_delivery := COALESCE(next_store_delivery_enabled, current_row.store_delivery_enabled);
    effective_platform_delivery := COALESCE(next_platform_delivery_enabled, current_row.platform_delivery_enabled);
    IF delivery AND NOT effective_store_delivery AND NOT effective_platform_delivery THEN
        RETURN -3;
    END IF;

    IF next_service_area_ids IS NOT NULL THEN
        IF cardinality(next_service_area_ids) > 0 THEN
            PERFORM sa.id
            FROM geography.service_areas sa
            JOIN geography.cities c ON c.id = sa.city_id AND c.active
            WHERE sa.id = ANY(next_service_area_ids) AND sa.active
            ORDER BY sa.id
            FOR SHARE OF sa, c;
            GET DIAGNOSTICS matched_areas = ROW_COUNT;
            IF matched_areas <> cardinality(next_service_area_ids) THEN
                RETURN -4;
            END IF;
        END IF;
        DELETE FROM merchants.store_service_areas WHERE store_id = target;
        INSERT INTO merchants.store_service_areas (store_id, service_area_id)
        SELECT target, area_id FROM unnest(next_service_area_ids) AS area_id
        ORDER BY area_id;
    END IF;

    UPDATE merchants.store_availability
    SET accepting_orders = accepting,
        pause_reason = reason,
        pickup_enabled = pickup,
        delivery_enabled = delivery,
        schedule_enabled = COALESCE(next_schedule_enabled, current_row.schedule_enabled),
        weekly_hours = COALESCE(next_weekly_hours, current_row.weekly_hours),
        store_delivery_enabled = effective_store_delivery,
        platform_delivery_enabled = effective_platform_delivery,
        revision = current_row.revision + 1,
        updated_at = now()
    WHERE store_id = target;

    IF next_closed_dates IS NOT NULL THEN
        DELETE FROM merchants.store_schedule_closures WHERE store_id = target;
        INSERT INTO merchants.store_schedule_closures(store_id, local_date)
        SELECT target, value::date FROM jsonb_array_elements_text(next_closed_dates) AS dates(value)
        ORDER BY value::date;
    END IF;

    RETURN current_row.revision + 1;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION merchants.set_store_availability_with_city(subject uuid, target bigint, expected bigint, accepting boolean, reason text, pickup boolean, delivery boolean, schedule_enabled boolean, weekly_hours jsonb, closed_dates jsonb, service_area_ids bigint[], store_delivery_enabled boolean, platform_delivery_enabled boolean, city bigint, policy text) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result bigint;
BEGIN
    IF policy IS NOT NULL AND policy NOT IN ('delivery_only','all_orders') THEN RETURN -3; END IF;
    IF city IS NOT NULL THEN
        PERFORM 1 FROM geography.cities WHERE id=city AND active FOR SHARE;
        IF NOT FOUND THEN RETURN -3; END IF;
    END IF;
    result:=merchants.set_store_availability(subject,target,expected,accepting,reason,pickup,delivery,
        schedule_enabled,weekly_hours,closed_dates,service_area_ids,store_delivery_enabled,platform_delivery_enabled);
    IF result>0 THEN
        UPDATE merchants.store_availability
        SET platform_city_id=coalesce(city,platform_city_id),
            outside_platform_hours_policy=coalesce(policy,outside_platform_hours_policy)
        WHERE store_id=target;
    END IF;
    RETURN result;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION merchants.set_store_discovery_location(subject uuid, target bigint, expected bigint, profile bigint, lat double precision, lon double precision) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE current_profile bigint; prior merchants.store_discovery_locations%ROWTYPE; current_revision bigint;
BEGIN
 IF expected IS NULL OR expected<0 OR profile IS NULL OR profile<1 OR
  NOT ((lat IS NULL AND lon IS NULL) OR
    (lat IS NOT NULL AND lon IS NOT NULL AND lat BETWEEN -90 AND 90 AND lon BETWEEN -180 AND 180))
 THEN RETURN -3; END IF;
 PERFORM 1 FROM merchants.store_owners o
 JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 JOIN identity.identity_links l ON l.person_id=m.person_id
 JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
 WHERE o.store_id=target AND l.provider_subject=subject
 FOR UPDATE OF o FOR SHARE OF m,l,g;
 IF NOT FOUND THEN RETURN -2; END IF;
 SELECT revision INTO current_profile FROM merchants.store_drafts
 WHERE store_id=target AND stage='published' FOR SHARE;
 IF NOT FOUND THEN RETURN -2; END IF;
 IF current_profile<>profile THEN RETURN -1; END IF;
 SELECT * INTO prior FROM merchants.store_discovery_locations WHERE store_id=target FOR UPDATE;
 current_revision:=coalesce(prior.revision,0);
 IF current_revision<>expected THEN
  IF current_revision-1=expected AND prior.profile_revision=profile AND
   (prior.latitude,prior.longitude) IS NOT DISTINCT FROM (lat,lon) THEN RETURN current_revision; END IF;
  RETURN -1;
 END IF;
 IF (prior.latitude,prior.longitude) IS NOT DISTINCT FROM (lat,lon) AND
  (lat IS NULL OR prior.profile_revision=profile) THEN RETURN current_revision; END IF;
 IF current_revision=9223372036854775807 THEN RETURN -1; END IF;
 INSERT INTO merchants.store_discovery_locations(store_id,profile_revision,revision,latitude,longitude)
 VALUES(target,profile,current_revision+1,lat,lon)
 ON CONFLICT(store_id) DO UPDATE SET profile_revision=excluded.profile_revision,revision=excluded.revision,
  latitude=excluded.latitude,longitude=excluded.longitude;
 RETURN current_revision+1;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION merchants.set_store_search_indexing(subject uuid, target bigint, expected bigint, enabled boolean) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE current_revision bigint; current_enabled boolean;
BEGIN
 IF expected IS NULL OR expected<1 OR enabled IS NULL THEN RETURN -1; END IF;
 PERFORM 1 FROM merchants.store_owners o
 JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 JOIN identity.identity_links l ON l.person_id=m.person_id
 JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
 WHERE o.store_id=target AND l.provider_subject=subject
 FOR UPDATE OF o FOR SHARE OF m,l,g;
 IF NOT FOUND THEN RETURN 0; END IF;
 SELECT search_indexing_revision,search_indexing_enabled INTO current_revision,current_enabled
 FROM merchants.store_drafts WHERE store_id=target FOR UPDATE;
 IF NOT FOUND THEN RETURN 0; END IF;
 IF current_revision<>expected THEN
  IF current_revision-1=expected AND current_enabled=enabled THEN RETURN current_revision; END IF;
  RETURN -1;
 END IF;
 IF current_enabled=enabled THEN RETURN current_revision; END IF;
 IF current_revision=9223372036854775807 THEN RETURN -1; END IF;
 UPDATE merchants.store_drafts SET search_indexing_enabled=enabled,search_indexing_revision=current_revision+1
 WHERE store_id=target;
 RETURN current_revision+1;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION merchants.store_category_assignments(subject uuid, after_id bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
CREATE FUNCTION merchants.store_media_preview(target bigint, value jsonb) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_object_agg(k, CASE WHEN value->k IS NULL OR value->k='null'::jsonb THEN 'null'::jsonb
  ELSE (value->k)||jsonb_build_object('preview',replace(encode(a.image,'base64'),E'\n','')) END)
 FROM unnest(ARRAY['logo','cover']) k
 LEFT JOIN merchants.store_media_assets a ON a.store_id=target AND a.kind=k AND a.digest=value->k->>'digest'
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION merchants.store_media_revision(subject uuid, target bigint, revision bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result jsonb;
BEGIN
 IF merchants.appearance_access(subject,target,true) IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT jsonb_build_object('revision',p.revision::text,'draft',merchants.store_media_preview(target,p.media))
 INTO result FROM merchants.store_media_publications p WHERE p.store_id=target AND p.revision=store_media_revision.revision;
 RETURN coalesce(result,'404'::jsonb);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION merchants.store_schedule_open(target bigint, instant timestamp with time zone) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT coalesce((
  SELECT merchants.schedule_open_at(a.schedule_enabled,a.weekly_hours,
   ARRAY(SELECT c.local_date FROM merchants.store_schedule_closures c WHERE c.store_id=target),instant)
  FROM merchants.store_availability a
  JOIN merchants.store_drafts d ON d.store_id=a.store_id AND d.stage='published'
  WHERE a.store_id=target
 ),false);
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION merchants.valid_appearance(value jsonb) RETURNS boolean
    LANGUAGE plpgsql IMMUTABLE
    SET search_path TO 'pg_catalog'
    AS $_$
BEGIN
 IF value IS NULL OR jsonb_typeof(value) IS DISTINCT FROM 'object' THEN RETURN false; END IF;
 IF (value - 'sections' - 'template' - 'accent') <> '{}'::jsonb
    OR jsonb_typeof(value->'template') IS DISTINCT FROM 'string'
    OR jsonb_typeof(value->'accent') IS DISTINCT FROM 'string'
    OR value->>'template' NOT IN ('classic','featured')
    OR value->>'accent' !~ '^#[0-9A-F]{6}$' THEN RETURN false; END IF;
 IF value ? 'sections' AND value->'sections' NOT IN
    ('["campaigns","bundles"]'::jsonb,'["bundles","campaigns"]'::jsonb) THEN RETURN false; END IF;
 RETURN true;
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION merchants.valid_schedule_closure_dates(target jsonb) RETURNS boolean
    LANGUAGE plpgsql IMMUTABLE
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE
    entry jsonb;
    text_date text;
    parsed_date date;
    item_count integer;
BEGIN
    IF target IS NULL OR jsonb_typeof(target) IS DISTINCT FROM 'array' THEN RETURN false; END IF;
    item_count := jsonb_array_length(target);
    IF item_count > 366 THEN RETURN false; END IF;
    FOR entry IN SELECT value FROM jsonb_array_elements(target)
    LOOP
        IF jsonb_typeof(entry) IS DISTINCT FROM 'string' THEN RETURN false; END IF;
        text_date := entry #>> '{}';
        IF text_date !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN RETURN false; END IF;
        parsed_date := text_date::date;
        IF parsed_date::text <> text_date THEN RETURN false; END IF;
    END LOOP;
    RETURN (SELECT count(DISTINCT value) = item_count FROM jsonb_array_elements_text(target) AS dates(value));
EXCEPTION WHEN OTHERS THEN
    RETURN false;
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION merchants.valid_service_area_ids(target bigint[]) RETURNS boolean
    LANGUAGE plpgsql IMMUTABLE
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    IF target IS NULL OR cardinality(target) > 200 THEN
        RETURN false;
    END IF;
    IF EXISTS (
        SELECT 1 FROM unnest(target) AS x
        WHERE x IS NULL OR x < 1 OR x > 9007199254740991
    ) THEN
        RETURN false;
    END IF;
    RETURN (SELECT count(DISTINCT x) = cardinality(target) FROM unnest(target) AS x);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION merchants.valid_weekly_hours(target jsonb) RETURNS boolean
    LANGUAGE plpgsql IMMUTABLE
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE
    day_json jsonb;
    period_json jsonb;
    open_text text;
    close_text text;
    open_minute integer;
    close_minute integer;
    weekday integer;
    object_fields integer;
BEGIN
    IF target IS NULL OR jsonb_typeof(target) IS DISTINCT FROM 'array' THEN RETURN false; END IF;
    IF jsonb_array_length(target) <> 7 THEN RETURN false; END IF;
    FOR weekday IN 0..6 LOOP
        day_json := target -> weekday;
        IF jsonb_typeof(day_json) IS DISTINCT FROM 'array' THEN
            RETURN false;
        END IF;
        IF jsonb_array_length(day_json) > 8 THEN RETURN false; END IF;
        FOR period_json IN SELECT value FROM jsonb_array_elements(day_json)
        LOOP
            IF jsonb_typeof(period_json) IS DISTINCT FROM 'object' THEN RETURN false; END IF;
            SELECT count(*) INTO object_fields FROM jsonb_object_keys(period_json);
            IF period_json - 'opensAt' - 'closesAt' <> '{}'::jsonb OR object_fields <> 2 OR
               jsonb_typeof(period_json -> 'opensAt') IS DISTINCT FROM 'string' OR
               jsonb_typeof(period_json -> 'closesAt') IS DISTINCT FROM 'string' THEN
                RETURN false;
            END IF;
            open_text := period_json ->> 'opensAt';
            close_text := period_json ->> 'closesAt';
            IF open_text !~ '^(?:[01][0-9]|2[0-3]):[0-5][0-9]$' OR
               close_text !~ '^(?:[01][0-9]|2[0-3]):[0-5][0-9]$|^24:00$' THEN
                RETURN false;
            END IF;
            open_minute := split_part(open_text, ':', 1)::integer * 60 + split_part(open_text, ':', 2)::integer;
            close_minute := split_part(close_text, ':', 1)::integer * 60 + split_part(close_text, ':', 2)::integer;
            IF close_text = '24:00' THEN close_minute := 1440; END IF;
            IF open_minute = close_minute THEN RETURN false; END IF;
        END LOOP;
    END LOOP;

    RETURN NOT EXISTS (
        WITH intervals AS (
            SELECT dow::integer,
                   period.ordinality::integer AS period_no,
                   split_part(period.value ->> 'opensAt', ':', 1)::integer * 60 +
                       split_part(period.value ->> 'opensAt', ':', 2)::integer AS opens,
                   CASE WHEN period.value ->> 'closesAt' = '24:00' THEN 1440 ELSE
                       split_part(period.value ->> 'closesAt', ':', 1)::integer * 60 +
                       split_part(period.value ->> 'closesAt', ':', 2)::integer END AS closes
            FROM generate_series(0, 6) AS days(dow)
            CROSS JOIN LATERAL jsonb_array_elements(target -> days.dow)
                WITH ORDINALITY AS period(value, ordinality)
        ), segments AS (
            SELECT dow, dow * 10 + period_no AS period_id, opens AS starts, CASE WHEN opens > closes THEN 1440 ELSE closes END AS ends
            FROM intervals
            WHERE opens < closes OR opens > closes
            UNION ALL
            SELECT (dow + 1) % 7, dow * 10 + period_no, 0, closes
            FROM intervals
            WHERE opens > closes AND closes > 0
        )
        SELECT 1 FROM segments a JOIN segments b USING (dow)
        WHERE a.period_id < b.period_id AND a.starts < b.ends AND b.starts < a.ends
    );
END;
$_$;
-- +goose StatementEnd
