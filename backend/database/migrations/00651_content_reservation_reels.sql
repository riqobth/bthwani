-- +goose Up
ALTER TABLE content.discovery_reels DROP CONSTRAINT discovery_reels_target_type_check, ADD CONSTRAINT discovery_reels_target_type_check CHECK (target_type IN ('store', 'product', 'offer', 'reservation_offer'));

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION content.reel_destination_eligible(p_store_id bigint, p_target_type text, p_target_id bigint) RETURNS boolean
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
        OR (p_target_type = 'reservation_offer' AND reservations.public_banner_offer_eligible(p_store_id, p_target_id))
    );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION content.reel_destination_eligible(p_store_id bigint, p_target_type text, p_target_id bigint) FROM PUBLIC;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION content.discovery_reel_json(r content.discovery_reels, include_review boolean) RETURNS jsonb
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
        'destinationEligible', content.reel_destination_eligible(r.store_id, r.target_type, r.target_id),
        'reservationOfferTitle', CASE WHEN r.target_type = 'reservation_offer' THEN (SELECT o.title FROM reservations.offers o WHERE o.id = r.target_id AND o.store_id = r.store_id) ELSE NULL END
    ) ELSE '{}'::jsonb END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION content.discovery_reel_json(r content.discovery_reels, include_review boolean) FROM PUBLIC;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION content.operator_create_reel(subject uuid, p_request_id uuid, p_store_id bigint, p_target_type text, p_target_id bigint, p_title text, p_description text, p_video_data bytea, p_video_sha256 text, p_cover_image bytea, p_cover_sha256 text, p_rights_reference text, p_rights_confirmed boolean, p_sort_order integer, p_starts_at timestamp with time zone, p_ends_at timestamp with time zone, p_publish boolean) RETURNS jsonb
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
       OR p_target_type IS NULL OR p_target_type NOT IN ('store', 'product', 'offer', 'reservation_offer')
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

-- +goose Down
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION content.reel_destination_eligible(p_store_id bigint, p_target_type text, p_target_id bigint) RETURNS boolean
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
CREATE OR REPLACE FUNCTION content.discovery_reel_json(r content.discovery_reels, include_review boolean) RETURNS jsonb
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
CREATE OR REPLACE FUNCTION content.operator_create_reel(subject uuid, p_request_id uuid, p_store_id bigint, p_target_type text, p_target_id bigint, p_title text, p_description text, p_video_data bytea, p_video_sha256 text, p_cover_image bytea, p_cover_sha256 text, p_rights_reference text, p_rights_confirmed boolean, p_sort_order integer, p_starts_at timestamp with time zone, p_ends_at timestamp with time zone, p_publish boolean) RETURNS jsonb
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
ALTER TABLE content.discovery_reels DROP CONSTRAINT discovery_reels_target_type_check, ADD CONSTRAINT discovery_reels_target_type_check CHECK (target_type IN ('store', 'product', 'offer'));
