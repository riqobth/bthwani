-- +goose Up
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION appearance.default_value(app text) RETURNS jsonb
    LANGUAGE sql IMMUTABLE
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT CASE WHEN app='stores' THEN '{"template":"classic","accent":"#123B65"}'::jsonb
 ELSE jsonb_build_object('accent','#F76B3C','personalAllowed',app='merchant') END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION appearance.default_value(app text) FROM PUBLIC;
