-- +goose Up
-- A pickup in progress during upgrade gets the same proof requirement.
ALTER TABLE fulfillment.deliveries ADD COLUMN handoff_code text,
    ADD COLUMN retry_after timestamptz;
UPDATE fulfillment.deliveries SET handoff_code = left(gen_random_uuid()::text,8)
WHERE stage = 'picked_up';
ALTER TABLE fulfillment.deliveries ADD CONSTRAINT handoff_only_in_custody
    CHECK ((stage = 'picked_up') = (handoff_code IS NOT NULL));

-- +goose StatementBegin
CREATE FUNCTION fulfillment.rotate_proof() RETURNS trigger
LANGUAGE plpgsql SET search_path = pg_catalog AS $$
BEGIN
    NEW.handoff_code := CASE WHEN NEW.stage = 'picked_up' THEN left(gen_random_uuid()::text,8) END;
    NEW.retry_after := NULL;
    RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.rotate_proof() FROM PUBLIC;
CREATE TRIGGER rotate_proof BEFORE UPDATE OF stage ON fulfillment.deliveries
FOR EACH ROW WHEN (OLD.stage <> NEW.stage) EXECUTE FUNCTION fulfillment.rotate_proof();

-- Only the current Captain can read a code. The completed event retains
-- actor and time, never the code.
CREATE VIEW fulfillment.captain_board AS
    SELECT t.provider_subject,t.order_id,t.store_id,t.stage,t.revision,
           coalesce(d.handoff_code,'') AS handoff_code
    FROM fulfillment.captain_tasks t JOIN fulfillment.deliveries d ON d.order_id=t.order_id;
GRANT SELECT ON fulfillment.captain_board TO scope_runtime;

REVOKE EXECUTE ON FUNCTION fulfillment.transition(uuid,bigint,bigint,text,bigint) FROM scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION fulfillment.act(subject uuid, target_order bigint, expected bigint, action text, proof text)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    task fulfillment.deliveries%ROWTYPE;
BEGIN
    IF action = 'receive' THEN
        PERFORM 1 FROM commerce.orders o JOIN scope_probe.identity_links l ON l.person_id=o.customer_person_id
        WHERE o.id=target_order AND l.provider_subject=subject FOR UPDATE OF o FOR SHARE OF l;
        IF NOT FOUND THEN RETURN 0; END IF;
        SELECT * INTO task FROM fulfillment.deliveries WHERE order_id=target_order;
        -- A retry after commit is handled by the existing actor/revision event.
        IF task.stage = 'picked_up' THEN
            IF task.retry_after > clock_timestamp() THEN RETURN -1; END IF;
            IF task.handoff_code IS DISTINCT FROM proof THEN
                UPDATE fulfillment.deliveries SET retry_after=clock_timestamp()+interval '3 seconds'
                WHERE order_id=target_order;
                RETURN -1;
            END IF;
        END IF;
    END IF;
    RETURN fulfillment.transition(subject,target_order,expected,action,NULL);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.act(uuid,bigint,bigint,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION fulfillment.act(uuid,bigint,bigint,text,text) TO scope_runtime;
