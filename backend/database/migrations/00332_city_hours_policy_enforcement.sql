-- +goose Up
-- Grant runtime role access to city operating hours and evaluator.
GRANT SELECT, INSERT, UPDATE ON geography.city_operating_hours TO scope_runtime;
GRANT EXECUTE ON FUNCTION geography.city_platform_open(bigint, timestamptz) TO scope_runtime;

-- Authoritative policy check for whether a store may accept a new order under
-- its city's platform operating hours and its own outside_platform_hours_policy:
--   - city open -> allowed (subject to the store's own schedule/availability)
--   - city closed & store policy 'delivery_only' -> pickup allowed, delivery blocked
--   - city closed & store policy 'all_orders' -> both delivery and pickup blocked
-- +goose StatementBegin
CREATE FUNCTION geography.store_allowed_for_city_hours(
    target_store bigint,
    target_city_id bigint,
    handover_method text,
    instant timestamptz
)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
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
REVOKE ALL ON FUNCTION geography.store_allowed_for_city_hours(bigint, bigint, text, timestamptz) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION geography.store_allowed_for_city_hours(bigint, bigint, text, timestamptz) TO scope_runtime;

-- +goose Down
DROP FUNCTION IF EXISTS geography.store_allowed_for_city_hours(bigint, bigint, text, timestamptz);
REVOKE EXECUTE ON FUNCTION geography.city_platform_open(bigint, timestamptz) FROM scope_runtime;
REVOKE SELECT, INSERT, UPDATE ON geography.city_operating_hours FROM scope_runtime;
