\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (1987601),(1987602);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('19876010-0000-4000-8000-000000000001',1987601),
 ('19876020-0000-4000-8000-000000000001',1987602);
INSERT INTO operators.operators(id,person_id,state) VALUES (1987601,1987601,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (1987602,1987602,'active');
DO $$
DECLARE op uuid:='19876010-0000-4000-8000-000000000001';
 m uuid:='19876020-0000-4000-8000-000000000001';
 s bigint; private_store bigint; variant bigint; item bigint; private_item bigint; j jsonb; found jsonb;
BEGIN
 s:=merchants.create_draft(m,gen_random_uuid(),'متجر القراءة');
 private_store:=merchants.create_draft(m,gen_random_uuid(),'متجر غير منشور');
 j:=catalog.save_shared_product(op,0,0,'منتج القراءة','علامة','عبوة','{}','');
 variant:=(j->>'variantId')::bigint;
 j:=catalog.create_shared_catalogue_offer(m,s,variant,gen_random_uuid(),'عبوة',300,'YER',10,true);
 item:=(j->>'itemId')::bigint;
 j:=catalog.create_shared_catalogue_offer(m,private_store,variant,gen_random_uuid(),'عبوة',400,'YER',10,true);
 private_item:=(j->>'itemId')::bigint;
 ASSERT merchants.save_draft(m,s,1,'متجر القراءة','مدينة','شارع','بقالة','submitted')=2;
 ASSERT merchants.review_submission(op,s,2,'publish','')=3;
 found:=catalog.public_catalogue_lookup(s,ARRAY[item,private_item]);
 ASSERT jsonb_array_length(found)=1 AND (found->0->>'id')::bigint=item;
 ASSERT found=catalog.public_catalogue_page(s,0);
 ASSERT catalog.public_catalogue_lookup(private_store,ARRAY[private_item])='[]'::jsonb;
 ASSERT catalog.public_catalogue_lookup(s,ARRAY[private_item])='[]'::jsonb;
 BEGIN
  PERFORM catalog.public_catalogue_lookup(s,ARRAY[item,item]);
  RAISE EXCEPTION 'expected duplicate rejection';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 BEGIN
  PERFORM catalog.public_catalogue_lookup(s,ARRAY[0::bigint]);
  RAISE EXCEPTION 'expected invalid identity rejection';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
END $$;
SET LOCAL ROLE scope_runtime;
DO $$ BEGIN
 ASSERT has_function_privilege('scope_runtime','catalog.public_catalogue_lookup(bigint,bigint[])','EXECUTE');
 ASSERT NOT has_function_privilege('scope_runtime','catalog.public_catalogue_selection(bigint,bigint,bigint[])','EXECUTE');
END $$;
ROLLBACK;
