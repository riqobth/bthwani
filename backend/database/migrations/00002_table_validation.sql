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

-- +goose StatementBegin
CREATE FUNCTION merchants.valid_weekly_hours(target jsonb) RETURNS boolean
    LANGUAGE plpgsql IMMUTABLE
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE
    day_json jsonb;
    period_json jsonb;
    open_text text;
    close_text text;
    open_minute integer;
    close_minute integer;
    weekday integer;
    object_fields integer;
BEGIN
    IF target IS NULL OR jsonb_typeof(target) IS DISTINCT FROM 'array' THEN RETURN false; END IF;
    IF jsonb_array_length(target) <> 7 THEN RETURN false; END IF;
    FOR weekday IN 0..6 LOOP
        day_json := target -> weekday;
        IF jsonb_typeof(day_json) IS DISTINCT FROM 'array' THEN
            RETURN false;
        END IF;
        IF jsonb_array_length(day_json) > 8 THEN RETURN false; END IF;
        FOR period_json IN SELECT value FROM jsonb_array_elements(day_json)
        LOOP
            IF jsonb_typeof(period_json) IS DISTINCT FROM 'object' THEN RETURN false; END IF;
            SELECT count(*) INTO object_fields FROM jsonb_object_keys(period_json);
            IF period_json - 'opensAt' - 'closesAt' <> '{}'::jsonb OR object_fields <> 2 OR
               jsonb_typeof(period_json -> 'opensAt') IS DISTINCT FROM 'string' OR
               jsonb_typeof(period_json -> 'closesAt') IS DISTINCT FROM 'string' THEN
                RETURN false;
            END IF;
            open_text := period_json ->> 'opensAt';
            close_text := period_json ->> 'closesAt';
            IF open_text !~ '^(?:[01][0-9]|2[0-3]):[0-5][0-9]$' OR
               close_text !~ '^(?:[01][0-9]|2[0-3]):[0-5][0-9]$|^24:00$' THEN
                RETURN false;
            END IF;
            open_minute := split_part(open_text, ':', 1)::integer * 60 + split_part(open_text, ':', 2)::integer;
            close_minute := split_part(close_text, ':', 1)::integer * 60 + split_part(close_text, ':', 2)::integer;
            IF close_text = '24:00' THEN close_minute := 1440; END IF;
            IF open_minute = close_minute THEN RETURN false; END IF;
        END LOOP;
    END LOOP;

    RETURN NOT EXISTS (
        WITH intervals AS (
            SELECT dow::integer,
                   period.ordinality::integer AS period_no,
                   split_part(period.value ->> 'opensAt', ':', 1)::integer * 60 +
                       split_part(period.value ->> 'opensAt', ':', 2)::integer AS opens,
                   CASE WHEN period.value ->> 'closesAt' = '24:00' THEN 1440 ELSE
                       split_part(period.value ->> 'closesAt', ':', 1)::integer * 60 +
                       split_part(period.value ->> 'closesAt', ':', 2)::integer END AS closes
            FROM generate_series(0, 6) AS days(dow)
            CROSS JOIN LATERAL jsonb_array_elements(target -> days.dow)
                WITH ORDINALITY AS period(value, ordinality)
        ), segments AS (
            SELECT dow, dow * 10 + period_no AS period_id, opens AS starts, CASE WHEN opens > closes THEN 1440 ELSE closes END AS ends
            FROM intervals
            WHERE opens < closes OR opens > closes
            UNION ALL
            SELECT (dow + 1) % 7, dow * 10 + period_no, 0, closes
            FROM intervals
            WHERE opens > closes AND closes > 0
        )
        SELECT 1 FROM segments a JOIN segments b USING (dow)
        WHERE a.period_id < b.period_id AND a.starts < b.ends AND b.starts < a.ends
    );
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.valid_weekly_hours(target jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.valid_weekly_hours(target jsonb) TO scope_runtime;
