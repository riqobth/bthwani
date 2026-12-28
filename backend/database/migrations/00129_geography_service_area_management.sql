-- +goose Up
SET LOCAL check_function_bodies = off;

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
