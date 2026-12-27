-- +goose Up
SET LOCAL check_function_bodies = off;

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
REVOKE ALL ON FUNCTION merchants.assign_store_category(subject uuid, target bigint, expected bigint, category bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.assign_store_category(subject uuid, target bigint, expected bigint, category bigint) TO scope_runtime;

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
REVOKE ALL ON FUNCTION merchants.clear_store_discovery_location() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION merchants.discovery_category_json(c merchants.discovery_categories) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('id',c.id,'nameAr',c.name_ar,'destination',c.destination,'icon',c.icon,'sortOrder',c.sort_order,
  'active',c.active,'revision',c.revision::text);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.discovery_category_json(c merchants.discovery_categories) FROM PUBLIC;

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
REVOKE ALL ON FUNCTION merchants.discovery_category_page(subject uuid, include_inactive boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.discovery_category_page(subject uuid, include_inactive boolean) TO scope_runtime;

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
REVOKE ALL ON FUNCTION merchants.lock_category_operator(subject uuid) FROM PUBLIC;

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
REVOKE ALL ON FUNCTION merchants.manage_discovery_category(subject uuid, target bigint, request_key uuid, expected bigint, payload jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.manage_discovery_category(subject uuid, target bigint, request_key uuid, expected bigint, payload jsonb) TO scope_runtime;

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
REVOKE ALL ON FUNCTION merchants.order_discovery_categories(subject uuid, ordered jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.order_discovery_categories(subject uuid, ordered jsonb) TO scope_runtime;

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
REVOKE ALL ON FUNCTION merchants.set_marketplace_consent(subject uuid, target bigint, expected bigint, allowed boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.set_marketplace_consent(subject uuid, target bigint, expected bigint, allowed boolean) TO scope_runtime;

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
REVOKE ALL ON FUNCTION merchants.set_store_discovery_location(subject uuid, target bigint, expected bigint, profile bigint, lat double precision, lon double precision) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.set_store_discovery_location(subject uuid, target bigint, expected bigint, profile bigint, lat double precision, lon double precision) TO scope_runtime;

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
REVOKE ALL ON FUNCTION merchants.set_store_search_indexing(subject uuid, target bigint, expected bigint, enabled boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.set_store_search_indexing(subject uuid, target bigint, expected bigint, enabled boolean) TO scope_runtime;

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
REVOKE ALL ON FUNCTION merchants.store_category_assignments(subject uuid, after_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.store_category_assignments(subject uuid, after_id bigint) TO scope_runtime;
