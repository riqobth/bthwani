-- Prepare a traceable synthetic lot. The Merchant must explicitly stop its sale.
DO $$
DECLARE actor uuid; shop bigint; offer bigint; stock uuid; kind text; result jsonb;
BEGIN
 IF EXISTS(SELECT FROM inventory.measured_receipt_lots WHERE receipt_id='00000000-0000-4000-8000-00000000d092')
 THEN RETURN; END IF;
 SELECT provider_subject INTO STRICT actor FROM identity.identity_links WHERE person_id=1;
 SELECT store_id INTO STRICT shop FROM merchants.store_drafts WHERE original_name='مخبز التجربة';
 SELECT i.id,i.stock_id,v.kind INTO STRICT offer,stock,kind
 FROM catalog.store_items i JOIN inventory.variable_sale_units v ON v.stock_id=i.stock_id
 WHERE i.store_id=shop ORDER BY i.id LIMIT 1;
 result:=inventory.receive_measured_lot(actor,shop,offer,kind,
  '00000000-0000-4000-8000-00000000d092',stock,1000,'استلام دفعة السلامة التجريبية',
  'UNSAFE-DEMO',timezone('Asia/Aden',statement_timestamp())::date+30);
 IF jsonb_typeof(result) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Synthetic unsafe lot receipt failed'; END IF;
END;
$$;
