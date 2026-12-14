-- +goose Up
-- A reservation or return must invalidate a Merchant's earlier stock snapshot.
-- catalog.update_item already increments the revision for explicit edits.
-- +goose StatementBegin
CREATE FUNCTION catalog.advance_stock_revision()
RETURNS trigger LANGUAGE plpgsql SET search_path = pg_catalog AS $$
BEGIN
    NEW.revision := OLD.revision + 1;
    RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.advance_stock_revision() FROM PUBLIC;
CREATE TRIGGER advance_stock_revision BEFORE UPDATE OF stock_qty ON catalog.store_items
FOR EACH ROW WHEN (OLD.stock_qty <> NEW.stock_qty AND OLD.revision = NEW.revision)
EXECUTE FUNCTION catalog.advance_stock_revision();

-- The caller holds the order lock through commit. A concurrent payment either
-- committed first or will observe a terminal order. Unpaid orders need no posting.
-- +goose StatementBegin
CREATE FUNCTION finance.release_if_held(subject uuid, target_order bigint)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
BEGIN
    IF EXISTS (SELECT FROM finance.journal_entries
               WHERE idempotency_key = 'order_hold:' || target_order::text) THEN
        IF COALESCE(finance.release_order_hold(subject, target_order), 0) <= 0 THEN
            RAISE EXCEPTION 'Order hold release failed';
        END IF;
    END IF;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.release_if_held(uuid,bigint) FROM PUBLIC;

-- Keep the existing locked state machines private. Only the combined operations
-- are callable by the runtime, including on a retry after a lost response.
ALTER FUNCTION commerce.cancel_customer_order(uuid,bigint,bigint) RENAME TO cancel_and_restock;
REVOKE EXECUTE ON FUNCTION commerce.cancel_and_restock(uuid,bigint,bigint) FROM scope_runtime;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.cancel_customer_order(subject uuid, target_order bigint, expected bigint)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    result bigint;
BEGIN
    result := commerce.cancel_and_restock(subject, target_order, expected);
    IF result > 0 THEN
        PERFORM finance.release_if_held(subject, target_order);
    END IF;
    RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.cancel_customer_order(uuid,bigint,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION commerce.cancel_customer_order(uuid,bigint,bigint) TO scope_runtime;

ALTER FUNCTION commerce.transition_store_order(uuid,bigint,bigint,bigint,text) RENAME TO apply_store_transition;
REVOKE EXECUTE ON FUNCTION commerce.apply_store_transition(uuid,bigint,bigint,bigint,text) FROM scope_runtime;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.transition_store_order(subject uuid, target_store bigint, target_order bigint, expected bigint, action text)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    result bigint;
BEGIN
    result := commerce.apply_store_transition(subject, target_store, target_order, expected, action);
    IF result > 0 AND action = 'reject' THEN
        PERFORM finance.release_if_held(subject, target_order);
    END IF;
    RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.transition_store_order(uuid,bigint,bigint,bigint,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION commerce.transition_store_order(uuid,bigint,bigint,bigint,text) TO scope_runtime;
