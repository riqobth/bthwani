\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (92531),(92532),(92533);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('92531000-0000-4000-8000-000000000001',92531),('92532000-0000-4000-8000-000000000001',92532),
 ('92533000-0000-4000-8000-000000000001',92533);
INSERT INTO operators.operators(id,person_id,state) VALUES (92531,92531,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (92532,92532,'active'),(92533,92533,'active');
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE op uuid:='92531000-0000-4000-8000-000000000001'; m uuid:='92532000-0000-4000-8000-000000000001';
 other uuid:='92533000-0000-4000-8000-000000000001'; job uuid:=gen_random_uuid();
 store bigint; other_store bigint; a bigint; b bigint; commands jsonb; result jsonb; changed jsonb;
BEGIN
 store:=merchants.create_draft(m,gen_random_uuid(),'متجر استيراد');
 other_store:=merchants.create_draft(other,gen_random_uuid(),'متجر آخر');
 a:=(catalog.save_shared_product(op,0,0,'أرز استيراد','','كيس','{}','')->>'variantId')::bigint;
 b:=(catalog.save_shared_product(op,0,0,'سكر استيراد','','كيس','{}','')->>'variantId')::bigint;
 commands:=jsonb_build_array(
  jsonb_build_object('title','أرز','input',jsonb_build_object('requestId',gen_random_uuid(),'variantId',a,
   'unit','كيس','priceMinor',100,'currency','YER','stockQty',4,'available',true)),
  jsonb_build_object('title','سكر','input',jsonb_build_object('requestId',gen_random_uuid(),'variantId',b,
   'unit','كيس','priceMinor',200,'currency','YER','stockQty',5,'available',true)));
 ASSERT catalog.offer_import_job(other,store,'read',NULL,NULL,NULL) IS NULL;
 ASSERT catalog.offer_import_job(m,store,'read',NULL,NULL,NULL)='[]'::jsonb;
 ASSERT catalog.offer_import_job(m,store,'create',job,'[]',NULL)='400'::jsonb;
 ASSERT catalog.offer_import_job(m,store,'create',job,jsonb_set(commands,'{1,input,variantId}',to_jsonb(a)),NULL)='400'::jsonb;
 result:=catalog.offer_import_job(m,store,'create',job,commands,NULL);
 ASSERT result->>'next'='0' AND result->'commands'=commands;
 ASSERT catalog.offer_import_job(m,store,'create',job,commands,NULL)=result;
 ASSERT catalog.offer_import_job(m,store,'create',job,jsonb_set(commands,'{0,input,priceMinor}','101'),NULL)='409'::jsonb;
 ASSERT catalog.offer_import_job(m,store,'create',gen_random_uuid(),commands,NULL)='409'::jsonb;
 ASSERT catalog.offer_import_job(other,store,'advance',job,NULL,0) IS NULL;
 ASSERT catalog.offer_import_job(other,other_store,'advance',job,NULL,0)='404'::jsonb;
 ASSERT catalog.offer_import_job(m,store,'advance',job,NULL,1)='409'::jsonb;
 result:=catalog.offer_import_job(m,store,'advance',job,NULL,0);
 ASSERT result->>'next'='1' AND result->'rejection'='null'::jsonb;
 ASSERT catalog.offer_import_job(m,store,'advance',job,NULL,0)=result;
 ASSERT catalog.offer_import_job(m,store,'close',job,NULL,0)='409'::jsonb;
 -- An independently created offer conflicts with the remaining command.
 ASSERT jsonb_typeof(catalog.create_shared_catalogue_offer(m,store,b,gen_random_uuid(),'كيس',200,'YER',5,true))='object';
 changed:=catalog.offer_import_job(m,store,'advance',job,NULL,1);
 ASSERT changed->>'next'='1' AND changed->>'rejection'='409';
 result:=catalog.offer_import_job(m,store,'close',job,NULL,1);
 ASSERT result->>'closed'='true' AND result->>'next'='1';
 ASSERT catalog.offer_import_job(m,store,'advance',job,NULL,1)='409'::jsonb;
 ASSERT catalog.offer_import_job(m,store,'close',job,NULL,1)=result;
 ASSERT catalog.offer_import_job(m,store,'read',NULL,NULL,NULL)='[]'::jsonb;
END;
$$;
RESET ROLE;
DO $$ BEGIN
 ASSERT (SELECT count(*) FROM catalog.store_items i JOIN catalog.products p ON p.store_id=i.store_id
  JOIN catalog.variants v ON v.product_id=p.id JOIN catalog.store_skus k ON k.variant_id=v.id
  WHERE i.sku_id=k.id AND i.store_id=(SELECT store_id FROM catalog.offer_import_jobs LIMIT 1))=2;
 ASSERT NOT has_table_privilege('scope_runtime','catalog.offer_import_jobs','INSERT,UPDATE,DELETE');
END $$;
ROLLBACK;
