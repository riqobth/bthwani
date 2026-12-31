-- +goose Up
-- Reservation lifecycle notifications derived from committed reservation state changes.
-- Exposes no customer phone or contact name.
CREATE TABLE notifications.reservation_events (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY CHECK (id <= 9007199254740991),
    reservation_id bigint NOT NULL REFERENCES reservations.reservations(id) ON DELETE CASCADE,
    store_id bigint NOT NULL,
    recipient_role text NOT NULL CHECK (recipient_role IN ('customer', 'merchant')),
    kind text NOT NULL CHECK (kind IN ('requested', 'confirmed', 'declined', 'cancelled')),
    created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE INDEX reservation_events_store_idx
    ON notifications.reservation_events (recipient_role, store_id, id DESC);
CREATE INDEX reservation_events_reservation_idx
    ON notifications.reservation_events (recipient_role, reservation_id, id DESC);

CREATE TABLE notifications.reservation_event_reads (
    event_id bigint NOT NULL REFERENCES notifications.reservation_events(id) ON DELETE CASCADE,
    person_id bigint NOT NULL REFERENCES identity.people(id),
    read_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    PRIMARY KEY (event_id, person_id)
);

REVOKE ALL ON TABLE notifications.reservation_events FROM PUBLIC;
REVOKE ALL ON TABLE notifications.reservation_event_reads FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION notifications.record_reservation_event(target_reservation bigint, target_store bigint, role_name text, event_kind text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
    IF target_reservation IS NULL OR target_store IS NULL
       OR role_name NOT IN ('customer', 'merchant')
       OR event_kind NOT IN ('requested', 'confirmed', 'declined', 'cancelled') THEN
        RETURN;
    END IF;
    INSERT INTO notifications.reservation_events (reservation_id, store_id, recipient_role, kind)
    VALUES (target_reservation, target_store, role_name, event_kind);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.record_reservation_event(target_reservation bigint, target_store bigint, role_name text, event_kind text) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION notifications.on_reservation_state_change() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE
    customer_changed boolean;
BEGIN
    IF TG_OP = 'INSERT' THEN
        PERFORM notifications.record_reservation_event(NEW.id, NEW.store_id, 'merchant', 'requested');
        RETURN NEW;
    END IF;
    IF NEW.state IS NOT DISTINCT FROM OLD.state THEN
        RETURN NEW;
    END IF;
    IF NEW.state IN ('confirmed', 'declined') THEN
        PERFORM notifications.record_reservation_event(NEW.id, NEW.store_id, 'customer', NEW.state);
    ELSIF NEW.state = 'cancelled' THEN
        SELECT EXISTS (
            SELECT 1 FROM identity.identity_links l
            WHERE l.provider_subject = NEW.changed_by AND l.person_id = NEW.customer_person_id
        ) INTO customer_changed;
        PERFORM notifications.record_reservation_event(
            NEW.id,
            NEW.store_id,
            CASE WHEN customer_changed THEN 'merchant' ELSE 'customer' END,
            'cancelled'
        );
    END IF;
    RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.on_reservation_state_change() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION notifications.reservation_event_json(e notifications.reservation_events, actor bigint) RETURNS jsonb
    LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $$
    SELECT jsonb_build_object(
        'id', e.id,
        'reservationId', e.reservation_id,
        'storeId', e.store_id,
        'offerId', r.offer_id,
        'offerTitle', r.offer_title,
        'storeName', r.store_name,
        'kind', e.kind,
        'createdAt', e.created_at,
        'read', EXISTS (
            SELECT 1 FROM notifications.reservation_event_reads x
            WHERE x.event_id = e.id AND x.person_id = actor
        )
    )
    FROM reservations.reservations r
    WHERE r.id = e.reservation_id;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.reservation_event_json(e notifications.reservation_events, actor bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION notifications.reservation_event_history(subject uuid, target_store bigint, before_id bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE
    actor bigint;
    result jsonb;
BEGIN
    IF (target_store IS NOT NULL AND target_store NOT BETWEEN 1 AND 9007199254740991)
       OR (before_id IS NOT NULL AND before_id NOT BETWEEN 1 AND 9007199254740991) THEN
        RETURN '400'::jsonb;
    END IF;
    IF target_store IS NULL THEN
        SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject = subject FOR SHARE;
    ELSE
        actor := reservations.store_actor(subject, target_store);
    END IF;
    IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
    WITH page AS MATERIALIZED (
        SELECT e AS item, e.id
        FROM notifications.reservation_events e
        JOIN reservations.reservations r ON r.id = e.reservation_id
        WHERE (before_id IS NULL OR e.id < before_id)
          AND (
              (target_store IS NULL AND e.recipient_role = 'customer' AND r.customer_person_id = actor)
              OR (target_store IS NOT NULL AND e.recipient_role = 'merchant' AND e.store_id = target_store)
          )
        ORDER BY e.id DESC
        LIMIT 21
    )
    SELECT jsonb_build_object(
        'items', coalesce((
            SELECT jsonb_agg(notifications.reservation_event_json(p.item, actor) ORDER BY p.id DESC)
            FROM (SELECT * FROM page ORDER BY id DESC LIMIT 20) p
        ), '[]'::jsonb),
        'more', (SELECT count(*) > 20 FROM page)
    ) INTO result;
    RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.reservation_event_history(subject uuid, target_store bigint, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.reservation_event_history(subject uuid, target_store bigint, before_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION notifications.read_reservation_event(subject uuid, target_store bigint, target bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE
    actor bigint;
    e notifications.reservation_events%ROWTYPE;
BEGIN
    IF target IS NULL OR target NOT BETWEEN 1 AND 9007199254740991
       OR (target_store IS NOT NULL AND target_store NOT BETWEEN 1 AND 9007199254740991) THEN
        RETURN '400'::jsonb;
    END IF;
    IF target_store IS NULL THEN
        SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject = subject FOR SHARE;
    ELSE
        actor := reservations.store_actor(subject, target_store);
    END IF;
    IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
    SELECT e0.* INTO e
    FROM notifications.reservation_events e0
    JOIN reservations.reservations r ON r.id = e0.reservation_id
    WHERE e0.id = target
      AND (
          (target_store IS NULL AND e0.recipient_role = 'customer' AND r.customer_person_id = actor)
          OR (target_store IS NOT NULL AND e0.recipient_role = 'merchant' AND e0.store_id = target_store)
      );
    IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
    INSERT INTO notifications.reservation_event_reads (event_id, person_id)
    VALUES (e.id, actor)
    ON CONFLICT DO NOTHING;
    RETURN notifications.reservation_event_json(e, actor);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.read_reservation_event(subject uuid, target_store bigint, target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.read_reservation_event(subject uuid, target_store bigint, target bigint) TO scope_runtime;
