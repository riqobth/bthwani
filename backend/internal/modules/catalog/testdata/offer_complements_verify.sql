BEGIN;
SET LOCAL session_replication_role=replica;
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES('00000000-0000-4000-8000-000000902002',902002);
INSERT INTO identity.store_access_grants(person_id,store_id) VALUES(902002,902002);
INSERT INTO catalog.product_categories(id,name_ar,name_en,aliases) OVERRIDING SYSTEM VALUE
 VALUES(902010,'فئة اختبار','Test',ARRAY[]::text[]);
UPDATE catalog.products SET category_id=902010 WHERE id=902003;
INSERT INTO catalog.products(id,title,scope_store_id,category_id) OVERRIDING SYSTEM VALUE
 VALUES(902011,'منتج مكمل',902002,902010),(902012,'منتج آخر',902002,902010);
INSERT INTO catalog.variants(id,product_id,label) OVERRIDING SYSTEM VALUE
 VALUES(902011,902011,'وحدة'),(902012,902012,'وحدة');
INSERT INTO catalog.store_skus(id,variant_id,store_id)
 SELECT ('00000000-0000-4000-8000-000000'||n)::uuid,n,902002 FROM generate_series(902011,902012) n;
INSERT INTO inventory.stock(id,sku_id,unit,available_qty)
 SELECT ('00000000-0000-4000-8000-000000'||(n+100))::uuid,
 ('00000000-0000-4000-8000-000000'||n)::uuid,'unit',10 FROM generate_series(902011,902012) n;
INSERT INTO catalog.store_items(id,store_id,request_id,unit,price_minor,currency,sku_id,stock_id)
 SELECT n,902002,('00000000-0000-4000-8000-000000'||n)::uuid,'unit',100,'USD',
 ('00000000-0000-4000-8000-000000'||n)::uuid,
 ('00000000-0000-4000-8000-000000'||(n+100))::uuid FROM generate_series(902011,902012) n;
SET LOCAL session_replication_role=origin;
DO $$
DECLARE owner_id uuid:='00000000-0000-4000-8000-000000902002'; rev bigint; next bigint; result jsonb;
BEGIN
 SELECT revision INTO STRICT rev FROM catalog.store_items WHERE id=902002;
 IF catalog.set_offer_complements('00000000-0000-4000-8000-000000902003',902002,902002,rev,ARRAY[902011::bigint])<>0 OR
  catalog.set_offer_complements(owner_id,902002,902002,rev,ARRAY[902002::bigint])<>-2 OR
  catalog.set_offer_complements(owner_id,902002,902002,rev,ARRAY[999999::bigint])<>-2 OR
  catalog.set_offer_complements(owner_id,902002,902002,rev,ARRAY[902011::bigint,902011::bigint])<>-2 THEN
  RAISE EXCEPTION 'Complement authorization or validation failed'; END IF;
 result:=catalog.public_offer_complements(902002,902002);
 IF jsonb_array_length(result)<>2 THEN RAISE EXCEPTION 'Category fallback failed: %',result; END IF;
 next:=catalog.set_offer_complements(owner_id,902002,902002,rev,ARRAY[902012::bigint]);
 IF next<>rev+1 OR catalog.set_offer_complements(owner_id,902002,902002,rev,ARRAY[902012::bigint])<>next OR
  catalog.set_offer_complements(owner_id,902002,902002,rev,ARRAY[902011::bigint])<>-1 THEN
  RAISE EXCEPTION 'Complement revision or replay failed'; END IF;
 result:=catalog.public_offer_complements(902002,902002);
 IF jsonb_array_length(result)<>1 OR result#>>'{0,offer,id}'<>'902012' THEN
  RAISE EXCEPTION 'Selected complement projection failed: %',result; END IF;
 UPDATE catalog.store_items SET available=false WHERE id=902012;
 IF catalog.public_offer_complements(902002,902002)<>'[]'::jsonb THEN
  RAISE EXCEPTION 'Unavailable complement exposed'; END IF;
 SELECT revision INTO STRICT rev FROM catalog.store_items WHERE id=902002;
 next:=catalog.set_offer_complements(owner_id,902002,902002,rev,ARRAY[]::bigint[]);
 result:=catalog.public_offer_complements(902002,902002);
 IF next<>rev+1 OR jsonb_array_length(result) IS DISTINCT FROM 1 OR
  catalog.public_offer_complements(902003,902002) IS NOT NULL THEN
  RAISE EXCEPTION 'Complement reset or Store scope failed: next %, rev %, result %',next,rev,result; END IF;
END $$;
SET LOCAL ROLE scope_runtime;
DO $$ BEGIN
 IF catalog.owner_offer_complements('00000000-0000-4000-8000-000000902002',902002,902002,0) IS NULL OR
  catalog.owner_offer_complements('00000000-0000-4000-8000-000000902003',902002,902002,0) IS NOT NULL THEN
  RAISE EXCEPTION 'Complement runtime access failed'; END IF;
END $$;
RESET ROLE;
ROLLBACK;
