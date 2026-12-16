-- +goose Up
-- Operator-authored service geography. No initial cities or areas are assumed.
CREATE SCHEMA geography;
GRANT USAGE ON SCHEMA geography TO scope_runtime;

CREATE SEQUENCE geography.city_ids MINVALUE 1 MAXVALUE 9007199254740991;
CREATE SEQUENCE geography.service_area_ids MINVALUE 1 MAXVALUE 9007199254740991;

CREATE TABLE geography.cities (
    id bigint PRIMARY KEY CHECK (id BETWEEN 1 AND 9007199254740991),
    country_code text NOT NULL CHECK (country_code ~ '^[A-Z]{2}$'),
    name text NOT NULL CHECK (char_length(name) BETWEEN 1 AND 100 AND btrim(name) = name),
    active boolean NOT NULL DEFAULT true,
    revision bigint NOT NULL DEFAULT 1 CHECK (revision > 0),
    created_by bigint NOT NULL REFERENCES identity.people(id),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX geography_city_identity ON geography.cities (country_code, lower(name));

CREATE TABLE geography.service_areas (
    id bigint PRIMARY KEY CHECK (id BETWEEN 1 AND 9007199254740991),
    city_id bigint NOT NULL REFERENCES geography.cities(id),
    name text NOT NULL CHECK (char_length(name) BETWEEN 1 AND 100 AND btrim(name) = name),
    active boolean NOT NULL DEFAULT true,
    revision bigint NOT NULL DEFAULT 1 CHECK (revision > 0),
    created_by bigint NOT NULL REFERENCES identity.people(id),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX geography_service_area_identity ON geography.service_areas (city_id, lower(name));
CREATE INDEX geography_service_areas_city_idx ON geography.service_areas (city_id, id);

CREATE VIEW geography.operator_service_areas AS
    SELECT c.id AS city_id, c.country_code, c.name AS city_name, c.active AS city_active,
           c.revision AS city_revision, a.id AS service_area_id, a.name AS service_area_name,
           a.active AS service_area_active, a.revision AS service_area_revision
    FROM geography.cities c
    LEFT JOIN geography.service_areas a ON a.city_id = c.id;
GRANT SELECT ON geography.operator_service_areas TO scope_runtime;

CREATE VIEW geography.active_service_areas AS
    SELECT c.id AS city_id, c.country_code, c.name AS city_name,
           a.id AS service_area_id, a.name AS service_area_name
    FROM geography.cities c
    JOIN geography.service_areas a ON a.city_id = c.id
    WHERE c.active AND a.active;
GRANT SELECT ON geography.active_service_areas TO scope_runtime;
REVOKE ALL ON geography.cities, geography.service_areas FROM PUBLIC, scope_runtime;
REVOKE ALL ON SEQUENCE geography.city_ids, geography.service_area_ids FROM PUBLIC, scope_runtime;

-- Every mutation verifies an active Operator in the same transaction and
-- preserves stable IDs by deactivation rather than deletion.
-- +goose StatementBegin
CREATE FUNCTION geography.create_city(subject uuid, country text, display_name text)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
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
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION geography.update_city(subject uuid, target bigint, expected bigint,
    country text, display_name text, enabled boolean)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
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
        IF current_row.revision=expected+1 AND
           (current_row.country_code,current_row.name,current_row.active)=(country,display_name,enabled)
        THEN RETURN current_row.revision; END IF;
        RETURN -4;
    END IF;
    UPDATE geography.cities SET country_code=country,name=display_name,active=enabled,
        revision=revision+1,updated_at=clock_timestamp() WHERE id=target;
    RETURN expected+1;
EXCEPTION WHEN unique_violation THEN RETURN -3;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION geography.create_service_area(subject uuid, parent_city bigint, display_name text)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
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

-- +goose StatementBegin
CREATE FUNCTION geography.update_service_area(subject uuid, target bigint, expected bigint,
    display_name text, enabled boolean)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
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
        IF current_row.revision=expected+1 AND (current_row.name,current_row.active)=(display_name,enabled)
        THEN RETURN current_row.revision; END IF;
        RETURN -4;
    END IF;
    UPDATE geography.service_areas SET name=display_name,active=enabled,
        revision=revision+1,updated_at=clock_timestamp() WHERE id=target;
    RETURN expected+1;
EXCEPTION WHEN unique_violation THEN RETURN -3;
END;
$$;
-- +goose StatementEnd

REVOKE ALL ON FUNCTION geography.create_city(uuid,text,text) FROM PUBLIC;
REVOKE ALL ON FUNCTION geography.update_city(uuid,bigint,bigint,text,text,boolean) FROM PUBLIC;
REVOKE ALL ON FUNCTION geography.create_service_area(uuid,bigint,text) FROM PUBLIC;
REVOKE ALL ON FUNCTION geography.update_service_area(uuid,bigint,bigint,text,boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION geography.create_city(uuid,text,text),
    geography.update_city(uuid,bigint,bigint,text,text,boolean),
    geography.create_service_area(uuid,bigint,text),
    geography.update_service_area(uuid,bigint,bigint,text,boolean) TO scope_runtime;
