-- +goose Up
SET LOCAL check_function_bodies = off;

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
