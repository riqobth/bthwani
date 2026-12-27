-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION geography.city_platform_open(target_city_id bigint, instant timestamp with time zone) RETURNS boolean
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    enabled boolean;
    schedule jsonb;
    local_clock timestamp without time zone;
    weekday integer;
    prior_weekday integer;
    minute_of_day integer;
    period_json jsonb;
    opens integer;
    closes integer;
BEGIN
    SELECT h.schedule_enabled, h.weekly_hours INTO enabled, schedule
    FROM geography.city_operating_hours h
    WHERE h.city_id = target_city_id;
    IF NOT FOUND OR NOT enabled THEN RETURN true; END IF;

    local_clock := instant AT TIME ZONE 'Asia/Aden';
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
REVOKE ALL ON FUNCTION geography.city_platform_open(target_city_id bigint, instant timestamp with time zone) FROM PUBLIC;
GRANT ALL ON FUNCTION geography.city_platform_open(target_city_id bigint, instant timestamp with time zone) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION geography.clear_changed_address_pin() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
  IF NEW.address IS DISTINCT FROM OLD.address OR NEW.service_area_id IS DISTINCT FROM OLD.service_area_id THEN
    NEW.latitude:=NULL;
    NEW.longitude:=NULL;
  END IF;
  RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION geography.clear_changed_address_pin() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION geography.create_city(subject uuid, country text, display_name text) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE actor bigint; result bigint;
