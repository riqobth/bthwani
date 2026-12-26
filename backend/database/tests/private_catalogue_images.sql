\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES(8971),(8972),(8973);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('89710000-0000-4000-8000-000000000001',8971),
 ('89720000-0000-4000-8000-000000000001',8972),
 ('89730000-0000-4000-8000-000000000001',8973);
INSERT INTO operators.operators(id,person_id,state) VALUES(8971,8971,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES(8972,8972,'active'),(8973,8973,'active');
SELECT min(id) AS category FROM catalog.product_categories WHERE active \gset
SELECT set_config('test.category',:'category',true);
SELECT merchants.create_draft('89720000-0000-4000-8000-000000000001',gen_random_uuid(),'متجر الصور') AS store \gset
SELECT catalog.create_item('89720000-0000-4000-8000-000000000001',:store,gen_random_uuid(),'منتج قديم','قطعة',100,'YER',5,true) AS item \gset
SELECT set_config('test.store',:'store',true),set_config('test.item',:'item',true);
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE
 op uuid:='89710000-0000-4000-8000-000000000001';
 a uuid:='89720000-0000-4000-8000-000000000001';
 b uuid:='89730000-0000-4000-8000-000000000001';
 store bigint; item bigint; variant bigint; j jsonb;
 image bytea:=decode('ffd8ff00000000000000000000000000','hex');
 other_image bytea:=decode('ffd8ff00000000000000000000000001','hex');
 digest text:=encode(sha256(image),'hex');
BEGIN
 store:=current_setting('test.store')::bigint;
 item:=current_setting('test.item')::bigint;
 ASSERT item>0;
 ASSERT catalog.private_item_image(b,store,item) IS NULL;
 ASSERT catalog.set_private_item_image(b,store,item,'',image,'owner',true)=403;
 ASSERT catalog.set_private_item_image(a,store,item,'',image,'',false)=400;
 ASSERT catalog.set_private_item_image(a,store,item,'',image,'owner',true)=200;
 ASSERT catalog.private_item_image(a,store,item)->>'digest'=digest;
 ASSERT catalog.set_private_item_image(a,store,item,'',other_image,'owner',true)=409;
 ASSERT catalog.set_private_item_image(a,store,item,'',image,'owner',true)=200;
 ASSERT catalog.set_private_item_image(a,store,item,digest,''::bytea,'',false)=200;
 ASSERT catalog.private_item_image(a,store,item)->>'digest'='';
 j:=catalog.submit_categorized_proposal(a,store,gen_random_uuid(),'store','عسل','منحل','مرطبان','{}','',current_setting('test.category')::bigint);
 j:=catalog.resolve_proposal(op,(j->>'id')::bigint,'create',0,'');
 variant:=(j->'variant'->>'variantId')::bigint;
 ASSERT variant>0;
 ASSERT catalog.set_operator_variant_image(op,variant,'',other_image)=404;
 ASSERT NOT has_function_privilege(current_user,'catalog.set_owner_image(uuid,bigint,bigint,text,bytea)','EXECUTE');
 j:=catalog.create_shared_catalogue_offer(a,store,variant,gen_random_uuid(),'مرطبان',100,'YER',5,true);
 item:=(j->>'itemId')::bigint;
 ASSERT item>0;
 ASSERT catalog.set_private_item_image(a,store,item,'',image,'owner',true)=200;
 ASSERT catalog.private_variant_image(a,store,variant)->>'digest'=digest;
 ASSERT catalog.private_item_image(a,store,item)->>'digest'=digest;
 ASSERT catalog.set_private_variant_image(a,store,variant,'',other_image,'owner',true)=409;
 ASSERT catalog.set_private_item_image(a,store,item,digest,''::bytea,'',false)=200;
 ASSERT catalog.private_variant_image(a,store,variant)->>'digest'='';
 ASSERT NOT has_table_privilege(current_user,'catalog.private_sku_image_events','INSERT,UPDATE,DELETE');
END;
$$;
ROLLBACK;
