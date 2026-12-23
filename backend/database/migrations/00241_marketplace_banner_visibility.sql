-- +goose Up
-- A Store banner is marketplace discovery. Resolve it against the same
-- published Store list, before limiting results.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION content.list_published_banners()
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT coalesce((
        SELECT jsonb_agg(content.banner_json(sub) ORDER BY sub.sort_order ASC, sub.id DESC)
        FROM (
            SELECT b.*
            FROM content.banners b
            WHERE b.status='published'
              AND (b.target_route !~ '^store:' OR EXISTS (
                  SELECT FROM merchants.published_stores s WHERE b.target_route='store:' || s.id::text
              ))
            ORDER BY b.sort_order ASC,b.id DESC
            LIMIT 12
        ) sub
    ), '[]'::jsonb);
$$;
-- +goose StatementEnd

-- +goose Down
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION content.list_published_banners()
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT coalesce((
        SELECT jsonb_agg(content.banner_json(sub) ORDER BY sub.sort_order ASC, sub.id DESC)
        FROM (
            SELECT *
            FROM content.banners
            WHERE status = 'published'
            ORDER BY sort_order ASC, id DESC
            LIMIT 12
        ) sub
    ), '[]'::jsonb);
$$;
-- +goose StatementEnd
