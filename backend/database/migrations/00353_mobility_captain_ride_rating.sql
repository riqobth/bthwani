-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION mobility.captain_ride_rating(captain bigint, ride bigint) RETURNS smallint
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT rating FROM mobility.rides WHERE id=ride AND captain_person_id=captain
  AND status='completed' AND rating IS NOT NULL;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION mobility.captain_ride_rating(captain bigint, ride bigint) FROM PUBLIC;
