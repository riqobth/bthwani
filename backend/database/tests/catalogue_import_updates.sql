\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (92551),(92552),(92553);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('92551000-0000-4000-8000-000000000001',92551),('92552000-0000-4000-8000-000000000001',92552),
 ('92553000-0000-4000-8000-000000000001',92553);
INSERT INTO operators.operators(id,person_id,state) VALUES (92551,92551,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (92552,92552,'active'),(92553,92553,'active');
DO $$
DECLARE op uuid:='92551000-0000-4000-8000-000000000001'; m uuid:='92552000-0000-4000-8000-000000000001';
 other uuid:='92553000-0000-4000-8000-000000000001'; store bigint; other_store bigint;
 a bigint; b bigint; ia bigint; ib bigint; ra bigint; rb bigint; stock uuid; purchase uuid; job uuid:=gen_random_uuid();
 commands jsonb; result jsonb; command_a jsonb; command_b jsonb; tracked jsonb;
BEGIN
 store:=merchants.create_draft(m,gen_random_uuid(),'متجر تحديث');
 other_store:=merchants.create_draft(other,gen_random_uuid(),'متجر آخر');
 a:=(catalog.save_shared_product(op,0,0,'منتج أ','','قطعة','{}','')->>'variantId')::bigint;
 b:=(catalog.save_shared_product(op,0,0,'منتج ب','','قطعة','{}','')->>'variantId')::bigint;
 ia:=(catalog.create_shared_catalogue_offer(m,store,a,gen_random_uuid(),'قطعة',100,'YER',5,true)->>'itemId')::bigint;
 ib:=(catalog.create_shared_catalogue_offer(m,store,b,gen_random_uuid(),'قطعة',200,'YER',5,true)->>'itemId')::bigint;
 SELECT revision INTO ra FROM catalog.store_items WHERE id=ia;
 SELECT revision INTO rb FROM catalog.store_items WHERE id=ib;
 command_a:=jsonb_build_object('title','أ','input',jsonb_build_object('requestId',gen_random_uuid(),'variantId',a,
  'unit','قطعة','priceMinor',120,'currency','YER','stockQty',6,'available',true),
  'update',jsonb_build_object('itemId',ia,'title','منتج أ · قطعة','revision',ra::text));
 command_b:=jsonb_build_object('title','ب','input',jsonb_build_object('requestId',gen_random_uuid(),'variantId',b,
  'unit','قطعة','priceMinor',300,'currency','YER','stockQty',5,'available',true),
  'update',jsonb_build_object('itemId',ib,'title','منتج ب · قطعة','revision',rb::text));
 commands:=jsonb_build_array(command_a,command_b);
 ASSERT catalog.offer_import_job(m,store,'create',job,jsonb_set(commands,'{0,update,revision}','"0"'),NULL)='400'::jsonb;
 ASSERT catalog.offer_import_job(m,store,'create',job,jsonb_set(commands,'{1,update,itemId}',to_jsonb(ia)),NULL)='400'::jsonb;
 ASSERT catalog.offer_import_job(m,store,'create',job,commands,NULL)->>'next'='0';
 ASSERT catalog.offer_import_job(other,store,'advance',job,NULL,0) IS NULL;
 result:=catalog.offer_import_job(m,store,'advance',job,NULL,0);
 ASSERT result->>'next'='1' AND catalog.offer_import_job(m,store,'advance',job,NULL,0)=result;
 ASSERT EXISTS(SELECT FROM catalog.owner_items WHERE provider_subject=m AND id=ia AND price_minor=120 AND stock_qty=6);
 ASSERT catalog.update_item(m,store,ib,rb,'منتج ب · قطعة','قطعة',250,'YER',5,true)>0;
 result:=catalog.offer_import_job(m,store,'advance',job,NULL,1);
 ASSERT result->>'next'='1' AND result->>'rejection'='409';
 ASSERT EXISTS(SELECT FROM catalog.owner_items WHERE provider_subject=m AND id=ib AND price_minor=250);
 PERFORM catalog.offer_import_job(m,store,'close',job,NULL,1);
 -- A tracked quantity cannot be overwritten through the catalogue owner.
 SELECT stock_id,revision INTO stock,ra FROM catalog.store_items WHERE id=ia;
 purchase:=(inventory.create_purchase_order(m,store,ia,gen_random_uuid(),'مورد',2)->>'id')::uuid;
 PERFORM inventory.receive_purchase_lot(m,store,ia,purchase,gen_random_uuid(),stock,NULL,2,'tracked','A',current_date+10);
 SELECT revision INTO ra FROM catalog.store_items WHERE id=ia;
 tracked:=jsonb_set(command_a,'{update,revision}',to_jsonb(ra::text));
 tracked:=jsonb_set(tracked,'{input,stockQty}','9');
 job:=gen_random_uuid();
 ASSERT catalog.offer_import_job(m,store,'create',job,jsonb_build_array(tracked),NULL)->>'next'='0';
 result:=catalog.offer_import_job(m,store,'advance',job,NULL,0);
 ASSERT result->>'next'='0' AND result->>'rejection'='409';
 ASSERT EXISTS(SELECT FROM catalog.owner_items WHERE provider_subject=m AND id=ia AND stock_qty=8);
END;
$$;
ROLLBACK;
