-- Add one synthetic measured receipt through Inventory. Preserve subsequent edits on replay.
DO $$
DECLARE actor uuid; shop bigint; offer bigint; stock uuid; kind text; result jsonb;
BEGIN
 IF EXISTS(SELECT FROM inventory.measured_receipt_lots WHERE receipt_id='00000000-0000-4000-8000-00000000d091')
 THEN RETURN; END IF;
 SELECT provider_subject INTO STRICT actor FROM identity.identity_links WHERE person_id=1;
 SELECT store_id INTO STRICT shop FROM merchants.store_drafts WHERE original_name='مخبز التجربة';
 SELECT i.id,i.stock_id,v.kind INTO STRICT offer,stock,kind
 FROM catalog.store_items i JOIN inventory.variable_sale_units v ON v.stock_id=i.stock_id
 WHERE i.store_id=shop ORDER BY i.id LIMIT 1;
 result:=inventory.receive_measured_lot(actor,shop,offer,kind,
  '00000000-0000-4000-8000-00000000d091',stock,1000,'استلام تجريبي',
  'EXPIRY-DEMO',timezone('Asia/Aden',statement_timestamp())::date+3);
 IF jsonb_typeof(result) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Synthetic expiry receipt failed'; END IF;
END;
$$;
