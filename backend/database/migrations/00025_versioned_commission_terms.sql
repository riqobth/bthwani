-- +goose Up
-- Initial supported agreement shape: synthetic wallet-funded commission on
-- the existing order total, platform collection and existing rounding.
-- No commercial approval, real-world activation or runtime authority is added.
CREATE EXTENSION IF NOT EXISTS btree_gist;

CREATE TABLE finance.store_agreement_versions (
    id uuid PRIMARY KEY,
    store_id bigint NOT NULL REFERENCES merchants.stores(id),
    currency text NOT NULL CHECK (currency ~ '^[A-Z]{3}$'),
    commission_bps integer NOT NULL CHECK (commission_bps BETWEEN 0 AND 5000),
    commission_basis text NOT NULL CHECK (commission_basis = 'order_total'),
    collector text NOT NULL CHECK (collector = 'platform'),
    payment_mode text NOT NULL CHECK (payment_mode = 'wallet'),
    rounding text NOT NULL CHECK (rounding = 'truncate_minor'),
    effective tstzrange NOT NULL CHECK (
        NOT isempty(effective) AND lower_inc(effective) AND NOT upper_inc(effective)
        AND NOT lower_inf(effective) AND NOT upper_inf(effective)
        AND isfinite(lower(effective)) AND isfinite(upper(effective))),
    scope text NOT NULL CHECK (scope = 'synthetic_preview'),
    recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    UNIQUE (id, store_id, currency, effective),
    UNIQUE (id, commission_bps)
);

-- These records are distinct evidence, not grants to existing operators.
-- Only the migration/fixture owner can write them in this candidate.
CREATE TABLE finance.agreement_consents (
    version_id uuid PRIMARY KEY REFERENCES finance.store_agreement_versions(id),
    person_id bigint NOT NULL REFERENCES identity.people(id),
    evidence_ref uuid NOT NULL UNIQUE,
    recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    UNIQUE (version_id, person_id)
);

CREATE TABLE finance.agreement_reviews (
    version_id uuid PRIMARY KEY,
    consenting_person_id bigint NOT NULL,
    reviewer_person_id bigint NOT NULL REFERENCES identity.people(id),
    evidence_ref uuid NOT NULL UNIQUE,
    recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    FOREIGN KEY (version_id, consenting_person_id)
        REFERENCES finance.agreement_consents(version_id, person_id),
    CHECK (reviewer_person_id <> consenting_person_id)
);

CREATE TABLE finance.agreement_activations (
    version_id uuid PRIMARY KEY REFERENCES finance.agreement_reviews(version_id),
    store_id bigint NOT NULL,
    currency text NOT NULL,
    effective tstzrange NOT NULL,
    activated_by bigint NOT NULL REFERENCES identity.people(id),
    evidence_ref uuid NOT NULL UNIQUE,
    recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    FOREIGN KEY (version_id, store_id, currency, effective)
        REFERENCES finance.store_agreement_versions(id, store_id, currency, effective),
    EXCLUDE USING gist (store_id WITH =, currency WITH =, effective WITH &&)
);

-- Append-only evidence. Changes to terms require a new version; ending an
-- activated agreement early is intentionally not exposed by this increment.
-- +goose StatementBegin
CREATE FUNCTION finance.preserve_agreement_evidence()
RETURNS trigger LANGUAGE plpgsql SET search_path = pg_catalog AS $$
BEGIN
    RAISE EXCEPTION 'Agreement evidence is append-only' USING ERRCODE = '23514';
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.preserve_agreement_evidence() FROM PUBLIC;
CREATE TRIGGER immutable_agreement_version BEFORE UPDATE OR DELETE ON finance.store_agreement_versions
    FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();
CREATE TRIGGER immutable_agreement_consent BEFORE UPDATE OR DELETE ON finance.agreement_consents
    FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();
CREATE TRIGGER immutable_agreement_review BEFORE UPDATE OR DELETE ON finance.agreement_reviews
    FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();
CREATE TRIGGER immutable_agreement_activation BEFORE UPDATE OR DELETE ON finance.agreement_activations
    FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();

ALTER TABLE finance.order_commission_terms
    ADD COLUMN agreement_version_id uuid,
    DROP CONSTRAINT order_commission_terms_source_check,
    ADD CONSTRAINT order_commission_terms_source_check CHECK (
        (source IN ('preview_configured', 'preview_default') AND agreement_version_id IS NULL)
        OR (source = 'preview_agreement' AND agreement_version_id IS NOT NULL)),
    ADD FOREIGN KEY (agreement_version_id) REFERENCES finance.agreement_activations(version_id),
    ADD FOREIGN KEY (agreement_version_id, commission_bps)
        REFERENCES finance.store_agreement_versions(id, commission_bps);

-- Existing preview remains unchanged for Store/currency pairs that have
-- never entered versioned scheduling. Once a schedule exists, a gap must
-- not silently fall back to a mutable preview rate. A single statement
-- resolves scope and eligibility using one snapshot and one capture time.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.capture_preview_order_terms(target_order bigint)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    captured timestamptz := clock_timestamp();
BEGIN
    INSERT INTO finance.order_commission_terms
        (order_id, commission_bps, source, captured_at, agreement_version_id)
    SELECT o.id, COALESCE(v.commission_bps, sc.commission_bps, 500),
           CASE WHEN v.id IS NOT NULL THEN 'preview_agreement'
                WHEN sc.store_id IS NOT NULL THEN 'preview_configured'
                ELSE 'preview_default' END,
           captured, v.id
    FROM commerce.orders o
    LEFT JOIN finance.store_commissions sc ON sc.store_id = o.store_id
    LEFT JOIN finance.agreement_activations a
        ON a.store_id = o.store_id AND a.currency = o.currency AND a.effective @> captured
    LEFT JOIN finance.store_agreement_versions v ON v.id = a.version_id
    WHERE o.id = target_order AND (
        v.id IS NOT NULL OR NOT EXISTS (
            SELECT FROM finance.agreement_activations scheduled
            WHERE scheduled.store_id = o.store_id AND scheduled.currency = o.currency
        )
    );
    IF NOT FOUND THEN
        RAISE EXCEPTION 'No eligible agreement terms' USING ERRCODE = 'BT001';
    END IF;
