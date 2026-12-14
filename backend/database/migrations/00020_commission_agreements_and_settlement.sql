-- +goose Up
CREATE TABLE finance.store_commissions (
    store_id bigint PRIMARY KEY REFERENCES scope_probe.stores(id),
    commission_bps integer NOT NULL CHECK (commission_bps BETWEEN 0 AND 5000),
    updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE VIEW finance.operator_store_commissions AS
    SELECT s.id AS store_id, s.name AS store_name, COALESCE(sc.commission_bps, 500)::integer AS commission_bps
    FROM scope_probe.stores s
    LEFT JOIN finance.store_commissions sc ON sc.store_id = s.id;
GRANT SELECT ON finance.operator_store_commissions TO scope_runtime;

CREATE VIEW finance.operator_unsettled_orders AS
    SELECT o.id AS order_id, o.store_id, o.currency, o.total_minor, COALESCE(sc.commission_bps, 500)::integer AS commission_bps
    FROM commerce.orders o
    LEFT JOIN finance.store_commissions sc ON sc.store_id = o.store_id
    WHERE o.status = 'completed'
      AND EXISTS (SELECT 1 FROM finance.journal_entries je WHERE je.idempotency_key = 'order_hold:' || o.id::text)
      AND NOT EXISTS (SELECT 1 FROM finance.journal_entries je WHERE je.idempotency_key IN ('order_release:' || o.id::text, 'order_settle:' || o.id::text));
GRANT SELECT ON finance.operator_unsettled_orders TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.set_store_commission(operator_subject uuid, target_store bigint, bps integer)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    op_id bigint;
BEGIN
    SELECT o.id INTO op_id
    FROM scope_probe.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id
    WHERE l.provider_subject = operator_subject AND o.state = 'active'
    FOR SHARE OF o, l;
    IF NOT FOUND THEN RETURN -2; END IF;

    IF bps IS NULL OR bps < 0 OR bps > 5000 THEN
        RETURN -3;
    END IF;

    PERFORM 1 FROM scope_probe.stores WHERE id = target_store FOR KEY SHARE;
    IF NOT FOUND THEN RETURN 0; END IF;

    INSERT INTO finance.store_commissions (store_id, commission_bps, updated_at)
    VALUES (target_store, bps, now())
    ON CONFLICT (store_id) DO UPDATE
        SET commission_bps = EXCLUDED.commission_bps,
            updated_at = EXCLUDED.updated_at;
    RETURN target_store;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.set_store_commission(uuid,bigint,integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.set_store_commission(uuid,bigint,integer) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.settle_order_by_policy(operator_subject uuid, target_order bigint)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    op_id bigint;
    target_store bigint;
    bps integer;
BEGIN
    SELECT o.id INTO op_id
    FROM scope_probe.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id
    WHERE l.provider_subject = operator_subject AND o.state = 'active'
    FOR SHARE OF o, l;
    IF NOT FOUND THEN RETURN -2; END IF;

    SELECT ord.store_id INTO target_store
    FROM commerce.orders ord
    WHERE ord.id = target_order;
    IF NOT FOUND THEN RETURN 0; END IF;

    SELECT COALESCE(sc.commission_bps, 500)::integer INTO bps
    FROM scope_probe.stores s
    LEFT JOIN finance.store_commissions sc ON sc.store_id = s.id
    WHERE s.id = target_store;

    RETURN finance.settle_completed_order(operator_subject, target_store, target_order, bps);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.settle_order_by_policy(uuid,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.settle_order_by_policy(uuid,bigint) TO scope_runtime;
