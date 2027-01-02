-- +goose Up
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION merchants.store_ownership_receipt(t merchants.store_ownership_transfers) RETURNS jsonb
 LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $$
 SELECT jsonb_build_object('fromVerificationRef',NULL,'fromConsentRef',NULL,'toVerificationRef',NULL,
  'toConsentRef',NULL,'obligationsReviewRef',NULL,'operatorConfirmed',NULL,'obligationsSnapshot',NULL) || t.evidence || jsonb_build_object('requestId',t.request_id,
  'storeId',t.store_id,'fromMerchantId',t.from_merchant_id,'toMerchantId',t.to_merchant_id,
  'revision',t.revision::text,'actorPersonId',t.actor_person_id,'recordedAt',t.recorded_at,'reason',t.reason);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.store_ownership_receipt(t merchants.store_ownership_transfers) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION merchants.transfer_obligations_preview(subject uuid,target_store bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE owner_id bigint; snapshot jsonb;
BEGIN
 IF merchants.operator_transfer_actor(subject) IS NULL THEN RETURN '403'::jsonb; END IF;
 SELECT merchant_id INTO owner_id FROM merchants.store_owners WHERE store_id=target_store FOR SHARE;
 IF NOT FOUND OR NOT EXISTS(SELECT FROM merchants.published_stores WHERE id=target_store) THEN RETURN '404'::jsonb; END IF;
 snapshot:=finance.store_transfer_obligations(target_store,owner_id);
 RETURN jsonb_build_object('storeId',target_store,'revision',finance.store_ownership_generation(target_store)::text,
  'obligationsSnapshot',snapshot::text);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.transfer_obligations_preview(subject uuid,target_store bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.transfer_obligations_preview(subject uuid,target_store bigint) TO scope_runtime;
