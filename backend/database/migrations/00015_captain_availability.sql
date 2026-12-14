-- +goose Up
-- An open-ended demo setting is not evidence of current availability.
UPDATE fulfillment.captains SET available_until = NULL WHERE NOT isfinite(available_until);
ALTER TABLE fulfillment.captains
    ADD COLUMN availability_revision bigint NOT NULL DEFAULT 1 CHECK (availability_revision > 0),
    ADD COLUMN last_minutes integer CHECK (last_minutes BETWEEN 0 AND 1440),
    ADD CONSTRAINT finite_availability CHECK (isfinite(available_until));

CREATE VIEW fulfillment.captain_availability AS
    SELECT l.provider_subject, c.availability_revision,
           greatest(0,ceil(extract(epoch FROM c.available_until - statement_timestamp())))::bigint AS remaining_seconds
    FROM fulfillment.captains c
    JOIN scope_probe.identity_links l ON l.person_id = c.person_id
    WHERE c.active;
GRANT SELECT ON fulfillment.captain_availability TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.set_availability(subject uuid, expected bigint, duration_minutes integer)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    captain fulfillment.captains%ROWTYPE;
BEGIN
    IF expected IS NULL OR expected < 1 OR duration_minutes IS NULL OR duration_minutes NOT BETWEEN 0 AND 1440 THEN
        RETURN -1;
    END IF;
    SELECT c.* INTO captain FROM fulfillment.captains c
    JOIN scope_probe.identity_links l ON l.person_id = c.person_id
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
REVOKE ALL ON FUNCTION fulfillment.set_availability(uuid,bigint,integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION fulfillment.set_availability(uuid,bigint,integer) TO scope_runtime;
