-- +goose Up
ALTER TABLE merchants.discovery_categories
    DROP CONSTRAINT discovery_categories_destination_check;
ALTER TABLE merchants.discovery_categories
    ADD CONSTRAINT discovery_categories_destination_check
    CHECK (destination = ANY (ARRAY['stores'::text, 'parcels'::text, 'rides'::text, 'shopping'::text, 'reservations'::text]));

CREATE TABLE merchants.store_reservation_categories (
    store_id bigint PRIMARY KEY REFERENCES merchants.stores(id) ON DELETE CASCADE,
    category_id bigint REFERENCES merchants.discovery_categories(id),
    revision bigint NOT NULL DEFAULT 1 CHECK (revision > 0),
    changed_by uuid,
    changed_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    UNIQUE (store_id, category_id)
);
CREATE INDEX store_reservation_categories_category_idx
    ON merchants.store_reservation_categories(category_id, store_id)
    WHERE category_id IS NOT NULL;
REVOKE ALL ON TABLE merchants.store_reservation_categories FROM PUBLIC;
GRANT SELECT ON TABLE merchants.store_reservation_categories TO scope_runtime;

-- A booking-only Store uses its reviewed primary category. A shopping Store
-- may additionally be assigned a booking category by the Operator.
CREATE VIEW merchants.store_booking_categories AS
 SELECT d.store_id,d.category_id FROM merchants.store_drafts d
 JOIN merchants.discovery_categories c ON c.id=d.category_id AND c.destination='reservations'
 UNION ALL
 SELECT a.store_id,a.category_id FROM merchants.store_reservation_categories a
 JOIN merchants.store_drafts d ON d.store_id=a.store_id
 LEFT JOIN merchants.discovery_categories c ON c.id=d.category_id
 WHERE a.category_id IS NOT NULL AND (c.destination IS DISTINCT FROM 'reservations');
GRANT SELECT ON merchants.store_booking_categories TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION merchants.manage_discovery_category(subject uuid, target bigint, request_key uuid, expected bigint, payload jsonb) RETURNS jsonb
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
 OR jsonb_typeof(payload->'destination')<>'string' OR payload->>'destination' NOT IN ('stores','parcels','rides','shopping','reservations')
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
  IF destination_value IS DISTINCT FROM c.destination AND EXISTS(SELECT FROM merchants.store_drafts WHERE category_id=target) THEN RETURN '409'::jsonb; END IF;
  IF destination_value<>'reservations' AND EXISTS(SELECT FROM merchants.store_reservation_categories WHERE category_id=target) THEN RETURN '409'::jsonb; END IF;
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
CREATE FUNCTION merchants.store_reservation_category_assignments(subject uuid, after_id bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
AS $$
BEGIN
    IF NOT merchants.lock_category_operator(subject) THEN RETURN NULL; END IF;
    IF after_id IS NULL OR after_id < 0 OR after_id > 9007199254740991 THEN RETURN '400'::jsonb; END IF;
    RETURN coalesce((
        SELECT jsonb_agg(jsonb_build_object(
            'id', page.store_id,
            'name', page.name,
            'stage', page.stage,
            'categoryId', page.category_id,
            'revision', page.revision::text
        ) ORDER BY page.store_id)
        FROM (
            SELECT s.id AS store_id, s.name, d.stage, a.category_id, coalesce(a.revision, 0) AS revision
            FROM merchants.stores s
            JOIN merchants.store_drafts d ON d.store_id = s.id
            JOIN merchants.discovery_categories c ON c.id = d.category_id
            LEFT JOIN merchants.store_reservation_categories a ON a.store_id = s.id
            WHERE d.stage = 'published' AND c.destination = 'stores' AND s.id > after_id
            ORDER BY s.id
            LIMIT 100
        ) page
    ), '[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.store_reservation_category_assignments(subject uuid, after_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.store_reservation_category_assignments(subject uuid, after_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION merchants.assign_store_reservation_category(subject uuid, target bigint, expected bigint, category bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
AS $$
DECLARE current merchants.store_reservation_categories%ROWTYPE; next_revision bigint; previous_category bigint;
BEGIN
    IF NOT merchants.lock_category_operator(subject) THEN RETURN NULL; END IF;
    IF target IS NULL OR target < 1 OR target > 9007199254740991 OR expected IS NULL OR expected < 0 OR expected > 9007199254740991
       OR category IS NOT NULL AND (category < 1 OR category > 9007199254740991) THEN RETURN '400'::jsonb; END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended('merchants.store-reservation-category:' || target::text, 0));
    PERFORM 1 FROM merchants.store_drafts d WHERE d.store_id=target FOR SHARE;
    IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
    IF category IS NOT NULL THEN
        IF NOT EXISTS(SELECT FROM merchants.store_drafts d JOIN merchants.discovery_categories c ON c.id=d.category_id
            WHERE d.store_id=target AND c.destination='stores' AND d.stage='published') THEN RETURN '409'::jsonb; END IF;
        PERFORM 1 FROM merchants.discovery_categories c
        WHERE c.id = category AND c.active AND c.destination = 'reservations' FOR SHARE;
        IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
        PERFORM 1 FROM merchants.store_drafts d WHERE d.store_id = target AND d.stage = 'published' FOR SHARE;
        IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
    END IF;
    SELECT * INTO current FROM merchants.store_reservation_categories WHERE store_id = target FOR UPDATE;
    IF FOUND THEN
        IF current.revision <> expected THEN RETURN '409'::jsonb; END IF;
        IF current.category_id IS NOT DISTINCT FROM category THEN
            RETURN jsonb_build_object('categoryId', current.category_id, 'revision', current.revision::text);
        END IF;
        previous_category := current.category_id;
        UPDATE merchants.store_reservation_categories
        SET category_id = category, revision = revision + 1, changed_by = subject, changed_at = clock_timestamp()
        WHERE store_id = target RETURNING revision INTO next_revision;
    ELSE
        IF expected <> 0 THEN RETURN '409'::jsonb; END IF;
        IF category IS NULL THEN RETURN jsonb_build_object('categoryId', NULL, 'revision', '0'); END IF;
        INSERT INTO merchants.store_reservation_categories(store_id, category_id, revision, changed_by)
        VALUES(target, category, 1, subject) RETURNING revision INTO next_revision;
        previous_category := NULL;
    END IF;
    INSERT INTO merchants.discovery_category_events(category_id, actor, store_id, previous, current_value)
    VALUES(coalesce(category, previous_category), subject, target,
        jsonb_build_object('reservationCategoryId', previous_category),
        jsonb_build_object('reservationCategoryId', category));
    RETURN jsonb_build_object('categoryId', category, 'revision', next_revision::text);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.assign_store_reservation_category(subject uuid, target bigint, expected bigint, category bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.assign_store_reservation_category(subject uuid, target bigint, expected bigint, category bigint) TO scope_runtime;
