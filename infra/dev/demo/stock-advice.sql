-- Prepare a confirmed internal transfer without changing later Merchant edits.
DO $$
DECLARE actor uuid; shop bigint; offer bigint; root uuid; area bigint; result jsonb;
 branch uuid:='00000000-0000-4000-8000-00000000d094';
 shipment uuid:='00000000-0000-4000-8000-00000000d095';
BEGIN
 IF EXISTS(SELECT FROM inventory.stock_shipments WHERE id=shipment) THEN RETURN; END IF;
 SELECT provider_subject INTO STRICT actor FROM identity.identity_links WHERE person_id=1;
 SELECT store_id INTO STRICT shop FROM merchants.store_drafts WHERE original_name='مخبز التجربة';
 SELECT i.id,i.stock_id INTO STRICT offer,root FROM catalog.store_items i
  WHERE i.store_id=shop AND NOT inventory.is_variable_offer(shop,i.id) ORDER BY i.id LIMIT 1;
 SELECT service_area_id INTO STRICT area FROM merchants.store_service_areas WHERE store_id=shop ORDER BY service_area_id LIMIT 1;
 result:=merchants.save_pickup_branch(actor,shop,branch,0,'فرع تقدير المخزون','عنوان تجريبي لتقدير المخزون',area,true,false);
 IF jsonb_typeof(result) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Synthetic advice branch failed: %',result; END IF;
 result:=inventory.record_stock_shipment_lot(actor,shop,offer,shipment,NULL,root,branch,'dispatch',2,'ADVICE-DEMO',NULL,false);
 IF jsonb_typeof(result) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Synthetic advice dispatch failed: %',result; END IF;
END;
$$;
