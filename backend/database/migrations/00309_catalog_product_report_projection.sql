-- +goose Up
-- The catalogue owns both the public identity and the current identity of an offer.
-- A report retains the public facts seen at submission even if the offer is withdrawn.
-- +goose StatementBegin
CREATE FUNCTION catalog.offer_report_snapshot(target bigint, public_only boolean) RETURNS jsonb
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT jsonb_build_object('offerId',i.id,'storeId',i.store_id,'productId',p.id,'variantId',v.id,
  'productRevision',p.revision,'offerRevision',i.revision,'scopeStoreId',p.scope_store_id,'title',p.title,'label',v.label,'unit',i.unit)
 FROM catalog.store_items i JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
 JOIN catalog.variants v ON v.id=k.variant_id JOIN catalog.products p ON p.id=v.product_id
 WHERE i.id=target AND (NOT public_only OR catalog.offer_publicly_visible(i.id));
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.offer_report_snapshot(target bigint, public_only boolean) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION catalog.lock_reportable_offer(target bigint) RETURNS boolean
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE product bigint; variant bigint;
BEGIN
 -- Reuse the publication and inventory lock boundary. Product writers lock
 -- products before variants and offers. NOWAIT avoids reversing that order.
 IF NOT catalog.lock_orderable_offer(target) THEN RETURN false; END IF;
 SELECT v.id,v.product_id INTO variant,product FROM catalog.store_items i
 JOIN catalog.store_skus k ON k.id=i.sku_id JOIN catalog.variants v ON v.id=k.variant_id WHERE i.id=target;
 IF NOT FOUND THEN RETURN false; END IF;
 PERFORM id FROM catalog.products WHERE id=product FOR SHARE NOWAIT;
 PERFORM id FROM catalog.variants WHERE id=variant FOR SHARE NOWAIT;
 RETURN true;
EXCEPTION WHEN lock_not_available THEN RETURN false;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.lock_reportable_offer(target bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION catalog.lock_report_identity(target bigint) RETURNS boolean
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE product bigint; variant bigint;
BEGIN
 SELECT v.id,v.product_id INTO variant,product FROM catalog.store_items i
 JOIN catalog.store_skus k ON k.id=i.sku_id JOIN catalog.variants v ON v.id=k.variant_id WHERE i.id=target;
 IF NOT FOUND THEN RETURN true; END IF;
 PERFORM id FROM catalog.products WHERE id=product FOR SHARE NOWAIT;
 PERFORM id FROM catalog.variants WHERE id=variant FOR SHARE NOWAIT;
 PERFORM id FROM catalog.store_items WHERE id=target FOR SHARE NOWAIT;
 RETURN true;
EXCEPTION WHEN lock_not_available THEN RETURN false;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.lock_report_identity(target bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION catalog.offer_report_version(snapshot jsonb) RETURNS text
 LANGUAGE sql IMMUTABLE SET search_path TO 'pg_catalog' AS $$
 SELECT encode(sha256(convert_to(snapshot::text,'UTF8')),'hex');
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.offer_report_version(snapshot jsonb) FROM PUBLIC;
