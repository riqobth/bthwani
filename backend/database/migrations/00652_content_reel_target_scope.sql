-- +goose Up
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION content.list_published_reels(p_target_types text[], p_limit integer DEFAULT 20) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    IF p_target_types IS NULL OR cardinality(p_target_types) = 0
       OR cardinality(p_target_types) <> (SELECT count(DISTINCT value) FROM unnest(p_target_types) value)
       OR EXISTS (SELECT 1 FROM unnest(p_target_types) value WHERE value NOT IN ('store','product','offer','reservation_offer')) THEN
        RETURN '400'::jsonb;
    END IF;
    RETURN coalesce((
        SELECT jsonb_agg(content.discovery_reel_json(r, false) ORDER BY r.sort_order ASC, r.id DESC)
        FROM (
            SELECT *
            FROM content.discovery_reels
            WHERE status = 'published'
              AND target_type = ANY (p_target_types)
              AND (starts_at IS NULL OR starts_at <= clock_timestamp())
              AND (ends_at IS NULL OR ends_at > clock_timestamp())
              AND content.reel_destination_eligible(store_id, target_type, target_id)
            ORDER BY sort_order ASC, id DESC
            LIMIT greatest(1, least(coalesce(p_limit, 20), 50))
        ) r
    ), '[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION content.list_published_reels(p_target_types text[], p_limit integer) FROM PUBLIC;
GRANT ALL ON FUNCTION content.list_published_reels(p_target_types text[], p_limit integer) TO scope_runtime;
DROP FUNCTION content.list_published_reels(p_limit integer);

-- +goose Down
-- +goose StatementBegin
DROP FUNCTION content.list_published_reels(text[], integer);
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION content.list_published_reels(p_limit integer DEFAULT 20) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT coalesce((
        SELECT jsonb_agg(content.discovery_reel_json(r, false) ORDER BY r.sort_order ASC, r.id DESC)
        FROM (
            SELECT * FROM content.discovery_reels
            WHERE status = 'published'
              AND (starts_at IS NULL OR starts_at <= clock_timestamp())
              AND (ends_at IS NULL OR ends_at > clock_timestamp())
              AND content.reel_destination_eligible(store_id, target_type, target_id)
            ORDER BY sort_order ASC, id DESC
            LIMIT greatest(1, least(coalesce(p_limit, 20), 50))
        ) r
    ), '[]'::jsonb);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION content.list_published_reels(p_limit integer) FROM PUBLIC;
GRANT ALL ON FUNCTION content.list_published_reels(p_limit integer) TO scope_runtime;