END;
$$;
-- +goose StatementEnd

-- The exception handler rolls back the entire order/reservation subtransaction
-- when agreement selection has no eligible terms.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.create_order(
    subject uuid,
    target_store bigint,
    request_key uuid,
    item_ids bigint[],
    quantities integer[]
)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    person bigint;
    existing_order RECORD;
    matched_count integer;
    currency_count integer;
    order_currency text;
    computed_total numeric;
    final_total bigint;
    result bigint;
BEGIN
    IF item_ids IS NULL OR quantities IS NULL OR
       cardinality(item_ids) < 1 OR cardinality(item_ids) > 50 OR
       cardinality(item_ids) <> cardinality(quantities) THEN
        RETURN -2;
    END IF;

    IF EXISTS (
        SELECT 1 FROM unnest(item_ids, quantities) AS r(item_id, qty)
        WHERE r.item_id IS NULL OR r.item_id < 1 OR r.item_id > 9007199254740991 OR
              r.qty IS NULL OR r.qty < 1 OR r.qty > 10000
    ) THEN
        RETURN -2;
    END IF;

    IF (SELECT count(DISTINCT x) FROM unnest(item_ids) AS x) <> cardinality(item_ids) THEN
        RETURN -2;
    END IF;

    SELECT l.person_id INTO person
    FROM identity.identity_links l
    JOIN identity.people p ON p.id = l.person_id
    WHERE l.provider_subject = subject
    FOR UPDATE OF p FOR SHARE OF l;
    IF NOT FOUND THEN RETURN -4; END IF;

    SELECT o.id, o.customer_person_id, o.store_id INTO existing_order
    FROM commerce.orders o
    WHERE o.request_id = request_key
    FOR SHARE;
    IF FOUND THEN
        IF existing_order.customer_person_id = person AND existing_order.store_id = target_store AND
           NOT EXISTS (
               SELECT 1 FROM (
                   SELECT item_id, quantity FROM commerce.order_items WHERE order_id = existing_order.id
               ) AS a
               FULL OUTER JOIN (
                   SELECT r.item_id, r.qty AS quantity FROM unnest(item_ids, quantities) AS r(item_id, qty)
               ) AS b
               ON a.item_id = b.item_id AND a.quantity = b.quantity
               WHERE a.item_id IS NULL OR b.item_id IS NULL
           )
        THEN
            RETURN existing_order.id;
        END IF;
        RETURN -1;
    END IF;

    PERFORM 1
    FROM merchants.store_drafts d
    JOIN merchants.store_owners so ON so.store_id = d.store_id
    JOIN merchants.merchants m ON m.id = so.merchant_id AND m.state = 'active'
    WHERE d.store_id = target_store AND d.stage = 'published'
    FOR SHARE OF d, m;
    IF NOT FOUND THEN RETURN 0; END IF;

    PERFORM i.id
    FROM catalog.store_items i
    JOIN unnest(item_ids) AS r(item_id) ON r.item_id = i.id
    WHERE i.store_id = target_store
    ORDER BY i.id
    FOR UPDATE OF i;

    SELECT count(*)::integer,
           count(DISTINCT i.currency)::integer,
           MIN(i.currency),
           COALESCE(SUM(i.price_minor::numeric * r.qty::numeric), 0)
    INTO matched_count, currency_count, order_currency, computed_total
    FROM unnest(item_ids, quantities) AS r(item_id, qty)
    JOIN catalog.store_items i ON i.id = r.item_id AND i.store_id = target_store
    WHERE i.available = true AND i.stock_qty >= r.qty;

    IF matched_count <> cardinality(item_ids) OR currency_count <> 1 OR
       computed_total < 1 OR computed_total > 9007199254740991 THEN
        RETURN -3;
    END IF;
    final_total := computed_total::bigint;

    UPDATE catalog.store_items i
    SET stock_qty = i.stock_qty - r.qty
    FROM unnest(item_ids, quantities) AS r(item_id, qty)
    WHERE i.id = r.item_id AND i.store_id = target_store;

    LOOP
        INSERT INTO commerce.orders (id, request_id, customer_person_id, store_id, status, currency, total_minor)
        VALUES (nextval('commerce.order_ids'), request_key, person, target_store, 'pending', order_currency, final_total)
        ON CONFLICT (id) DO NOTHING RETURNING id INTO result;
        EXIT WHEN FOUND;
    END LOOP;

    INSERT INTO commerce.order_items (order_id, item_id, title, unit, unit_price_minor, quantity, line_total_minor)
    SELECT result, i.id, i.title, i.unit, i.price_minor, r.qty, (i.price_minor::numeric * r.qty::numeric)::bigint
    FROM unnest(item_ids, quantities) AS r(item_id, qty)
    JOIN catalog.store_items i ON i.id = r.item_id AND i.store_id = target_store
    ORDER BY i.id;

    PERFORM finance.capture_preview_order_terms(result);
    RETURN result;
EXCEPTION WHEN SQLSTATE 'BT001' THEN
    RETURN -3;
WHEN unique_violation THEN
    RETURN -1;
END;
$$;
-- +goose StatementEnd
