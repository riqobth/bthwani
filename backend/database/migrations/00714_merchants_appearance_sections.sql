-- +goose Up
SET LOCAL check_function_bodies = off;

-- Expand merchants.valid_appearance(jsonb) to support ordered dynamic storefront sections
-- while staying 100% backward compatible with existing ['campaigns','bundles'] payloads.
-- Allowed set: hero, trust, categories, on_sale, latest, campaigns, bundles (1..7, unique).
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION merchants.valid_appearance(value jsonb) RETURNS boolean
    LANGUAGE plpgsql IMMUTABLE
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE
    elem jsonb;
    seen text[] := '{}'::text[];
    key text;
BEGIN
 IF value IS NULL OR jsonb_typeof(value) IS DISTINCT FROM 'object' THEN RETURN false; END IF;
 IF (value - 'sections' - 'template' - 'accent') <> '{}'::jsonb
    OR jsonb_typeof(value->'template') IS DISTINCT FROM 'string'
    OR jsonb_typeof(value->'accent') IS DISTINCT FROM 'string'
    OR value->>'template' NOT IN ('classic','featured')
    OR value->>'accent' !~ '^#[0-9A-F]{6}$' THEN RETURN false; END IF;
 IF value ? 'sections' THEN
  IF jsonb_typeof(value->'sections') IS DISTINCT FROM 'array' THEN RETURN false; END IF;
  IF jsonb_array_length(value->'sections') < 1 OR jsonb_array_length(value->'sections') > 7 THEN RETURN false; END IF;
  FOR elem IN SELECT jsonb_array_elements(value->'sections') LOOP
   IF jsonb_typeof(elem) IS DISTINCT FROM 'string' THEN RETURN false; END IF;
   key := elem #>> '{}';
   IF key NOT IN ('hero','trust','categories','on_sale','latest','campaigns','bundles') THEN RETURN false; END IF;
   IF key = ANY(seen) THEN RETURN false; END IF;
   seen := array_append(seen, key);
  END LOOP;
 END IF;
 RETURN true;
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.valid_appearance(value jsonb) FROM PUBLIC;

-- +goose Down
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION merchants.valid_appearance(value jsonb) RETURNS boolean
    LANGUAGE plpgsql IMMUTABLE
    SET search_path TO 'pg_catalog'
    AS $_$
BEGIN
 IF value IS NULL OR jsonb_typeof(value) IS DISTINCT FROM 'object' THEN RETURN false; END IF;
 IF (value - 'sections' - 'template' - 'accent') <> '{}'::jsonb
    OR jsonb_typeof(value->'template') IS DISTINCT FROM 'string'
    OR jsonb_typeof(value->'accent') IS DISTINCT FROM 'string'
    OR value->>'template' NOT IN ('classic','featured')
    OR value->>'accent' !~ '^#[0-9A-F]{6}$' THEN RETURN false; END IF;
 IF value ? 'sections' AND value->'sections' NOT IN
    ('["campaigns","bundles"]'::jsonb,'["bundles","campaigns"]'::jsonb) THEN RETURN false; END IF;
 RETURN true;
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.valid_appearance(value jsonb) FROM PUBLIC;
