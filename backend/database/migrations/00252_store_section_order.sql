-- +goose Up
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION merchants.valid_appearance(value jsonb) RETURNS boolean
LANGUAGE plpgsql IMMUTABLE SET search_path=pg_catalog AS $$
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
$$;
-- +goose StatementEnd
-- +goose Down
-- Forward-only.
