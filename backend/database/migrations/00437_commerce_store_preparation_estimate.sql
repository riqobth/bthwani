-- +goose Up
CREATE TABLE commerce.order_store_preparation_estimates (
 order_id bigint PRIMARY KEY REFERENCES commerce.orders(id),
 revision bigint NOT NULL CHECK(revision BETWEEN 0 AND 9007199254740991),
 minutes integer CHECK(minutes>0),
 CHECK(revision>0 OR minutes IS NULL)
);
-- +goose StatementBegin
CREATE FUNCTION commerce.capture_store_preparation_estimate() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE estimate jsonb;
BEGIN
 estimate:=merchants.checkout_store_preparation_estimate(NEW.store_id);
 INSERT INTO commerce.order_store_preparation_estimates(order_id,revision,minutes)
 VALUES(NEW.id,(estimate->>'revision')::bigint,(estimate->>'minutes')::integer);
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.capture_store_preparation_estimate() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION commerce.preserve_order_store_preparation_estimate() RETURNS trigger
 LANGUAGE plpgsql SET search_path TO 'pg_catalog' AS $$
BEGIN
 RAISE EXCEPTION 'Order preparation estimate is immutable' USING ERRCODE='23514';
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.preserve_order_store_preparation_estimate() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION commerce.read_order_store_preparation_estimate(subject uuid,order_id bigint) RETURNS jsonb
 LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE v commerce.order_store_preparation_estimates%ROWTYPE;
BEGIN
 -- Use exactly the existing customer and Store order read permissions.
 IF NOT EXISTS(SELECT FROM commerce.customer_orders o WHERE o.provider_subject=subject AND o.id=order_id)
  AND NOT EXISTS(SELECT FROM commerce.store_orders o WHERE o.provider_subject=subject AND o.id=order_id)
 THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO v FROM commerce.order_store_preparation_estimates e
 WHERE e.order_id=read_order_store_preparation_estimate.order_id;
 IF NOT FOUND THEN RETURN NULL; END IF;
 RETURN jsonb_build_object('orderId',order_id,'revision',v.revision::text,'minutes',v.minutes);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.read_order_store_preparation_estimate(subject uuid,order_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.read_order_store_preparation_estimate(subject uuid,order_id bigint) TO scope_runtime;
