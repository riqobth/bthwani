-- +goose Up
-- Compare against the stored predecessor; caller-controlled revisions must not overflow.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION geography.update_city(subject uuid, target bigint, expected bigint,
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
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION geography.update_service_area(subject uuid, target bigint, expected bigint,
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
