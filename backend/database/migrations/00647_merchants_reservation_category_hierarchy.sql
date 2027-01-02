-- +goose Up
ALTER TABLE merchants.discovery_categories
    DROP CONSTRAINT discovery_categories_destination_check,
    ADD CONSTRAINT discovery_categories_destination_check
        CHECK (destination = ANY (ARRAY['stores','parcels','rides','shopping','reservations']));

ALTER TABLE merchants.discovery_categories
    ADD COLUMN parent_id bigint,
    ADD CONSTRAINT discovery_categories_id_destination_key UNIQUE (id,destination),
    ADD CONSTRAINT discovery_categories_parent_destination_fkey
        FOREIGN KEY (parent_id,destination) REFERENCES merchants.discovery_categories(id,destination),
    ADD CONSTRAINT discovery_categories_not_own_parent CHECK (parent_id IS NULL OR parent_id<>id);

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION merchants.discovery_category_json(c merchants.discovery_categories) RETURNS jsonb
    LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $$
 SELECT jsonb_build_object('id',c.id,'nameAr',c.name_ar,'destination',c.destination,'icon',c.icon,'sortOrder',c.sort_order,
  'active',c.active,'revision',c.revision::text,'parentId',c.parent_id);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.discovery_category_json(c merchants.discovery_categories) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION merchants.discovery_category_page(subject uuid, include_inactive boolean) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF include_inactive AND NOT EXISTS(SELECT FROM operators.operators o JOIN identity.identity_links l
  ON l.person_id=o.person_id WHERE l.provider_subject=subject AND o.state='active') THEN RETURN NULL; END IF;
 RETURN coalesce((SELECT jsonb_agg(merchants.discovery_category_json(c) ORDER BY c.sort_order,c.id)
  FROM merchants.discovery_categories c
  LEFT JOIN merchants.discovery_categories p ON p.id=c.parent_id
  WHERE (include_inactive OR (c.active AND (c.parent_id IS NULL OR p.active)))),'[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.discovery_category_page(subject uuid, include_inactive boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.discovery_category_page(subject uuid, include_inactive boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION merchants.manage_discovery_category(subject uuid, target bigint, request_key uuid, expected bigint, payload jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $_$
DECLARE c merchants.discovery_categories%ROWTYPE; prior merchants.discovery_category_creations%ROWTYPE;
 ar text; icon_value text; destination_value text; position_value integer; enabled boolean; parent_value bigint; previous jsonb;
BEGIN
 IF NOT merchants.lock_category_operator(subject) THEN RETURN NULL; END IF;
 IF payload IS NULL OR jsonb_typeof(payload)<>'object' OR NOT payload ?& ARRAY['nameAr','destination','icon','sortOrder','active']
 OR payload-ARRAY['nameAr','destination','icon','sortOrder','active','parentId']<>'{}'::jsonb
 OR jsonb_typeof(payload->'nameAr')<>'string' OR jsonb_typeof(payload->'icon')<>'string'
 OR jsonb_typeof(payload->'destination')<>'string' OR payload->>'destination' NOT IN ('stores','parcels','rides','shopping','reservations')
 OR jsonb_typeof(payload->'sortOrder')<>'number' OR (payload->>'sortOrder') !~ '^[0-9]{1,5}$'
 OR jsonb_typeof(payload->'active')<>'boolean' OR (payload ? 'parentId' AND payload->'parentId'<>'null'::jsonb AND
   (jsonb_typeof(payload->'parentId')<>'number' OR (payload->>'parentId') !~ '^[1-9][0-9]{0,15}$')) THEN RETURN '400'::jsonb; END IF;
 ar:=payload->>'nameAr'; icon_value:=payload->>'icon'; destination_value:=payload->>'destination'; position_value:=(payload->>'sortOrder')::integer;
 enabled:=(payload->>'active')::boolean;
 IF payload ? 'parentId' AND payload->'parentId'<>'null'::jsonb THEN parent_value:=(payload->>'parentId')::bigint; END IF;
 IF char_length(ar) NOT BETWEEN 1 AND 80 OR ar<>btrim(ar) OR ar ~ '[[:cntrl:]]' OR position_value>10000
 OR (icon_value NOT IN ('grid','shopping-bag','shopping-cart','coffee','heart','smartphone','home','droplet','book','package','briefcase','gift','truck','map','plus-circle','sun','monitor','shirt','star','tool','layers','music','camera','tag','restaurant','produce','meat','pharmacy','bakery','perfume','clothing','electronics','groceries','stationery','household','parcel','ride','cleaning','accessories','honey') AND icon_value !~ '^image:[0-9a-f]{64}$')
 THEN RETURN '400'::jsonb; END IF;
 IF icon_value LIKE 'image:%' AND NOT EXISTS(SELECT FROM content.category_icons WHERE digest=substring(icon_value from 7)) THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('merchants.store-categories',0));
 IF target=0 THEN
  IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000' OR NOT enabled THEN RETURN '400'::jsonb; END IF;
  SELECT * INTO prior FROM merchants.discovery_category_creations WHERE request_id=request_key;
  IF FOUND THEN IF prior.actor<>subject OR prior.payload<>payload THEN RETURN '409'::jsonb; END IF; RETURN prior.receipt; END IF;
  IF (SELECT count(*) FROM merchants.discovery_categories)>=101 THEN RETURN '409'::jsonb; END IF;
  IF parent_value IS NOT NULL AND (destination_value<>'reservations' OR NOT EXISTS(
    SELECT FROM merchants.discovery_categories p WHERE p.id=parent_value AND p.destination='reservations' AND p.parent_id IS NULL AND p.active)) THEN RETURN '400'::jsonb; END IF;
  INSERT INTO merchants.discovery_categories(name_ar,destination,icon,sort_order,active,parent_id)
   VALUES(ar,destination_value,icon_value,position_value,true,parent_value) RETURNING * INTO c;
 ELSE
  SELECT * INTO c FROM merchants.discovery_categories WHERE id=target FOR UPDATE;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  IF expected IS NULL OR c.revision<>expected THEN RETURN '409'::jsonb; END IF;
  IF NOT payload ? 'parentId' THEN parent_value:=c.parent_id; END IF;
  IF (parent_value IS NOT NULL AND (destination_value<>'reservations' OR parent_value=target OR NOT EXISTS(
    SELECT FROM merchants.discovery_categories p WHERE p.id=parent_value AND p.destination='reservations' AND p.parent_id IS NULL AND p.active)))
    OR (destination_value<>'reservations' AND parent_value IS NOT NULL)
    OR (EXISTS(SELECT FROM merchants.discovery_categories child WHERE child.parent_id=target) AND
        (destination_value<>c.destination OR parent_value IS NOT NULL))
    OR (destination_value<>c.destination AND (EXISTS(SELECT FROM merchants.store_drafts WHERE category_id=target)
       OR EXISTS(SELECT FROM merchants.store_reservation_categories WHERE category_id=target))) THEN RETURN '409'::jsonb; END IF;
  IF (c.name_ar,c.destination,c.icon,c.sort_order,c.active,c.parent_id) IS NOT DISTINCT FROM (ar,destination_value,icon_value,position_value,enabled,parent_value) THEN RETURN merchants.discovery_category_json(c); END IF;
  previous:=merchants.discovery_category_json(c);
  UPDATE merchants.discovery_categories SET name_ar=ar,destination=destination_value,icon=icon_value,sort_order=position_value,
   active=enabled,parent_id=parent_value,revision=revision+1 WHERE id=target RETURNING * INTO c;
 END IF;
 INSERT INTO merchants.discovery_category_events(category_id,actor,previous,current_value)
 VALUES(c.id,subject,previous,merchants.discovery_category_json(c));
 IF target=0 THEN INSERT INTO merchants.discovery_category_creations VALUES(request_key,subject,payload,merchants.discovery_category_json(c)); END IF;
 RETURN merchants.discovery_category_json(c);
EXCEPTION WHEN unique_violation OR foreign_key_violation OR check_violation THEN RETURN '409'::jsonb;
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.manage_discovery_category(subject uuid, target bigint, request_key uuid, expected bigint, payload jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.manage_discovery_category(subject uuid, target bigint, request_key uuid, expected bigint, payload jsonb) TO scope_runtime;
