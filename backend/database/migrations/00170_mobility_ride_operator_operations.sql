-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION mobility.operator_list_rides() RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT coalesce(jsonb_agg(mobility.ride_json(r) ORDER BY r.id DESC), '[]'::jsonb)
    FROM mobility.rides r;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION mobility.operator_list_rides() FROM PUBLIC;
GRANT ALL ON FUNCTION mobility.operator_list_rides() TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION mobility.operator_quote_ride(target_id bigint, expected_revision bigint, amount bigint, currency text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE r mobility.rides; curr text := upper(btrim(currency));
BEGIN
 IF amount IS NULL OR amount < 0 OR amount > 9007199254740991 OR curr IS NULL OR curr !~ '^[A-Z]{3}$' THEN
  RAISE EXCEPTION 'invalid fare' USING ERRCODE='22023';
 END IF;
 SELECT * INTO r FROM mobility.rides WHERE id=target_id FOR UPDATE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 IF expected_revision IS NULL OR r.revision<>expected_revision OR r.status<>'requested' THEN
  RAISE EXCEPTION 'ride changed' USING ERRCODE='40001';
 END IF;
 BEGIN
  PERFORM geography.require_active_service_areas(r.pickup_area_id,r.dropoff_area_id);
 EXCEPTION WHEN invalid_parameter_value THEN
  RAISE EXCEPTION 'ride service area unavailable' USING ERRCODE='40001';
 END;
 UPDATE mobility.rides SET fare_minor=amount,fare_currency=curr,fare_approved_revision=NULL,
 revision=revision+1,updated_at=clock_timestamp() WHERE id=target_id RETURNING * INTO r;
 RETURN mobility.ride_json(r);
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION mobility.operator_quote_ride(target_id bigint, expected_revision bigint, amount bigint, currency text) FROM PUBLIC;
GRANT ALL ON FUNCTION mobility.operator_quote_ride(target_id bigint, expected_revision bigint, amount bigint, currency text) TO scope_runtime;
