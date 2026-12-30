-- +goose Up
-- Read the policy captured at order creation. This grants no cancellation authority.
-- +goose StatementBegin
CREATE FUNCTION commerce.operator_order_cancellation_policy(subject uuid,target bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE p commerce.order_cancellation_policies; captured bigint;
BEGIN
 IF commerce.order_cancellation_policy_actor(subject) IS NULL THEN RETURN '404'::jsonb; END IF;
 IF target IS NULL OR target NOT BETWEEN 1 AND 9007199254740991 THEN RETURN '400'::jsonb; END IF;
 IF NOT EXISTS(SELECT FROM commerce.orders WHERE id=target) THEN RETURN '404'::jsonb; END IF;
 SELECT s.policy_version INTO captured FROM commerce.order_cancellation_snapshots s WHERE s.order_id=target;
 IF captured IS NOT NULL THEN
  SELECT * INTO STRICT p FROM commerce.order_cancellation_policies WHERE version=captured;
 END IF;
 RETURN jsonb_build_object('orderId',target,'policy',commerce.order_cancellation_policy_json(p));
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.operator_order_cancellation_policy(subject uuid,target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.operator_order_cancellation_policy(subject uuid,target bigint) TO scope_runtime;
