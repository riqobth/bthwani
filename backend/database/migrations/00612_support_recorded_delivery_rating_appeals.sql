-- +goose Up
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION support.submit_captain_appeal(subject uuid, request_key uuid, p_target_type text, p_target_ref text, p_original_decision text, p_reason text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' SET "TimeZone" TO 'UTC' AS $$
DECLARE
    actor bigint;
    ride bigint;
    score integer;
    delivery bigint;
    rating jsonb;
    existing support.captain_appeals%ROWTYPE;
    inserted support.captain_appeals%ROWTYPE;
BEGIN
    actor := support.actor(subject, false);
    IF actor IS NULL THEN RETURN '403'::jsonb; END IF;
    IF NOT EXISTS (SELECT 1 FROM fulfillment.captains WHERE person_id = actor) THEN
        RETURN '403'::jsonb;
    END IF;
    IF request_key IS NULL OR request_key = '00000000-0000-0000-0000-000000000000'::uuid
        OR p_target_type IS NULL OR p_target_type NOT IN ('rating', 'decision', 'delivery_review', 'ride_decision')
        OR p_target_ref IS NULL OR char_length(p_target_ref) NOT BETWEEN 1 AND 120 OR p_target_ref <> btrim(p_target_ref) OR p_target_ref ~ '[[:cntrl:]]'
        OR p_original_decision IS NULL OR char_length(p_original_decision) NOT BETWEEN 1 AND 1000 OR p_original_decision <> btrim(p_original_decision) OR p_original_decision ~ '[[:cntrl:]]'
        OR p_reason IS NULL OR char_length(p_reason) NOT BETWEEN 1 AND 1000 OR p_reason <> btrim(p_reason) OR p_reason ~ '[[:cntrl:]]' THEN
        RETURN '400'::jsonb;
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended('captain_appeal_req:' || actor::text || ':' || request_key::text, 0));
    SELECT * INTO existing FROM support.captain_appeals
     WHERE captain_person_id = actor AND request_id = request_key;
    IF FOUND THEN
        IF existing.target_type <> p_target_type
            OR existing.target_ref <> p_target_ref
            OR existing.original_decision <> p_original_decision
            OR existing.reason <> p_reason THEN
            RETURN '409'::jsonb;
        END IF;
        RETURN support.captain_appeal_json(existing);
    END IF;

    IF p_target_ref LIKE 'ride-rating:%' THEN
        IF p_target_type <> 'rating' OR p_target_ref !~ '^ride-rating:[1-9][0-9]{0,15}$' THEN
            RETURN '400'::jsonb;
        END IF;
        ride:=substring(p_target_ref FROM 13)::bigint;
        IF ride>9007199254740991 THEN RETURN '400'::jsonb; END IF;
        score:=mobility.captain_ride_rating(actor,ride);
        IF score IS NULL THEN RETURN '404'::jsonb; END IF;
        IF p_original_decision IS DISTINCT FROM format('تقييم الرحلة #%s: %s/5',ride,score) THEN
            RETURN '409'::jsonb;
        END IF;
    END IF;

    IF p_target_ref LIKE 'delivery-rating:%' THEN
        IF p_target_type <> 'rating' OR p_target_ref !~ '^delivery-rating:[1-9][0-9]{0,15}$' THEN
            RETURN '400'::jsonb;
        END IF;
        delivery:=substring(p_target_ref FROM 17)::bigint;
        IF delivery>9007199254740991 THEN RETURN '400'::jsonb; END IF;
        rating:=discovery.captain_delivery_rating(subject,delivery);
        IF jsonb_typeof(rating) IS DISTINCT FROM 'object' OR rating->>'score' IS NULL THEN
            RETURN '404'::jsonb;
        END IF;
        -- Serialize the captured score with Customer edits.
        SELECT r.score INTO score FROM discovery.delivery_ratings r
         WHERE r.order_id=delivery AND r.captain_id=actor FOR SHARE;
        IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
        IF p_original_decision IS DISTINCT FROM format('تقييم التوصيل #%s: %s/5',delivery,score) THEN
            RETURN '409'::jsonb;
        END IF;
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended('captain_appeal_target:' || actor::text || ':' || p_target_type || ':' || p_target_ref, 0));
    IF EXISTS (
        SELECT 1 FROM support.captain_appeals
         WHERE captain_person_id = actor
           AND target_type = p_target_type
           AND target_ref = p_target_ref
           AND state IN ('submitted', 'under_review')
    ) THEN
        RETURN '409'::jsonb;
    END IF;

    INSERT INTO support.captain_appeals (
        captain_person_id, request_id, target_type, target_ref, original_decision, reason
    ) VALUES (
        actor, request_key, p_target_type, p_target_ref, p_original_decision, p_reason
    ) RETURNING * INTO inserted;

    RETURN support.captain_appeal_json(inserted);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.submit_captain_appeal(subject uuid, request_key uuid, p_target_type text, p_target_ref text, p_original_decision text, p_reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION support.submit_captain_appeal(subject uuid, request_key uuid, p_target_type text, p_target_ref text, p_original_decision text, p_reason text) TO scope_runtime;
