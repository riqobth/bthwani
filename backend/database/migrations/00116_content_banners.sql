-- +goose Up
CREATE SCHEMA content;
REVOKE ALL ON SCHEMA content FROM PUBLIC;
GRANT USAGE ON SCHEMA content TO scope_runtime;

CREATE TABLE content.banners (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    title text NOT NULL CHECK (title = btrim(title) AND char_length(title) BETWEEN 1 AND 120 AND title !~ '[[:cntrl:]]'),
    subtitle text NOT NULL DEFAULT '' CHECK (subtitle = btrim(subtitle) AND char_length(subtitle) <= 240 AND subtitle !~ '[[:cntrl:]]'),
    cta_label text NOT NULL DEFAULT '' CHECK (cta_label = btrim(cta_label) AND char_length(cta_label) <= 48 AND cta_label !~ '[[:cntrl:]]'),
    target_route text NOT NULL DEFAULT 'none' CHECK (target_route IN ('none', 'browse', 'parcels', 'rides') OR target_route ~ '^store:[1-9][0-9]*$'),
    tone text NOT NULL DEFAULT 'accent' CHECK (tone IN ('accent', 'highlight', 'success', 'info')),
    status text NOT NULL DEFAULT 'draft' CHECK (status IN ('draft', 'published', 'archived')),
    sort_order integer NOT NULL DEFAULT 100 CHECK (sort_order BETWEEN 0 AND 10000),
    revision bigint NOT NULL DEFAULT 1 CHECK (revision >= 1),
    created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    updated_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE INDEX banners_published_idx ON content.banners(sort_order ASC, id DESC) WHERE status = 'published';
REVOKE ALL ON ALL TABLES IN SCHEMA content FROM PUBLIC, scope_runtime;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA content FROM PUBLIC, scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION content.banner_json(b content.banners)
RETURNS jsonb LANGUAGE sql IMMUTABLE SET search_path = pg_catalog AS $$
    SELECT jsonb_build_object(
        'id', b.id,
        'title', b.title,
        'subtitle', b.subtitle,
        'ctaLabel', b.cta_label,
        'targetRoute', b.target_route,
        'tone', b.tone,
        'status', b.status,
        'sortOrder', b.sort_order,
        'revision', b.revision,
        'createdAt', b.created_at,
        'updatedAt', b.updated_at
    );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION content.banner_json(content.banners) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION content.list_published_banners()
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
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
REVOKE ALL ON FUNCTION content.list_published_banners() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION content.list_published_banners() TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION content.operator_list_banners()
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
    SELECT coalesce((
        SELECT jsonb_agg(content.banner_json(b) ORDER BY b.sort_order ASC, b.id DESC)
        FROM content.banners b
    ), '[]'::jsonb);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION content.operator_list_banners() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION content.operator_list_banners() TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION content.operator_create_banner(
    p_title text,
    p_subtitle text,
    p_cta text,
    p_target text,
    p_tone text,
    p_status text,
    p_sort integer
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    norm_title text := btrim(coalesce(p_title, ''));
    norm_sub text := btrim(coalesce(p_subtitle, ''));
    norm_cta text := btrim(coalesce(p_cta, ''));
    norm_target text := btrim(coalesce(p_target, 'none'));
    norm_tone text := btrim(coalesce(p_tone, 'accent'));
    norm_status text := btrim(coalesce(p_status, 'draft'));
    row_out content.banners;
BEGIN
    IF char_length(norm_title) NOT BETWEEN 1 AND 120 OR norm_title ~ '[[:cntrl:]]'
       OR char_length(norm_sub) > 240 OR norm_sub ~ '[[:cntrl:]]'
       OR char_length(norm_cta) > 48 OR norm_cta ~ '[[:cntrl:]]'
       OR NOT (norm_target IN ('none', 'browse', 'parcels', 'rides') OR norm_target ~ '^store:[1-9][0-9]*$')
       OR norm_tone NOT IN ('accent', 'highlight', 'success', 'info')
       OR norm_status NOT IN ('draft', 'published', 'archived')
       OR p_sort IS NULL OR p_sort NOT BETWEEN 0 AND 10000 THEN
        RAISE EXCEPTION 'invalid banner fields' USING ERRCODE = '22023';
    END IF;
    INSERT INTO content.banners (title, subtitle, cta_label, target_route, tone, status, sort_order)
    VALUES (norm_title, norm_sub, norm_cta, norm_target, norm_tone, norm_status, p_sort)
    RETURNING * INTO row_out;
    RETURN content.banner_json(row_out);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION content.operator_create_banner(text, text, text, text, text, text, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION content.operator_create_banner(text, text, text, text, text, text, integer) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION content.operator_update_banner(
    target_id bigint,
    expected_revision bigint,
    p_title text,
    p_subtitle text,
    p_cta text,
    p_target text,
    p_tone text,
    p_status text,
    p_sort integer
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    norm_title text := btrim(coalesce(p_title, ''));
    norm_sub text := btrim(coalesce(p_subtitle, ''));
    norm_cta text := btrim(coalesce(p_cta, ''));
    norm_target text := btrim(coalesce(p_target, 'none'));
    norm_tone text := btrim(coalesce(p_tone, 'accent'));
    norm_status text := btrim(coalesce(p_status, 'draft'));
    existing content.banners;
BEGIN
    SELECT * INTO existing FROM content.banners WHERE id = target_id FOR UPDATE;
    IF NOT FOUND THEN
        RETURN NULL;
    END IF;
    IF existing.revision <> expected_revision THEN
        RAISE EXCEPTION 'banner revision conflict' USING ERRCODE = '40001';
    END IF;
    IF char_length(norm_title) NOT BETWEEN 1 AND 120 OR norm_title ~ '[[:cntrl:]]'
       OR char_length(norm_sub) > 240 OR norm_sub ~ '[[:cntrl:]]'
       OR char_length(norm_cta) > 48 OR norm_cta ~ '[[:cntrl:]]'
       OR NOT (norm_target IN ('none', 'browse', 'parcels', 'rides') OR norm_target ~ '^store:[1-9][0-9]*$')
       OR norm_tone NOT IN ('accent', 'highlight', 'success', 'info')
       OR norm_status NOT IN ('draft', 'published', 'archived')
       OR p_sort IS NULL OR p_sort NOT BETWEEN 0 AND 10000 THEN
        RAISE EXCEPTION 'invalid banner fields' USING ERRCODE = '22023';
    END IF;
    UPDATE content.banners
    SET title = norm_title,
        subtitle = norm_sub,
        cta_label = norm_cta,
        target_route = norm_target,
        tone = norm_tone,
        status = norm_status,
        sort_order = p_sort,
        revision = revision + 1,
        updated_at = clock_timestamp()
    WHERE id = target_id
    RETURNING * INTO existing;
    RETURN content.banner_json(existing);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION content.operator_update_banner(bigint, bigint, text, text, text, text, text, text, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION content.operator_update_banner(bigint, bigint, text, text, text, text, text, text, integer) TO scope_runtime;

-- +goose Down
-- Forward recovery preserves published content history.
