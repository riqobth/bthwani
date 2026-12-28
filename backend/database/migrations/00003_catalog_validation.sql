-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION catalog.measured_price_minor(rate_minor bigint, base_amount bigint) RETURNS bigint
    LANGUAGE sql IMMUTABLE STRICT
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT CASE WHEN rate_minor BETWEEN 0 AND 9007199254740991
  AND base_amount BETWEEN 0 AND 9007199254740991
  AND mod(rate_minor::numeric*base_amount,1000)=0
  AND rate_minor::numeric*base_amount/1000 BETWEEN 0 AND 9007199254740991
 THEN (rate_minor::numeric*base_amount/1000)::bigint END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.measured_price_minor(rate_minor bigint, base_amount bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION catalog.valid_gtin(code text) RETURNS boolean
    LANGUAGE plpgsql IMMUTABLE STRICT
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE total integer:=0; i integer;
BEGIN
 IF char_length(code)<>14 OR code !~ '^[0-9]{14}$' OR code='00000000000000' THEN RETURN false; END IF;
 FOR i IN 1..14 LOOP
   total:=total+substring(code,i,1)::integer * CASE WHEN i%2=1 THEN 3 ELSE 1 END;
 END LOOP;
 RETURN total%10=0;
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.valid_gtin(code text) FROM PUBLIC;