BEGIN
    IF country IS NULL OR country !~ '^[A-Z]{2}$' OR display_name IS NULL OR
       char_length(display_name) NOT BETWEEN 1 AND 100 OR btrim(display_name) <> display_name OR
       display_name ~ '[[:cntrl:]]' THEN RETURN -1; END IF;
    SELECT l.person_id INTO actor FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id AND o.state = 'active'
    WHERE l.provider_subject = subject FOR SHARE OF l, o;
    IF NOT FOUND THEN RETURN -2; END IF;
    LOOP
        INSERT INTO geography.cities(id,country_code,name,created_by)
        VALUES (nextval('geography.city_ids'),country,display_name,actor)
        ON CONFLICT DO NOTHING RETURNING id INTO result;
        EXIT WHEN FOUND;
        IF EXISTS (SELECT FROM geography.cities WHERE country_code=country AND lower(name)=lower(display_name))
        THEN RETURN -3; END IF;
    END LOOP;
    RETURN result;
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION geography.create_city(subject uuid, country text, display_name text) FROM PUBLIC;
GRANT ALL ON FUNCTION geography.create_city(subject uuid, country text, display_name text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION geography.create_customer_address(subject uuid, addr_label text, area_id bigint, addr_text text, recipient text, make_default boolean) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor_person bigint;
    addr_count integer;
    area_active boolean;
    effective_default boolean;
    new_id bigint;
BEGIN
    IF addr_label IS NULL OR char_length(addr_label) NOT BETWEEN 1 AND 60 OR btrim(addr_label) <> addr_label OR addr_label ~ '[[:cntrl:]]' OR
       area_id IS NULL OR area_id < 1 OR area_id > 9007199254740991 OR
       addr_text IS NULL OR char_length(addr_text) NOT BETWEEN 1 AND 240 OR btrim(addr_text) <> addr_text OR addr_text ~ '[[:cntrl:]]' OR
       recipient IS NULL OR char_length(recipient) NOT BETWEEN 1 AND 100 OR btrim(recipient) <> recipient OR recipient ~ '[[:cntrl:]]' OR
       make_default IS NULL THEN
        RETURN -2;
    END IF;

    SELECT l.person_id INTO actor_person
    FROM identity.identity_links l
    JOIN identity.people p ON p.id = l.person_id
    WHERE l.provider_subject = subject
    FOR UPDATE OF p FOR SHARE OF l;
    IF NOT FOUND THEN RETURN -4; END IF;

    SELECT count(*)::integer INTO addr_count
    FROM geography.customer_addresses
    WHERE person_id = actor_person;
    IF addr_count >= 20 THEN RETURN -5; END IF;

    SELECT (sa.active AND c.active) INTO area_active
    FROM geography.service_areas sa
    JOIN geography.cities c ON c.id = sa.city_id
    WHERE sa.id = area_id
    FOR SHARE OF sa, c;
    IF NOT FOUND OR NOT area_active THEN RETURN -3; END IF;

    effective_default := make_default OR (addr_count = 0);
    IF effective_default THEN
        UPDATE geography.customer_addresses
        SET is_default = false, revision = revision + 1, updated_at = now()
        WHERE person_id = actor_person AND is_default;
    END IF;

    INSERT INTO geography.customer_addresses (
        person_id, label, service_area_id, address, recipient_name, is_default
    ) VALUES (
        actor_person, addr_label, area_id, addr_text, recipient, effective_default
    ) RETURNING id INTO new_id;

    RETURN new_id;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION geography.create_customer_address(subject uuid, addr_label text, area_id bigint, addr_text text, recipient text, make_default boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION geography.create_customer_address(subject uuid, addr_label text, area_id bigint, addr_text text, recipient text, make_default boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION geography.create_customer_address_with_pin(subject uuid, label text, area bigint, address_text text, recipient text, is_default boolean, lat double precision, lon double precision) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result bigint;
BEGIN
 IF (lat IS NULL)<>(lon IS NULL) OR (lat IS NOT NULL AND NOT (lat BETWEEN -90 AND 90 AND lon BETWEEN -180 AND 180)) THEN RETURN -2; END IF;
 result:=geography.create_customer_address(subject,label,area,address_text,recipient,is_default);
 IF result>0 AND lat IS NOT NULL THEN
   UPDATE geography.customer_addresses SET latitude=lat,longitude=lon WHERE id=result;
 END IF;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION geography.create_customer_address_with_pin(subject uuid, label text, area bigint, address_text text, recipient text, is_default boolean, lat double precision, lon double precision) FROM PUBLIC;
GRANT ALL ON FUNCTION geography.create_customer_address_with_pin(subject uuid, label text, area bigint, address_text text, recipient text, is_default boolean, lat double precision, lon double precision) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION geography.create_service_area(subject uuid, parent_city bigint, display_name text) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; result bigint;
BEGIN
    IF parent_city IS NULL OR display_name IS NULL OR char_length(display_name) NOT BETWEEN 1 AND 100 OR
       btrim(display_name) <> display_name OR display_name ~ '[[:cntrl:]]' THEN RETURN -1; END IF;
    SELECT l.person_id INTO actor FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active'
    WHERE l.provider_subject=subject FOR SHARE OF l,o;
    IF NOT FOUND THEN RETURN -2; END IF;
    PERFORM 1 FROM geography.cities WHERE id=parent_city AND active FOR SHARE;
    IF NOT FOUND THEN RETURN 0; END IF;
    LOOP
        INSERT INTO geography.service_areas(id,city_id,name,created_by)
        VALUES (nextval('geography.service_area_ids'),parent_city,display_name,actor)
        ON CONFLICT DO NOTHING RETURNING id INTO result;
        EXIT WHEN FOUND;
        IF EXISTS (SELECT FROM geography.service_areas WHERE city_id=parent_city AND lower(name)=lower(display_name))
        THEN RETURN -3; END IF;
    END LOOP;
    RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION geography.create_service_area(subject uuid, parent_city bigint, display_name text) FROM PUBLIC;
GRANT ALL ON FUNCTION geography.create_service_area(subject uuid, parent_city bigint, display_name text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION geography.delete_customer_address(subject uuid, target_id bigint, expected_rev bigint) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor_person bigint;
    current_row geography.customer_addresses%ROWTYPE;
    promoted_id bigint;
BEGIN
    IF target_id IS NULL OR target_id < 1 OR target_id > 9007199254740991 OR
       expected_rev IS NULL OR expected_rev < 1 THEN
        RETURN -2;
    END IF;

    SELECT l.person_id INTO actor_person
    FROM identity.identity_links l
    JOIN identity.people p ON p.id = l.person_id
    WHERE l.provider_subject = subject
    FOR UPDATE OF p FOR SHARE OF l;
    IF NOT FOUND THEN RETURN -4; END IF;

    SELECT * INTO current_row
    FROM geography.customer_addresses
    WHERE id = target_id
    FOR UPDATE;
    IF NOT FOUND OR current_row.person_id <> actor_person THEN RETURN 0; END IF;

    IF current_row.revision <> expected_rev THEN RETURN -1; END IF;

    DELETE FROM geography.customer_addresses WHERE id = target_id;

    IF current_row.is_default THEN
        SELECT id INTO promoted_id
        FROM geography.customer_addresses
        WHERE person_id = actor_person
        ORDER BY id DESC
        LIMIT 1
        FOR UPDATE;
        IF FOUND THEN
            UPDATE geography.customer_addresses
            SET is_default = true, revision = revision + 1, updated_at = now()
            WHERE id = promoted_id;
        END IF;
    END IF;

    RETURN 1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION geography.delete_customer_address(subject uuid, target_id bigint, expected_rev bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION geography.delete_customer_address(subject uuid, target_id bigint, expected_rev bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION geography.require_active_service_areas(pickup bigint, dropoff bigint) RETURNS void
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE found_count integer;
BEGIN
    IF pickup IS NULL OR dropoff IS NULL OR pickup <= 0 OR dropoff <= 0 THEN
        RAISE EXCEPTION 'invalid service area' USING ERRCODE = '22023';
    END IF;
    -- Lock parent cities before their areas, in stable order.
    PERFORM c.id FROM geography.cities c
    WHERE c.id IN (SELECT a.city_id FROM geography.service_areas a WHERE a.id IN (pickup,dropoff))
    ORDER BY c.id FOR SHARE;
    PERFORM a.id FROM geography.service_areas a
    WHERE a.id IN (pickup,dropoff) ORDER BY a.id FOR SHARE;
    SELECT count(*) INTO found_count FROM geography.service_areas a
    JOIN geography.cities c ON c.id=a.city_id
    WHERE a.id IN (pickup,dropoff) AND a.active AND c.active;
    IF found_count <> (CASE WHEN pickup=dropoff THEN 1 ELSE 2 END) THEN
        RAISE EXCEPTION 'service area unavailable' USING ERRCODE = '22023';
    END IF;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION geography.require_active_service_areas(pickup bigint, dropoff bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION geography.store_allowed_for_city_hours(target_store bigint, target_city_id bigint, handover_method text, instant timestamp with time zone) RETURNS boolean
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    policy text;
BEGIN
    IF target_city_id IS NULL OR geography.city_platform_open(target_city_id, instant) THEN
        RETURN true;
    END IF;
    SELECT a.outside_platform_hours_policy INTO policy
    FROM merchants.store_availability a
    WHERE a.store_id = target_store;
    IF NOT FOUND THEN
        RETURN handover_method = 'pickup';
    END IF;
    IF policy = 'all_orders' THEN
        RETURN false;
    END IF;
    RETURN handover_method = 'pickup';
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION geography.store_allowed_for_city_hours(target_store bigint, target_city_id bigint, handover_method text, instant timestamp with time zone) FROM PUBLIC;
GRANT ALL ON FUNCTION geography.store_allowed_for_city_hours(target_store bigint, target_city_id bigint, handover_method text, instant timestamp with time zone) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION geography.update_city(subject uuid, target bigint, expected bigint, country text, display_name text, enabled boolean) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE actor bigint; current_row geography.cities%ROWTYPE;
BEGIN
    IF target IS NULL OR expected IS NULL OR expected < 1 OR country IS NULL OR country !~ '^[A-Z]{2}$' OR
       display_name IS NULL OR char_length(display_name) NOT BETWEEN 1 AND 100 OR
       btrim(display_name) <> display_name OR display_name ~ '[[:cntrl:]]' OR enabled IS NULL THEN RETURN -1; END IF;
    SELECT l.person_id INTO actor FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active'
    WHERE l.provider_subject=subject FOR SHARE OF l,o;
    IF NOT FOUND THEN RETURN -2; END IF;
    SELECT * INTO current_row FROM geography.cities WHERE id=target FOR UPDATE;
    IF NOT FOUND THEN RETURN 0; END IF;
    IF current_row.revision<>expected THEN
        IF current_row.revision-1=expected AND
           (current_row.country_code,current_row.name,current_row.active)=(country,display_name,enabled)
        THEN RETURN current_row.revision; END IF;
        RETURN -4;
    END IF;
    IF current_row.revision=9223372036854775807 THEN RETURN -4; END IF;
    UPDATE geography.cities SET country_code=country,name=display_name,active=enabled,
        revision=revision+1,updated_at=clock_timestamp() WHERE id=target;
    RETURN expected+1;
EXCEPTION WHEN unique_violation THEN RETURN -3;
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION geography.update_city(subject uuid, target bigint, expected bigint, country text, display_name text, enabled boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION geography.update_city(subject uuid, target bigint, expected bigint, country text, display_name text, enabled boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION geography.update_customer_address(subject uuid, target_id bigint, expected_rev bigint, addr_label text, area_id bigint, addr_text text, recipient text, make_default boolean) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor_person bigint;
    current_row geography.customer_addresses%ROWTYPE;
    area_active boolean;
    next_default boolean;
    promoted_id bigint;
BEGIN
    IF target_id IS NULL OR target_id < 1 OR target_id > 9007199254740991 OR
       expected_rev IS NULL OR expected_rev < 1 OR
       addr_label IS NULL OR char_length(addr_label) NOT BETWEEN 1 AND 60 OR btrim(addr_label) <> addr_label OR addr_label ~ '[[:cntrl:]]' OR
       area_id IS NULL OR area_id < 1 OR area_id > 9007199254740991 OR
       addr_text IS NULL OR char_length(addr_text) NOT BETWEEN 1 AND 240 OR btrim(addr_text) <> addr_text OR addr_text ~ '[[:cntrl:]]' OR
       recipient IS NULL OR char_length(recipient) NOT BETWEEN 1 AND 100 OR btrim(recipient) <> recipient OR recipient ~ '[[:cntrl:]]' OR
       make_default IS NULL THEN
        RETURN -2;
    END IF;

    SELECT l.person_id INTO actor_person
    FROM identity.identity_links l
    JOIN identity.people p ON p.id = l.person_id
    WHERE l.provider_subject = subject
    FOR UPDATE OF p FOR SHARE OF l;
    IF NOT FOUND THEN RETURN -4; END IF;

    SELECT * INTO current_row
    FROM geography.customer_addresses
    WHERE id = target_id
    FOR UPDATE;
    IF NOT FOUND OR current_row.person_id <> actor_person THEN RETURN 0; END IF;

    IF current_row.revision <> expected_rev THEN RETURN -1; END IF;

    SELECT (sa.active AND c.active) INTO area_active
    FROM geography.service_areas sa
    JOIN geography.cities c ON c.id = sa.city_id
    WHERE sa.id = area_id
    FOR SHARE OF sa, c;
    IF NOT FOUND OR NOT area_active THEN RETURN -3; END IF;

    next_default := make_default;
    IF make_default AND NOT current_row.is_default THEN
        UPDATE geography.customer_addresses
        SET is_default = false, revision = revision + 1, updated_at = now()
        WHERE person_id = actor_person AND is_default AND id <> target_id;
    ELSIF NOT make_default AND current_row.is_default THEN
        SELECT id INTO promoted_id
        FROM geography.customer_addresses
        WHERE person_id = actor_person AND id <> target_id
        ORDER BY id DESC
        LIMIT 1
        FOR UPDATE;
        IF FOUND THEN
            UPDATE geography.customer_addresses
            SET is_default = true, revision = revision + 1, updated_at = now()
            WHERE id = promoted_id;
        ELSE
            next_default := true;
        END IF;
    END IF;

    UPDATE geography.customer_addresses
    SET label = addr_label,
        service_area_id = area_id,
        address = addr_text,
        recipient_name = recipient,
        is_default = next_default,
        revision = current_row.revision + 1,
        updated_at = now()
    WHERE id = target_id;

    RETURN current_row.revision + 1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION geography.update_customer_address(subject uuid, target_id bigint, expected_rev bigint, addr_label text, area_id bigint, addr_text text, recipient text, make_default boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION geography.update_customer_address(subject uuid, target_id bigint, expected_rev bigint, addr_label text, area_id bigint, addr_text text, recipient text, make_default boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION geography.update_customer_address_with_pin(subject uuid, target bigint, expected bigint, label text, area bigint, address_text text, recipient text, is_default boolean, pin_provided boolean, lat double precision, lon double precision) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result bigint;
BEGIN
 IF pin_provided IS NULL OR (lat IS NULL)<>(lon IS NULL) OR
   (lat IS NOT NULL AND NOT (lat BETWEEN -90 AND 90 AND lon BETWEEN -180 AND 180)) THEN RETURN -2; END IF;
 result:=geography.update_customer_address(subject,target,expected,label,area,address_text,recipient,is_default);
 IF result>0 AND pin_provided THEN
   UPDATE geography.customer_addresses SET latitude=lat,longitude=lon WHERE id=target;
 END IF;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION geography.update_customer_address_with_pin(subject uuid, target bigint, expected bigint, label text, area bigint, address_text text, recipient text, is_default boolean, pin_provided boolean, lat double precision, lon double precision) FROM PUBLIC;
GRANT ALL ON FUNCTION geography.update_customer_address_with_pin(subject uuid, target bigint, expected bigint, label text, area bigint, address_text text, recipient text, is_default boolean, pin_provided boolean, lat double precision, lon double precision) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION geography.update_service_area(subject uuid, target bigint, expected bigint, display_name text, enabled boolean) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; current_row geography.service_areas%ROWTYPE;
BEGIN
    IF target IS NULL OR expected IS NULL OR expected < 1 OR display_name IS NULL OR
       char_length(display_name) NOT BETWEEN 1 AND 100 OR btrim(display_name) <> display_name OR
       display_name ~ '[[:cntrl:]]' OR enabled IS NULL THEN RETURN -1; END IF;
    SELECT l.person_id INTO actor FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active'
    WHERE l.provider_subject=subject FOR SHARE OF l,o;
    IF NOT FOUND THEN RETURN -2; END IF;
    SELECT * INTO current_row FROM geography.service_areas WHERE id=target FOR UPDATE;
    IF NOT FOUND THEN RETURN 0; END IF;
    IF current_row.revision<>expected THEN
        IF current_row.revision-1=expected AND (current_row.name,current_row.active)=(display_name,enabled)
        THEN RETURN current_row.revision; END IF;
        RETURN -4;
    END IF;
    IF current_row.revision=9223372036854775807 THEN RETURN -4; END IF;
    UPDATE geography.service_areas SET name=display_name,active=enabled,
        revision=revision+1,updated_at=clock_timestamp() WHERE id=target;
    RETURN expected+1;
EXCEPTION WHEN unique_violation THEN RETURN -3;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION geography.update_service_area(subject uuid, target bigint, expected bigint, display_name text, enabled boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION geography.update_service_area(subject uuid, target bigint, expected bigint, display_name text, enabled boolean) TO scope_runtime;

CREATE VIEW geography.active_service_areas AS
 SELECT c.id AS city_id,
    c.country_code,
    c.name AS city_name,
    a.id AS service_area_id,
    a.name AS service_area_name
   FROM (geography.cities c
     JOIN geography.service_areas a ON ((a.city_id = c.id)))
  WHERE (c.active AND a.active);
GRANT SELECT ON TABLE geography.active_service_areas TO scope_runtime;

CREATE VIEW geography.customer_saved_addresses AS
 SELECT l.provider_subject,
    ca.id,
    ca.label,
    ca.service_area_id,
    c.id AS city_id,
    c.country_code,
    c.name AS city_name,
    sa.name AS service_area_name,
    (sa.active AND c.active) AS service_area_active,
    ca.address,
    ca.recipient_name,
    ca.is_default,
    ca.revision,
    ca.latitude,
    ca.longitude
   FROM (((geography.customer_addresses ca
     JOIN identity.identity_links l ON ((l.person_id = ca.person_id)))
     JOIN geography.service_areas sa ON ((sa.id = ca.service_area_id)))
     JOIN geography.cities c ON ((c.id = sa.city_id)));
GRANT SELECT ON TABLE geography.customer_saved_addresses TO scope_runtime;

CREATE VIEW geography.operator_service_areas AS
 SELECT c.id AS city_id,
    c.country_code,
    c.name AS city_name,
    c.active AS city_active,
    c.revision AS city_revision,
    a.id AS service_area_id,
    a.name AS service_area_name,
    a.active AS service_area_active,
    a.revision AS service_area_revision
   FROM (geography.cities c
     LEFT JOIN geography.service_areas a ON ((a.city_id = c.id)));
GRANT SELECT ON TABLE geography.operator_service_areas TO scope_runtime;

CREATE VIEW geography.public_city_operating_hours AS
 SELECT c.id AS city_id,
    c.country_code,
    c.name AS city_name,
    COALESCE(h.schedule_enabled, false) AS schedule_enabled,
    geography.city_platform_open(c.id, now()) AS open_now,
    COALESCE(h.weekly_hours, '[[], [], [], [], [], [], []]'::jsonb) AS weekly_hours,
    COALESCE(h.revision, (1)::bigint) AS revision
   FROM (geography.cities c
     LEFT JOIN geography.city_operating_hours h ON ((h.city_id = c.id)))
  WHERE (c.active = true);
GRANT SELECT ON TABLE geography.public_city_operating_hours TO scope_runtime;
