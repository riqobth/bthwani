-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION commerce.enforce_store_city_hours() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE city bigint;
BEGIN
    SELECT platform_city_id INTO city FROM merchants.store_availability
    WHERE store_id=NEW.store_id FOR SHARE;
    IF city IS NULL THEN
        -- Until schedules are enabled, existing stores retain their open behavior.
        IF EXISTS(SELECT FROM geography.city_operating_hours WHERE schedule_enabled) THEN
            RAISE EXCEPTION 'Store platform city must be selected' USING ERRCODE='40001';
        END IF;
        RETURN NEW;
    END IF;
    PERFORM 1 FROM geography.cities WHERE id=city AND active FOR SHARE;
    IF NOT FOUND OR NOT geography.store_allowed_for_city_hours(NEW.store_id,city,NEW.handover_method,now()) THEN
        RAISE EXCEPTION 'Store is outside platform operating hours' USING ERRCODE='40001';
    END IF;
    RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.enforce_store_city_hours() FROM PUBLIC;
