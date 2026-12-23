BEGIN;
INSERT INTO identity.people(id) VALUES (92541),(92542);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('92541000-0000-4000-8000-000000000001',92541),('92542000-0000-4000-8000-000000000001',92542);
INSERT INTO operators.operators(id,person_id,state) VALUES (92541,92541,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (92542,92542,'active');
DO $$
DECLARE op uuid:='92541000-0000-4000-8000-000000000001'; m uuid:='92542000-0000-4000-8000-000000000001';
 s bigint; v bigint; commands jsonb;
BEGIN
 s:=merchants.create_draft(m,gen_random_uuid(),'متجر التزامن');
 v:=(catalog.save_shared_product(op,0,0,'منتج التزامن','','قطعة','{}','')->>'variantId')::bigint;
 commands:=jsonb_build_array(jsonb_build_object('title','منتج التزامن','input',
  jsonb_build_object('requestId','92542000-0000-4000-8000-000000000003','variantId',v,
   'unit','قطعة','priceMinor',100,'currency','YER','stockQty',3,'available',true)));
 PERFORM catalog.offer_import_job(m,s,'create','92542000-0000-4000-8000-000000000002',commands,NULL);
END;
$$;
COMMIT;
