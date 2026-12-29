-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION catalog.store_offer_readiness(subject uuid,target bigint) RETURNS jsonb
 LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE enabled boolean; saleable boolean; orderable boolean;
BEGIN
 IF NOT catalog.store_access(subject,target) THEN RETURN NULL; END IF;
 SELECT EXISTS(SELECT FROM catalog.store_items WHERE store_id=target AND available),
  EXISTS(SELECT FROM catalog.store_items WHERE store_id=target AND available AND catalog.offer_in_stock(id))
 INTO enabled,saleable;
 SELECT CASE WHEN saleable THEN EXISTS(
  SELECT FROM catalog.store_items WHERE store_id=target AND available AND catalog.offer_orderable(id)
 ) ELSE false END INTO orderable;
 RETURN jsonb_build_object('enabled',enabled,'saleable',saleable,'orderable',orderable);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.store_offer_readiness(subject uuid,target bigint) FROM PUBLIC;
