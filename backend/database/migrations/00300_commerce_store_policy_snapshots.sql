-- +goose Up
CREATE TABLE commerce.order_store_policy_snapshots (
 order_id bigint PRIMARY KEY REFERENCES commerce.orders(id),
 policies jsonb NOT NULL CHECK(jsonb_typeof(policies)='array' AND jsonb_array_length(policies)<=4)
);
-- +goose StatementBegin
CREATE FUNCTION commerce.capture_store_policies() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 INSERT INTO commerce.order_store_policy_snapshots(order_id,policies)
 VALUES(NEW.id,content.lock_store_order_policies(NEW.store_id));
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.capture_store_policies() FROM PUBLIC;
-- Internal read contract for other domains that refer to an order's captured policy.
-- Callers must authorize the order before using this private function.
-- +goose StatementBegin
CREATE FUNCTION commerce.order_store_policy(target_order bigint,policy_kind text) RETURNS jsonb
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT p FROM commerce.order_store_policy_snapshots s,
  LATERAL jsonb_array_elements(s.policies) p
 WHERE s.order_id=target_order AND p->>'kind'=policy_kind;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.order_store_policy(target_order bigint,policy_kind text) FROM PUBLIC;
-- Historical orders without a snapshot remain without one.
-- +goose StatementBegin
CREATE FUNCTION commerce.customer_order_store_policies(subject uuid,target bigint) RETURNS jsonb
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT p.policies FROM commerce.order_store_policy_snapshots p
 JOIN commerce.orders o ON o.id=p.order_id
 JOIN identity.identity_links l ON l.person_id=o.customer_person_id
 WHERE l.provider_subject=subject AND o.id=target;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.customer_order_store_policies(subject uuid,target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.customer_order_store_policies(subject uuid,target bigint) TO scope_runtime;
