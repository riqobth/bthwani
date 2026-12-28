-- The synthetic published offer has an approved GTIN. All changes roll back.
BEGIN;
INSERT INTO identity.identity_links(provider_subject,person_id)
 VALUES('00000000-0000-4000-8000-000000902002',902002);
INSERT INTO identity.store_access_grants(person_id,store_id) VALUES(902002,902002);
DO $test$
DECLARE merchant uuid:='00000000-0000-4000-8000-000000902002';
 other uuid:='00000000-0000-4000-8000-000000902003'; result jsonb;
BEGIN
 IF has_function_privilege('scope_runtime','catalog.offer_report_snapshot(bigint,boolean)','EXECUTE')
 THEN RAISE EXCEPTION 'Private identity projection is exposed'; END IF;
 result:=catalog.owner_barcode_label(merchant,902002,902002);
 IF result->>'storeId'<>'902002' OR result->>'itemId'<>'902002' OR result->>'gtin'<>'04006381333931'
  OR result#>>'{identity,productId}'<>'902003' OR result#>>'{identity,variantId}'<>'902004'
  OR result#>>'{identity,title}'<>'Synthetic item' OR result#>>'{identity,label}'<>'Unit'
  OR result#>>'{identity,unit}'<>'unit' OR catalog.owner_barcode_label(other,902002,902002)<>'404'::jsonb
  OR catalog.owner_barcode_label(merchant,902003,902002)<>'404'::jsonb
 THEN RAISE EXCEPTION 'Label identity or authorization failed: %',result; END IF;
 UPDATE catalog.variants SET gtin=NULL,label='New unit' WHERE id=902004;
 result:=catalog.owner_barcode_label(merchant,902002,902002);
 IF result->>'gtin'<>'' OR result#>>'{identity,label}'<>'New unit'
 THEN RAISE EXCEPTION 'Changed label was not read atomically: %',result; END IF;
 UPDATE identity.store_access_grants SET revoked_at=clock_timestamp() WHERE person_id=902002 AND store_id=902002;
 IF catalog.owner_barcode_label(merchant,902002,902002)<>'404'::jsonb
 THEN RAISE EXCEPTION 'Revoked Merchant could read label'; END IF;
END;
$test$;
ROLLBACK;
