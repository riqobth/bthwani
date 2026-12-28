-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION catalog.owner_barcode_label(subject uuid,target_store bigint,target_item bigint) RETURNS jsonb
 LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE code text; snapshot jsonb;
BEGIN
 -- The existing GTIN lookup owns Store authorization and effective identifiers.
 code:=catalog.owner_gtin(subject,target_store,target_item);
 IF code IS NULL THEN RETURN '404'::jsonb; END IF;
 snapshot:=catalog.offer_report_snapshot(target_item,false);
 IF snapshot IS NULL OR (snapshot->>'storeId')::bigint<>target_store THEN RETURN '404'::jsonb; END IF;
 RETURN jsonb_build_object('storeId',target_store,'itemId',target_item,'gtin',code,
  'identity',jsonb_build_object('productId',snapshot->'productId','variantId',snapshot->'variantId',
   'title',snapshot->'title','label',snapshot->'label','unit',snapshot->'unit'));
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.owner_barcode_label(subject uuid,target_store bigint,target_item bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.owner_barcode_label(subject uuid,target_store bigint,target_item bigint) TO scope_runtime;
