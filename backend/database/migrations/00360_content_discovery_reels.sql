-- +goose Up
-- Centrally managed Discovery Reels (short vertical videos) owned by Content.
-- Platform Operators can create/publish Reels for eligible Stores, Products or Offers.
-- Authorized Merchants submit Reels for their own Stores; submissions stay pending_review
-- until approved and published by an Operator.

CREATE TABLE content.discovery_reels (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    request_id uuid NOT NULL UNIQUE,
    creation_options jsonb NOT NULL DEFAULT '{}'::jsonb,
    origin text NOT NULL CHECK (origin IN ('operator', 'merchant')),
    store_id bigint NOT NULL REFERENCES merchants.stores(id),
    target_type text NOT NULL CHECK (target_type IN ('store', 'product', 'offer')),
    target_id bigint NOT NULL CHECK (target_id >= 1),
    title text NOT NULL CHECK (
        char_length(title) BETWEEN 2 AND 120
        AND title = btrim(title)
        AND title !~ '[[:cntrl:]]'
    ),
    description text CHECK (
        description IS NULL OR (
            char_length(description) BETWEEN 1 AND 500
            AND description = btrim(description)
            AND description !~ '[[:cntrl:]]'
        )
    ),
    video_data bytea NOT NULL CHECK (octet_length(video_data) BETWEEN 16 AND 5242880),
    video_sha256 text NOT NULL CHECK (video_sha256 ~ '^[0-9a-f]{64}$'),
    cover_image bytea CHECK (cover_image IS NULL OR octet_length(cover_image) BETWEEN 16 AND 1500000),
    cover_sha256 text CHECK (cover_sha256 IS NULL OR cover_sha256 ~ '^[0-9a-f]{64}$'),
    rights_reference text NOT NULL CHECK (
        char_length(rights_reference) BETWEEN 2 AND 200
        AND rights_reference = btrim(rights_reference)
        AND rights_reference !~ '[[:cntrl:]]'
    ),
    rights_confirmed boolean NOT NULL CHECK (rights_confirmed = true),
    status text NOT NULL CHECK (status IN ('draft', 'pending_review', 'published', 'rejected', 'taken_down')),
    sort_order integer NOT NULL DEFAULT 100 CHECK (sort_order BETWEEN 0 AND 10000),
    starts_at timestamp with time zone,
    ends_at timestamp with time zone,
    submitted_by_person_id bigint NOT NULL REFERENCES identity.people(id),
    reviewed_by_person_id bigint REFERENCES identity.people(id),
    reviewed_at timestamp with time zone,
    review_note text CHECK (
        review_note IS NULL OR (
            char_length(review_note) BETWEEN 1 AND 500
            AND review_note = btrim(review_note)
            AND review_note !~ '[[:cntrl:]]'
        )
    ),
    revision integer NOT NULL DEFAULT 1 CHECK (revision >= 1),
    created_at timestamp with time zone NOT NULL DEFAULT clock_timestamp(),
    updated_at timestamp with time zone NOT NULL DEFAULT clock_timestamp(),
    CONSTRAINT discovery_reels_window_check CHECK (
        starts_at IS NULL OR ends_at IS NULL OR ends_at > starts_at
    ),
    CONSTRAINT discovery_reels_cover_pair_check CHECK (
        (cover_image IS NULL) = (cover_sha256 IS NULL)
    )
);

CREATE INDEX discovery_reels_public_idx
    ON content.discovery_reels (sort_order ASC, id DESC)
    WHERE status = 'published';

CREATE INDEX discovery_reels_store_idx
    ON content.discovery_reels (store_id, created_at DESC, id DESC);

