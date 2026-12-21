-- +goose Up
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION logistics.operator_update_parcel(
    target_id bigint, expected_revision bigint, next_status text,
    q_minor bigint, q_currency text, note text
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    existing logistics.parcel_requests;
    norm_currency text := nullif(upper(btrim(q_currency)), '');
    norm_note text := btrim(coalesce(note, ''));
BEGIN
    IF next_status IS NULL OR next_status NOT IN ('quoted', 'cancelled') THEN
        RAISE EXCEPTION 'invalid operator parcel action' USING ERRCODE = '22023';
    END IF;
    IF char_length(norm_note) > 240 OR norm_note ~ '[[:cntrl:]]'
       OR (q_minor IS NULL) <> (norm_currency IS NULL)
       OR (q_minor IS NOT NULL AND (q_minor < 0 OR norm_currency !~ '^[A-Z]{3}$'))
       OR (next_status = 'quoted' AND q_minor IS NULL) THEN
        RAISE EXCEPTION 'invalid parcel quote or note' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO existing FROM logistics.parcel_requests WHERE id = target_id FOR UPDATE;
    IF NOT FOUND THEN
        RETURN NULL;
    END IF;
    IF expected_revision IS NULL OR existing.revision <> expected_revision
       OR existing.status NOT IN ('requested', 'quoted') OR existing.captain_person_id IS NOT NULL THEN
        RAISE EXCEPTION 'parcel revision or custody conflict' USING ERRCODE = '40001';
    END IF;
    IF next_status = 'cancelled' AND q_minor IS NOT NULL
       AND (q_minor IS DISTINCT FROM existing.quote_minor OR norm_currency IS DISTINCT FROM existing.quote_currency) THEN
        RAISE EXCEPTION 'cancellation cannot change quote' USING ERRCODE = '22023';
    END IF;
    UPDATE logistics.parcel_requests
    SET status = next_status,
        quote_minor = CASE WHEN next_status = 'quoted' THEN q_minor ELSE existing.quote_minor END,
        quote_currency = CASE WHEN next_status = 'quoted' THEN norm_currency ELSE existing.quote_currency END,
        operator_note = norm_note, revision = revision + 1, updated_at = clock_timestamp()
    WHERE id = target_id RETURNING * INTO existing;
    RETURN logistics.parcel_json(existing);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION logistics.captain_list_parcels(subject uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    cap_id bigint;
BEGIN
    SELECT c.person_id INTO cap_id
    FROM identity.identity_links l
    JOIN fulfillment.captains c ON c.person_id = l.person_id AND c.active
    WHERE l.provider_subject = subject;
    IF cap_id IS NULL THEN
        RETURN NULL;
    END IF;
    RETURN coalesce((
        SELECT jsonb_agg(logistics.parcel_json(p) ORDER BY p.id DESC)
        FROM logistics.parcel_requests p
        WHERE (p.status = 'quoted' AND p.quote_minor IS NOT NULL AND p.captain_person_id IS NULL)
           OR p.captain_person_id = cap_id
    ), '[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.captain_list_parcels(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION logistics.captain_list_parcels(uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION logistics.captain_transition_parcel(
    subject uuid,
    target_id bigint,
    expected_revision bigint,
    action text
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    cap_id bigint;
    existing logistics.parcel_requests;
BEGIN
    SELECT c.person_id INTO cap_id
    FROM identity.identity_links l
    JOIN fulfillment.captains c ON c.person_id = l.person_id AND c.active
    WHERE l.provider_subject = subject;
    IF cap_id IS NULL THEN
        RAISE EXCEPTION 'captain role required' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO existing FROM logistics.parcel_requests WHERE id = target_id FOR UPDATE;
    IF NOT FOUND THEN
        RETURN NULL;
    END IF;
    IF existing.revision <> expected_revision THEN
        RAISE EXCEPTION 'parcel revision conflict' USING ERRCODE = '40001';
    END IF;
    IF action = 'accept'
       AND existing.status = 'quoted' AND existing.quote_minor IS NOT NULL
       AND existing.captain_person_id IS NULL THEN
        UPDATE logistics.parcel_requests
        SET status = 'accepted',
            captain_person_id = cap_id,
            revision = revision + 1,
            updated_at = clock_timestamp()
        WHERE id = target_id
        RETURNING * INTO existing;
    ELSIF action = 'pickup'
          AND existing.status = 'accepted'
          AND existing.captain_person_id = cap_id THEN
        UPDATE logistics.parcel_requests
        SET status = 'in_transit',
            revision = revision + 1,
            updated_at = clock_timestamp()
        WHERE id = target_id
        RETURNING * INTO existing;
    ELSIF action = 'deliver'
          AND existing.status = 'in_transit'
          AND existing.captain_person_id = cap_id THEN
        UPDATE logistics.parcel_requests
        SET status = 'delivered',
            revision = revision + 1,
            updated_at = clock_timestamp()
        WHERE id = target_id
        RETURNING * INTO existing;
    ELSE
        RAISE EXCEPTION 'invalid parcel transition' USING ERRCODE = '22023';
    END IF;
    RETURN logistics.parcel_json(existing);
END;
$$;
-- +goose StatementEnd

-- +goose Down
-- Forward recovery preserves custody boundaries and parcel history.
