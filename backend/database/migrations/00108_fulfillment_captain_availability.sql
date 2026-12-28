-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.set_availability(subject uuid, expected bigint, duration_minutes integer) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    captain fulfillment.captains%ROWTYPE;
BEGIN
    IF expected IS NULL OR expected < 1 OR duration_minutes IS NULL OR duration_minutes NOT BETWEEN 0 AND 1440 THEN
        RETURN -1;
    END IF;
    SELECT c.* INTO captain FROM fulfillment.captains c
    JOIN identity.identity_links l ON l.person_id = c.person_id
    WHERE c.active AND l.provider_subject = subject FOR UPDATE OF c FOR SHARE OF l;
    IF NOT FOUND THEN RETURN 0; END IF;

    -- A lost response cannot extend a window or undo a later stop.
    IF captain.availability_revision <> expected THEN
        IF captain.availability_revision - 1 = expected AND captain.last_minutes = duration_minutes THEN
            RETURN captain.availability_revision;
        END IF;
        RETURN -1;
    END IF;

    UPDATE fulfillment.captains
    SET availability_revision = expected + 1, last_minutes = duration_minutes,
        available_until = CASE WHEN duration_minutes > 0 THEN clock_timestamp() + make_interval(mins => duration_minutes) END
    WHERE person_id = captain.person_id;
    RETURN expected + 1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.set_availability(subject uuid, expected bigint, duration_minutes integer) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.set_availability(subject uuid, expected bigint, duration_minutes integer) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.admit_captain(actor_person bigint) RETURNS void
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    INSERT INTO fulfillment.captains (person_id, active, available_until, application_pending)
    VALUES (actor_person, false, NULL, true)
    ON CONFLICT (person_id) DO NOTHING;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.admit_captain(actor_person bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.set_captain_admission(target_person bigint, is_active boolean) RETURNS void
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    INSERT INTO fulfillment.captains (person_id, active, available_until)
    VALUES (target_person, is_active, NULL)
    ON CONFLICT (person_id) DO UPDATE SET active=EXCLUDED.active,
        application_pending=false,
        available_until=CASE WHEN EXCLUDED.active THEN fulfillment.captains.available_until ELSE NULL END;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.set_captain_admission(target_person bigint, is_active boolean) FROM PUBLIC;