-- +goose StatementBegin
CREATE FUNCTION content.reel_destination_eligible(p_store_id bigint, p_target_type text, p_target_id bigint) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT EXISTS (
        SELECT 1
        FROM merchants.store_drafts d
        WHERE d.store_id = p_store_id
          AND d.stage = 'published'
    ) AND (
        (p_target_type = 'store' AND p_target_id = p_store_id)
        OR (p_target_type = 'offer' AND EXISTS (
            SELECT 1
            FROM catalog.store_items i
            WHERE i.id = p_target_id
              AND i.store_id = p_store_id
              AND i.available = true
        ))
        OR (p_target_type = 'product' AND EXISTS (
            SELECT 1
            FROM catalog.store_items i
            JOIN catalog.store_skus sk ON sk.id = i.sku_id AND sk.store_id = i.store_id
            JOIN catalog.variants v ON v.id = sk.variant_id
            WHERE v.product_id = p_target_id
              AND i.store_id = p_store_id
              AND i.available = true
        ))
    );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION content.reel_destination_eligible(p_store_id bigint, p_target_type text, p_target_id bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION content.discovery_reel_json(r content.discovery_reels, include_review boolean) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object(
        'id', r.id,
        'origin', r.origin,
        'storeId', r.store_id,
        'storeName', coalesce((SELECT d.original_name FROM merchants.store_drafts d WHERE d.store_id = r.store_id), ''),
        'targetType', r.target_type,
        'targetId', r.target_id,
        'title', r.title,
        'description', r.description,
        'videoSha256', r.video_sha256,
        'coverSha256', r.cover_sha256,
        'status', r.status,
        'sortOrder', r.sort_order,
        'startsAt', r.starts_at,
        'endsAt', r.ends_at,
        'publishedAt', CASE WHEN r.status = 'published' THEN r.reviewed_at ELSE NULL END,
        'createdAt', r.created_at,
        'updatedAt', r.updated_at
    ) || CASE WHEN include_review THEN jsonb_build_object(
        'rightsReference', r.rights_reference,
        'rightsConfirmed', r.rights_confirmed,
        'submittedByPersonId', r.submitted_by_person_id,
        'reviewedByPersonId', r.reviewed_by_person_id,
        'reviewedAt', r.reviewed_at,
        'reviewNote', r.review_note,
        'revision', r.revision,
        'destinationEligible', content.reel_destination_eligible(r.store_id, r.target_type, r.target_id)
    ) ELSE '{}'::jsonb END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION content.discovery_reel_json(r content.discovery_reels, include_review boolean) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION content.list_published_reels(p_limit integer DEFAULT 20) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT coalesce((
        SELECT jsonb_agg(content.discovery_reel_json(r, false) ORDER BY r.sort_order ASC, r.id DESC)
        FROM (
            SELECT *
            FROM content.discovery_reels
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

-- +goose StatementBegin
CREATE FUNCTION content.get_published_reel_media(p_reel_id bigint, p_kind text, p_sha256 text) RETURNS bytea
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT CASE WHEN p_kind = 'video' THEN r.video_data ELSE r.cover_image END
    FROM content.discovery_reels r
    WHERE r.id = p_reel_id
      AND r.status = 'published'
      AND (r.starts_at IS NULL OR r.starts_at <= clock_timestamp())
      AND (r.ends_at IS NULL OR r.ends_at > clock_timestamp())
      AND content.reel_destination_eligible(r.store_id, r.target_type, r.target_id)
      AND (
          (p_kind = 'video' AND r.video_sha256 = p_sha256)
          OR (p_kind = 'cover' AND r.cover_sha256 = p_sha256)
      );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION content.get_published_reel_media(p_reel_id bigint, p_kind text, p_sha256 text) FROM PUBLIC;
GRANT ALL ON FUNCTION content.get_published_reel_media(p_reel_id bigint, p_kind text, p_sha256 text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION content.operator_list_reels(subject uuid, p_status text DEFAULT NULL, p_limit integer DEFAULT 50, p_before bigint DEFAULT NULL) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    lim integer := greatest(1, least(coalesce(p_limit, 50), 100));
BEGIN
    SELECT o.person_id INTO actor
    FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id AND o.state = 'active'
    WHERE l.provider_subject = subject
    FOR SHARE OF l, o;
    IF NOT FOUND THEN RETURN '403'::jsonb; END IF;

    IF p_before IS NOT NULL AND p_before < 1 THEN RETURN '400'::jsonb; END IF;

    IF p_status IS NOT NULL AND p_status NOT IN ('draft', 'pending_review', 'published', 'rejected', 'taken_down') THEN
        RETURN '400'::jsonb;
    END IF;

    RETURN coalesce((
        SELECT jsonb_agg(content.discovery_reel_json(r, true) ORDER BY r.id DESC)
        FROM (
            SELECT * FROM content.discovery_reels
            WHERE (p_status IS NULL OR status = p_status) AND (p_before IS NULL OR id < p_before)
            ORDER BY id DESC
            LIMIT lim
        ) r
    ), '[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION content.operator_list_reels(subject uuid, p_status text, p_limit integer, p_before bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION content.operator_list_reels(subject uuid, p_status text, p_limit integer, p_before bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION content.operator_get_reel_media(subject uuid, p_reel_id bigint, p_kind text, p_sha256 text) RETURNS bytea
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    data bytea;
BEGIN
    SELECT o.person_id INTO actor
    FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id AND o.state = 'active'
    WHERE l.provider_subject = subject
    FOR SHARE OF l, o;
    IF NOT FOUND THEN RETURN NULL; END IF;

    SELECT CASE WHEN p_kind = 'video' THEN r.video_data ELSE r.cover_image END
    INTO data
    FROM content.discovery_reels r
    WHERE r.id = p_reel_id
      AND (
          (p_kind = 'video' AND r.video_sha256 = p_sha256)
          OR (p_kind = 'cover' AND r.cover_sha256 = p_sha256)
      );
    RETURN data;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION content.operator_get_reel_media(subject uuid, p_reel_id bigint, p_kind text, p_sha256 text) FROM PUBLIC;
GRANT ALL ON FUNCTION content.operator_get_reel_media(subject uuid, p_reel_id bigint, p_kind text, p_sha256 text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION content.operator_create_reel(subject uuid, p_request_id uuid, p_store_id bigint, p_target_type text, p_target_id bigint, p_title text, p_description text, p_video_data bytea, p_video_sha256 text, p_cover_image bytea, p_cover_sha256 text, p_rights_reference text, p_rights_confirmed boolean, p_sort_order integer, p_starts_at timestamp with time zone, p_ends_at timestamp with time zone, p_publish boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    v_title text := btrim(coalesce(p_title, ''));
    v_desc text := NULLIF(btrim(coalesce(p_description, '')), '');
    v_rights text := btrim(coalesce(p_rights_reference, ''));
    v_sort integer := coalesce(p_sort_order, 100);
    v_options jsonb := jsonb_build_object('sortOrder', v_sort, 'startsAt', extract(epoch FROM p_starts_at),
        'endsAt', extract(epoch FROM p_ends_at), 'publish', coalesce(p_publish, false));
    existing content.discovery_reels%ROWTYPE;
    created content.discovery_reels%ROWTYPE;
    now_ts timestamp with time zone := clock_timestamp();
BEGIN
    SELECT o.person_id INTO actor
    FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id AND o.state = 'active'
    WHERE l.provider_subject = subject
    FOR SHARE OF l, o;
    IF NOT FOUND THEN RETURN '403'::jsonb; END IF;

    IF p_request_id IS NULL
       OR p_store_id IS NULL OR p_store_id < 1
       OR p_target_type IS NULL OR p_target_type NOT IN ('store', 'product', 'offer')
       OR p_target_id IS NULL OR p_target_id < 1
       OR char_length(v_title) NOT BETWEEN 2 AND 120 OR v_title ~ '[[:cntrl:]]'
       OR (v_desc IS NOT NULL AND (char_length(v_desc) > 500 OR v_desc ~ '[[:cntrl:]]'))
       OR p_video_data IS NULL OR octet_length(p_video_data) NOT BETWEEN 16 AND 5242880
       OR p_video_sha256 IS NULL OR p_video_sha256 !~ '^[0-9a-f]{64}$'
       OR ((p_cover_image IS NULL) <> (p_cover_sha256 IS NULL))
       OR (p_cover_image IS NOT NULL AND (octet_length(p_cover_image) NOT BETWEEN 16 AND 1500000 OR p_cover_sha256 !~ '^[0-9a-f]{64}$'))
       OR char_length(v_rights) NOT BETWEEN 2 AND 200 OR v_rights ~ '[[:cntrl:]]'
       OR p_rights_confirmed IS DISTINCT FROM true
       OR v_sort NOT BETWEEN 0 AND 10000
       OR (p_starts_at IS NOT NULL AND p_ends_at IS NOT NULL AND p_ends_at <= p_starts_at) THEN
        RETURN '400'::jsonb;
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended('content.discovery_reel:' || p_request_id::text, 0));

    SELECT * INTO existing FROM content.discovery_reels WHERE request_id = p_request_id;
    IF FOUND THEN
        IF existing.origin = 'operator'
           AND existing.store_id = p_store_id
           AND existing.submitted_by_person_id = actor
           AND existing.target_type = p_target_type
           AND existing.target_id = p_target_id
           AND existing.title = v_title
           AND existing.description IS NOT DISTINCT FROM v_desc
           AND existing.video_sha256 = p_video_sha256
           AND existing.cover_sha256 IS NOT DISTINCT FROM p_cover_sha256
           AND existing.rights_reference = v_rights
           AND existing.creation_options = v_options THEN
            RETURN content.discovery_reel_json(existing, true);
        END IF;
        RETURN '409'::jsonb;
    END IF;

    IF NOT EXISTS (SELECT 1 FROM merchants.stores WHERE id = p_store_id) THEN
        RETURN '404'::jsonb;
    END IF;

    IF coalesce(p_publish, false) AND NOT content.reel_destination_eligible(p_store_id, p_target_type, p_target_id) THEN
        RETURN '409'::jsonb;
    END IF;

    INSERT INTO content.discovery_reels (
        request_id, creation_options, origin, store_id, target_type, target_id,
        title, description, video_data, video_sha256,
        cover_image, cover_sha256, rights_reference, rights_confirmed,
        status, sort_order, starts_at, ends_at,
        submitted_by_person_id, reviewed_by_person_id, reviewed_at,
        created_at, updated_at
    ) VALUES (
        p_request_id, v_options, 'operator', p_store_id, p_target_type, p_target_id,
        v_title, v_desc, p_video_data, p_video_sha256,
        p_cover_image, p_cover_sha256, v_rights, true,
        CASE WHEN coalesce(p_publish, false) THEN 'published' ELSE 'draft' END,
        v_sort, p_starts_at, p_ends_at,
        actor,
        CASE WHEN coalesce(p_publish, false) THEN actor ELSE NULL END,
        CASE WHEN coalesce(p_publish, false) THEN now_ts ELSE NULL END,
        now_ts, now_ts
    )
    RETURNING * INTO created;

    RETURN content.discovery_reel_json(created, true);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION content.operator_create_reel(subject uuid, p_request_id uuid, p_store_id bigint, p_target_type text, p_target_id bigint, p_title text, p_description text, p_video_data bytea, p_video_sha256 text, p_cover_image bytea, p_cover_sha256 text, p_rights_reference text, p_rights_confirmed boolean, p_sort_order integer, p_starts_at timestamp with time zone, p_ends_at timestamp with time zone, p_publish boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION content.operator_create_reel(subject uuid, p_request_id uuid, p_store_id bigint, p_target_type text, p_target_id bigint, p_title text, p_description text, p_video_data bytea, p_video_sha256 text, p_cover_image bytea, p_cover_sha256 text, p_rights_reference text, p_rights_confirmed boolean, p_sort_order integer, p_starts_at timestamp with time zone, p_ends_at timestamp with time zone, p_publish boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION content.operator_review_reel(subject uuid, p_reel_id bigint, p_expected_revision integer, p_action text, p_note text DEFAULT NULL, p_sort_order integer DEFAULT NULL, p_starts_at timestamp with time zone DEFAULT NULL, p_ends_at timestamp with time zone DEFAULT NULL) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    v_note text := NULLIF(btrim(coalesce(p_note, '')), '');
    r content.discovery_reels%ROWTYPE;
    next_status text;
    next_sort integer;
    next_starts timestamp with time zone;
    next_ends timestamp with time zone;
    now_ts timestamp with time zone := clock_timestamp();
BEGIN
    SELECT o.person_id INTO actor
    FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id AND o.state = 'active'
    WHERE l.provider_subject = subject
    FOR SHARE OF l, o;
    IF NOT FOUND THEN RETURN '403'::jsonb; END IF;

    IF p_reel_id IS NULL OR p_reel_id < 1
       OR p_expected_revision IS NULL OR p_expected_revision < 1
       OR p_action IS NULL OR p_action NOT IN ('publish', 'reject', 'take_down', 'update_placement')
       OR (p_action = 'reject' AND v_note IS NULL)
       OR (v_note IS NOT NULL AND (char_length(v_note) > 500 OR v_note ~ '[[:cntrl:]]'))
       OR (p_sort_order IS NOT NULL AND p_sort_order NOT BETWEEN 0 AND 10000) THEN
        RETURN '400'::jsonb;
    END IF;

    SELECT * INTO r FROM content.discovery_reels WHERE id = p_reel_id FOR UPDATE;
    IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
    IF r.revision <> p_expected_revision THEN RETURN '409'::jsonb; END IF;

    next_sort := coalesce(p_sort_order, r.sort_order);
    next_starts := CASE WHEN p_action = 'update_placement' THEN p_starts_at ELSE coalesce(p_starts_at, r.starts_at) END;
    next_ends := CASE WHEN p_action = 'update_placement' THEN p_ends_at ELSE coalesce(p_ends_at, r.ends_at) END;
    IF next_starts IS NOT NULL AND next_ends IS NOT NULL AND next_ends <= next_starts THEN
        RETURN '400'::jsonb;
    END IF;

    IF p_action = 'publish' THEN
        IF NOT content.reel_destination_eligible(r.store_id, r.target_type, r.target_id) THEN
            RETURN '409'::jsonb;
        END IF;
        next_status := 'published';
    ELSIF p_action = 'reject' THEN
        next_status := 'rejected';
    ELSIF p_action = 'take_down' THEN
        next_status := 'taken_down';
    ELSE
        next_status := r.status;
    END IF;

    UPDATE content.discovery_reels
    SET status = next_status,
        sort_order = next_sort,
        starts_at = next_starts,
        ends_at = next_ends,
        reviewed_by_person_id = actor,
        reviewed_at = now_ts,
        review_note = coalesce(v_note, review_note),
        revision = revision + 1,
        updated_at = now_ts
    WHERE id = r.id
    RETURNING * INTO r;

    RETURN content.discovery_reel_json(r, true);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION content.operator_review_reel(subject uuid, p_reel_id bigint, p_expected_revision integer, p_action text, p_note text, p_sort_order integer, p_starts_at timestamp with time zone, p_ends_at timestamp with time zone) FROM PUBLIC;
GRANT ALL ON FUNCTION content.operator_review_reel(subject uuid, p_reel_id bigint, p_expected_revision integer, p_action text, p_note text, p_sort_order integer, p_starts_at timestamp with time zone, p_ends_at timestamp with time zone) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION content.merchant_list_store_reels(subject uuid, p_store_id bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
BEGIN
    IF p_store_id IS NULL OR p_store_id < 1 THEN RETURN '400'::jsonb; END IF;
    actor := identity.lock_store_owner(subject, p_store_id);
    IF actor IS NULL THEN RETURN '403'::jsonb; END IF;

    RETURN coalesce((
        SELECT jsonb_agg(content.discovery_reel_json(r, true) ORDER BY r.created_at DESC, r.id DESC)
        FROM (
            SELECT * FROM content.discovery_reels
            WHERE store_id = p_store_id
            ORDER BY created_at DESC, id DESC
            LIMIT 50
        ) r
    ), '[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION content.merchant_list_store_reels(subject uuid, p_store_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION content.merchant_list_store_reels(subject uuid, p_store_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION content.merchant_submit_store_reel(subject uuid, p_store_id bigint, p_request_id uuid, p_target_type text, p_target_id bigint, p_title text, p_description text, p_video_data bytea, p_video_sha256 text, p_cover_image bytea, p_cover_sha256 text, p_rights_reference text, p_rights_confirmed boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    v_title text := btrim(coalesce(p_title, ''));
    v_desc text := NULLIF(btrim(coalesce(p_description, '')), '');
    v_rights text := btrim(coalesce(p_rights_reference, ''));
    existing content.discovery_reels%ROWTYPE;
    created content.discovery_reels%ROWTYPE;
    now_ts timestamp with time zone := clock_timestamp();
BEGIN
    IF p_store_id IS NULL OR p_store_id < 1 THEN RETURN '400'::jsonb; END IF;
    actor := identity.lock_store_owner(subject, p_store_id);
    IF actor IS NULL THEN RETURN '403'::jsonb; END IF;

    IF p_request_id IS NULL
       OR p_target_type IS NULL OR p_target_type NOT IN ('store', 'product', 'offer')
       OR p_target_id IS NULL OR p_target_id < 1
       OR (p_target_type = 'store' AND p_target_id <> p_store_id)
       OR char_length(v_title) NOT BETWEEN 2 AND 120 OR v_title ~ '[[:cntrl:]]'
       OR (v_desc IS NOT NULL AND (char_length(v_desc) > 500 OR v_desc ~ '[[:cntrl:]]'))
       OR p_video_data IS NULL OR octet_length(p_video_data) NOT BETWEEN 16 AND 5242880
       OR p_video_sha256 IS NULL OR p_video_sha256 !~ '^[0-9a-f]{64}$'
       OR ((p_cover_image IS NULL) <> (p_cover_sha256 IS NULL))
       OR (p_cover_image IS NOT NULL AND (octet_length(p_cover_image) NOT BETWEEN 16 AND 1500000 OR p_cover_sha256 !~ '^[0-9a-f]{64}$'))
       OR char_length(v_rights) NOT BETWEEN 2 AND 200 OR v_rights ~ '[[:cntrl:]]'
       OR p_rights_confirmed IS DISTINCT FROM true THEN
        RETURN '400'::jsonb;
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended('content.discovery_reel:' || p_request_id::text, 0));

    SELECT * INTO existing FROM content.discovery_reels WHERE request_id = p_request_id;
    IF FOUND THEN
        IF existing.origin = 'merchant'
           AND existing.store_id = p_store_id
           AND existing.submitted_by_person_id = actor
           AND existing.target_type = p_target_type
           AND existing.target_id = p_target_id
           AND existing.title = v_title
           AND existing.description IS NOT DISTINCT FROM v_desc
           AND existing.video_sha256 = p_video_sha256
           AND existing.cover_sha256 IS NOT DISTINCT FROM p_cover_sha256
           AND existing.rights_reference = v_rights THEN
            RETURN content.discovery_reel_json(existing, true);
        END IF;
        RETURN '409'::jsonb;
    END IF;

    -- A pending submission must already refer to this merchant's own Store.
    -- Publication separately checks current availability and Store visibility.
    IF (p_target_type = 'offer' AND NOT EXISTS (
            SELECT FROM catalog.store_items i WHERE i.id = p_target_id AND i.store_id = p_store_id
        )) OR (p_target_type = 'product' AND NOT EXISTS (
            SELECT FROM catalog.store_items i
            JOIN catalog.store_skus sk ON sk.id = i.sku_id AND sk.store_id = i.store_id
            JOIN catalog.variants v ON v.id = sk.variant_id
            WHERE v.product_id = p_target_id AND i.store_id = p_store_id
        )) THEN
        RETURN '409'::jsonb;
    END IF;

    INSERT INTO content.discovery_reels (
        request_id, origin, store_id, target_type, target_id,
        title, description, video_data, video_sha256,
        cover_image, cover_sha256, rights_reference, rights_confirmed,
        status, sort_order, submitted_by_person_id, created_at, updated_at
    ) VALUES (
        p_request_id, 'merchant', p_store_id, p_target_type, p_target_id,
        v_title, v_desc, p_video_data, p_video_sha256,
        p_cover_image, p_cover_sha256, v_rights, true,
        'pending_review', 100, actor, now_ts, now_ts
    )
    RETURNING * INTO created;

    RETURN content.discovery_reel_json(created, true);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION content.merchant_submit_store_reel(subject uuid, p_store_id bigint, p_request_id uuid, p_target_type text, p_target_id bigint, p_title text, p_description text, p_video_data bytea, p_video_sha256 text, p_cover_image bytea, p_cover_sha256 text, p_rights_reference text, p_rights_confirmed boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION content.merchant_submit_store_reel(subject uuid, p_store_id bigint, p_request_id uuid, p_target_type text, p_target_id bigint, p_title text, p_description text, p_video_data bytea, p_video_sha256 text, p_cover_image bytea, p_cover_sha256 text, p_rights_reference text, p_rights_confirmed boolean) TO scope_runtime;

-- +goose Down
DROP FUNCTION IF EXISTS content.merchant_submit_store_reel(uuid, bigint, uuid, text, bigint, text, text, bytea, text, bytea, text, text, boolean);
DROP FUNCTION IF EXISTS content.merchant_list_store_reels(uuid, bigint);
DROP FUNCTION IF EXISTS content.operator_review_reel(uuid, bigint, integer, text, text, integer, timestamp with time zone, timestamp with time zone);
DROP FUNCTION IF EXISTS content.operator_create_reel(uuid, uuid, bigint, text, bigint, text, text, bytea, text, bytea, text, text, boolean, integer, timestamp with time zone, timestamp with time zone, boolean);
DROP FUNCTION IF EXISTS content.operator_get_reel_media(uuid, bigint, text, text);
DROP FUNCTION IF EXISTS content.operator_list_reels(uuid, text, integer, bigint);
DROP FUNCTION IF EXISTS content.get_published_reel_media(bigint, text, text);
DROP FUNCTION IF EXISTS content.list_published_reels(integer);
DROP FUNCTION IF EXISTS content.discovery_reel_json(content.discovery_reels, boolean);
DROP FUNCTION IF EXISTS content.reel_destination_eligible(bigint, text, bigint);
DROP TABLE IF EXISTS content.discovery_reels;
