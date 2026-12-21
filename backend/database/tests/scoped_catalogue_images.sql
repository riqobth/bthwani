\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (8991),(8992);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('89910000-0000-4000-8000-000000000001',8991),
 ('89920000-0000-4000-8000-000000000001',8992);
INSERT INTO operators.operators(id,person_id,state) VALUES (8991,8991,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (8992,8992,'active');
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE
 op uuid := '89910000-0000-4000-8000-000000000001';
 merch uuid := '89920000-0000-4000-8000-000000000001';
 store bigint; draft bigint; shown bigint; hidden bigint; empty_item bigint; private_item bigint;
 content bytea:=decode('ffd8ff000102030405060708090a0b0c','hex');
 digest text:=encode(sha256(content),'hex');
BEGIN
 store:=merchants.create_draft(merch,'89920000-0000-4000-8000-000000000002','متجر الصور');
 PERFORM merchants.save_draft(merch,store,1,'متجر الصور','مدينة','شارع','بقالة','submitted');
 PERFORM merchants.review_submission(op,store,2,'publish_direct','');
 shown:=catalog.create_item(merch,store,md5('image-visible')::uuid,'صنف ظاهر','قطعة',500,'YER',10,true);
 hidden:=catalog.create_item(merch,store,md5('image-hidden')::uuid,'صنف مخفي','قطعة',500,'YER',10,false);
 empty_item:=catalog.create_item(merch,store,md5('image-empty')::uuid,'صنف نافد','قطعة',500,'YER',0,true);
 draft:=merchants.create_draft(merch,'89920000-0000-4000-8000-000000000003','مسودة');
 private_item:=catalog.create_item(merch,draft,md5('image-private')::uuid,'صنف مسودة','قطعة',500,'YER',10,true);
 ASSERT catalog.set_owner_image(merch,store,shown,'',content)=200;
 ASSERT catalog.set_owner_image(merch,store,hidden,'',content)=200;
 ASSERT catalog.set_owner_image(merch,store,empty_item,'',content)=200;
 ASSERT catalog.set_owner_image(merch,draft,private_item,'',content)=200;
 ASSERT catalog.public_item_images_for(store,ARRAY[shown,hidden,empty_item,private_item])=
  jsonb_build_array(jsonb_build_object('itemId',shown,'digest',digest));
 ASSERT catalog.public_item_images_for(store,ARRAY[hidden])='[]'::jsonb;
 ASSERT catalog.public_item_images_for(draft,ARRAY[private_item])='[]'::jsonb;
 ASSERT catalog.public_item_images_for(draft,ARRAY[shown])='[]'::jsonb;
 ASSERT catalog.public_item_images_for(store,array_fill(shown,ARRAY[25]))='[]'::jsonb;
 ASSERT catalog.public_item_image(store,shown,digest)=content;
 ASSERT catalog.public_item_image(store,hidden,digest) IS NULL;
 ASSERT catalog.public_item_image(store,empty_item,digest) IS NULL;
 ASSERT catalog.public_item_image(draft,private_item,digest) IS NULL;
END;
$$;
ROLLBACK;
