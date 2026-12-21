-- +goose Up
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION merchants.valid_appearance(value jsonb) RETURNS boolean
LANGUAGE plpgsql IMMUTABLE SET search_path=pg_catalog AS $$
BEGIN
 IF value IS NULL OR jsonb_typeof(value) IS DISTINCT FROM 'object' THEN RETURN false; END IF;
 RETURN (SELECT count(*) FROM jsonb_object_keys(value))=2
  AND jsonb_typeof(value->'template') IS NOT DISTINCT FROM 'string'
  AND jsonb_typeof(value->'accent') IS NOT DISTINCT FROM 'string'
  AND value->>'template' IN ('classic','featured')
  AND value->>'accent' ~ '^#[0-9A-F]{6}$';
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION appearance.valid_value(app text,v jsonb) RETURNS boolean
LANGUAGE plpgsql IMMUTABLE SET search_path=pg_catalog AS $$
BEGIN
 IF app='stores' THEN RETURN merchants.valid_appearance(v); END IF;
 IF app IS NULL OR app NOT IN ('customer','merchant','captain','operator')
  OR v IS NULL OR jsonb_typeof(v) IS DISTINCT FROM 'object' THEN RETURN false; END IF;
 IF (SELECT count(*) FROM jsonb_object_keys(v)) NOT IN (2,3)
  OR EXISTS(SELECT FROM jsonb_object_keys(v) k WHERE k NOT IN ('accent','personalAllowed','font'))
  OR jsonb_typeof(v->'personalAllowed') IS DISTINCT FROM 'boolean'
  OR jsonb_typeof(v->'accent') IS DISTINCT FROM 'string'
  OR (app<>'merchant' AND v->'personalAllowed'<>'false'::jsonb)
  OR (v ? 'font' AND (jsonb_typeof(v->'font') IS DISTINCT FROM 'string' OR v->>'font' NOT IN ('readex','ibm-plex','cairo')))
 THEN RETURN false; END IF;
 RETURN merchants.valid_appearance(jsonb_build_object('template','classic','accent',v->>'accent'));
END;
$$;
-- +goose StatementEnd
-- +goose Down
-- Preserve published values and history through forward recovery.
