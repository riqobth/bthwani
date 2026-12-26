\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES(19827001),(19827002),(19827003),(19827004),(19827005);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('19827001-0000-4000-8000-000000000001',19827001),('19827002-0000-4000-8000-000000000001',19827002),
 ('19827003-0000-4000-8000-000000000001',19827003),('19827004-0000-4000-8000-000000000001',19827004),
 ('19827005-0000-4000-8000-000000000001',19827005);
INSERT INTO operators.operators(id,person_id,state) VALUES(19827001,19827001,'active');
INSERT INTO finance.synthetic_refund_approvers(person_id) VALUES(19827001);
INSERT INTO merchants.merchants(id,person_id,state) VALUES(19827002,19827002,'active'),(19827005,19827005,'active');
DO $$
DECLARE fixture_category bigint; category_product jsonb;
 op uuid:='19827001-0000-4000-8000-000000000001'; m uuid:='19827002-0000-4000-8000-000000000001';
 c uuid:='19827003-0000-4000-8000-000000000001'; other uuid:='19827004-0000-4000-8000-000000000001';
 m2 uuid:='19827005-0000-4000-8000-000000000001'; branch uuid:=gen_random_uuid();
 store bigint; store2 bigint; city bigint; area bigint; v bigint; v2 bigint; item bigint; normal bigint; item2 bigint;
 root_id uuid; child uuid; early uuid; late uuid; expired uuid; rev bigint; oid bigint; branch_rev bigint;
 req uuid:=gen_random_uuid(); lot_req uuid:=gen_random_uuid(); j jsonb; a jsonb; b jsonb; measured jsonb;
 central jsonb:=jsonb_build_object('name','Measured lifecycle','city','Aden','address','Street');
 body jsonb; title text; version text; receipt jsonb; refund jsonb; previous bigint;
BEGIN
 fixture_category:=(catalog.manage_product_category(op,'create',0,gen_random_uuid(),NULL,jsonb_build_object('nameAr','اختبار التصنيف '||gen_random_uuid()::text,'nameEn','','aliases','[]'::jsonb,
  'active',true,'parentId',NULL,'sortOrder',0,'icon','grid'))->>'id')::bigint;
 ASSERT fixture_category>0;
 city:=geography.create_city(op,'YE','Measured lifecycle city');
 area:=geography.create_service_area(op,city,'Measured lifecycle area');
 store:=merchants.create_draft(m,gen_random_uuid(),'Measured lifecycle');
 ASSERT merchants.save_categorized_draft(m,store,1,'Measured lifecycle','Aden','Street',(SELECT (category_entry.value->>'id')::bigint FROM jsonb_array_elements(merchants.discovery_category_page(NULL,false)) AS category_entry(value) WHERE category_entry.value->>'nameAr'='البقالات والسوبر ماركت'),'submitted')=2;
 ASSERT merchants.review_submission(op,store,2,'publish','')=3;
 ASSERT merchants.set_store_availability(m,store,1,true,'',true,true,next_service_area_ids=>ARRAY[area]::bigint[])=2;
 ASSERT merchants.save_pickup_branch(m,store,branch,0,'Pickup','Branch road',area,true,true)->>'id'=branch::text;
 SELECT revision INTO branch_rev FROM merchants.store_branches WHERE store_id=store AND id=branch;
 category_product:=catalog.save_shared_product(op,0,0,'Measured rice','Brand','Bulk','{}','00000000000017');
 PERFORM catalog.assign_product_category(op,(category_product->>'productId')::bigint,1,fixture_category);
 j:=category_product;
 v:=(j->>'variantId')::bigint;
 j:=catalog.create_variable_sale_offer(m,store,v,gen_random_uuid(),'mass',2500,'YER',0,true);
 item:=(j->>'itemId')::bigint; ASSERT item>0;
 root_id:=(catalog.owner_variable_offer(m,store,item)->>'stockId')::uuid;
 ASSERT catalog.public_variable_offer(store,item) IS NULL;
 ASSERT inventory.receive_measured_lot(other,store,item,'mass',gen_random_uuid(),root_id,20,'foreign','BAD',NULL)='404'::jsonb;
 ASSERT inventory.receive_measured_lot(m,store,item,'volume',gen_random_uuid(),root_id,20,'bad type','BAD',NULL)='404'::jsonb;
 ASSERT inventory.receive_measured_lot(m,store,item,'mass',gen_random_uuid(),root_id,20,'expired','BAD',current_date-2)='409'::jsonb;
 a:=inventory.receive_measured_lot(m,store,item,'mass',lot_req,root_id,600,'lot early','EARLY',current_date+5);
 ASSERT jsonb_typeof(a)='object', 'early lot: '||a::text;
 ASSERT inventory.receive_measured_lot(m,store,item,'mass',lot_req,root_id,600,'lot early','EARLY',current_date+5)=a;
 ASSERT inventory.receive_measured_lot(m,store,item,'mass',lot_req,root_id,600,'lot early','OTHER',current_date+5)='409'::jsonb;
 ASSERT inventory.receive_measured_stock(m,store,item,'mass',lot_req,root_id,600,'lot early')='409'::jsonb;
 b:=inventory.receive_measured_lot(m,store,item,'mass',gen_random_uuid(),root_id,800,'lot late','LATE',current_date+20);
 ASSERT jsonb_typeof(b)='object';
 a:=inventory.receive_measured_lot(m,store,item,'mass',gen_random_uuid(),root_id,100,'lot old','OLD',current_date+1);
 SELECT id INTO early FROM inventory.stock_lots WHERE root_stock_id=root_id AND code='EARLY';
 SELECT id INTO late FROM inventory.stock_lots WHERE root_stock_id=root_id AND code='LATE';
 SELECT id INTO expired FROM inventory.stock_lots WHERE root_stock_id=root_id AND code='OLD';
 UPDATE inventory.stock_lots SET expires_on=current_date-1 WHERE id=expired;
 ASSERT inventory.saleable_lot_qty(root_id,1500)=1400;
 j:=catalog.public_variable_offer(store,item); rev:=(j->>'revision')::bigint; title:=j->>'title';
 ASSERT j->>'availableBase'='1400' AND j->>'centralAvailableBase'='1400';
 ASSERT catalog.marketplace_variable_barcode_offers('00000000000017',0)='[]'::jsonb;
 ASSERT merchants.set_marketplace_consent(m,store,1,true)=2;
 ASSERT jsonb_array_length(catalog.marketplace_variable_barcode_offers('00000000000017',0))=1;
 ASSERT catalog.marketplace_variable_barcode_offers('00000000000017',item)='[]'::jsonb;
 ASSERT catalog.marketplace_variable_barcode_offers('invalid',0)='[]'::jsonb;
 store2:=merchants.create_draft(m2,gen_random_uuid(),'Private measured');
 ASSERT merchants.save_categorized_draft(m2,store2,1,'Private measured','Aden','Street2',(SELECT (category_entry.value->>'id')::bigint FROM jsonb_array_elements(merchants.discovery_category_page(NULL,false)) AS category_entry(value) WHERE category_entry.value->>'nameAr'='البقالات والسوبر ماركت'),'submitted')=2;
 ASSERT merchants.review_submission(op,store2,2,'publish','')=3;
 ASSERT merchants.set_store_availability(m2,store2,1,true,'',true,true,next_service_area_ids=>ARRAY[area]::bigint[])=2;
 j:=catalog.create_variable_sale_offer(m2,store2,v,gen_random_uuid(),'mass',2500,'YER',100,true);
 item2:=(j->>'itemId')::bigint; ASSERT item2>0;
 ASSERT jsonb_array_length(catalog.marketplace_variable_barcode_offers('00000000000017',0))=1;
 ASSERT merchants.set_marketplace_consent(m2,store2,1,true)=2;
 ASSERT jsonb_array_length(catalog.marketplace_variable_barcode_offers('00000000000017',0))=2;
 ASSERT merchants.set_marketplace_consent(m2,store2,2,false)=3;
 ASSERT jsonb_array_length(catalog.marketplace_variable_barcode_offers('00000000000017',0))=1;
 category_product:=catalog.save_shared_product(op,0,0,'Ordinary','Brand','Box','{}','');
 PERFORM catalog.assign_product_category(op,(category_product->>'productId')::bigint,1,fixture_category);
 j:=category_product;
 v2:=(j->>'variantId')::bigint;
 j:=catalog.create_shared_catalogue_offer(m,store,v2,gen_random_uuid(),'unit',100,'YER',20,true);
 normal:=(j->>'itemId')::bigint; ASSERT normal>0;
 measured:=jsonb_build_object('kind','mass','baseUnit','غ','requestedBase',700,'basisBase',1000,
  'rateMinor',2500,'currency','YER','offerRevision',rev::text,'amountMinor',1750);
 body:=jsonb_build_object('requestId',req,'storeId',store,'handoverMethod','pickup','centralPickup',central,
   'items',jsonb_build_array(jsonb_build_object('itemId',item,'quantity',1,
    'expected',jsonb_build_object('title',title,'unit','700 غ','priceMinor',1750,'currency','YER'),
    'measuredQuantity',measured)));
 ASSERT commerce.save_checkout_attempt(c,req,body)=1;
 ASSERT commerce.create_measured_pickup_order(c,store,req,item,'mass',800,rev,2500,'YER',NULL,NULL,central)=-1;
 ASSERT commerce.create_order_with_saved_address(c,store,req,ARRAY[normal],ARRAY[1],'pickup',
  NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet',false,NULL,NULL,NULL)=-1;
 ASSERT commerce.create_measured_pickup_order(other,store,req,item,'mass',700,rev,2500,'YER',NULL,NULL,central)=-1;
 -- Title mismatches roll back even when all numeric terms match.
 UPDATE commerce.checkout_attempts SET reviewed_body=jsonb_set(body,'{items,0,expected,title}','"Wrong"'::jsonb)
  WHERE request_id=req;
 ASSERT commerce.create_measured_pickup_order(c,store,req,item,'mass',700,rev,2500,'YER',NULL,NULL,central)=-1;
 ASSERT NOT EXISTS(SELECT FROM commerce.orders WHERE request_id=req);
 UPDATE commerce.checkout_attempts SET reviewed_body=body WHERE request_id=req;
 oid:=commerce.create_measured_pickup_order(c,store,req,item,'mass',700,rev,2500,'YER',NULL,NULL,central);
 ASSERT oid>0, 'typed create '||oid;
 ASSERT (SELECT quantity FROM inventory.reservations WHERE order_id=oid AND stock_id=root_id)=700;
 ASSERT (SELECT lots FROM inventory.reservation_lot_allocations WHERE order_id=oid AND stock_id=root_id)=
  jsonb_build_array(jsonb_build_object('lotId',early,'quantity',600),jsonb_build_object('lotId',late,'quantity',100));
 ASSERT (SELECT quantity FROM inventory.stock_lot_balances WHERE stock_id=root_id AND lot_id=expired)=100;
 ASSERT commerce.create_measured_pickup_order(c,store,req,item,'mass',700,rev,2500,'YER',NULL,NULL,central)=oid;
 -- Replay uses the recorded destination even after the published address changes.
 UPDATE merchants.store_drafts SET address='New street' WHERE store_id=store;
 ASSERT commerce.create_measured_pickup_order(c,store,req,item,'mass',700,rev,2500,'YER',NULL,NULL,central)=oid;
 ASSERT commerce.create_measured_pickup_order(other,store,gen_random_uuid(),item,'mass',700,rev,2500,'YER',NULL,NULL,central)=-1;
 ASSERT commerce.create_measured_pickup_order(c,store,req,item,'mass',700,rev,2500,'YER',NULL,NULL,
   jsonb_set(central,'{address}','"New street"'))=-1;
 UPDATE merchants.store_drafts SET address='Street' WHERE store_id=store;
 ASSERT commerce.close_checkout_attempt(c,req)=1;
 ASSERT commerce.cancel_customer_order(c,oid,1)=2;
 ASSERT commerce.cancel_customer_order(c,oid,1)=2;
 ASSERT (SELECT quantity FROM inventory.stock_lot_balances WHERE stock_id=root_id AND lot_id=early)=600;
 ASSERT (SELECT quantity FROM inventory.stock_lot_balances WHERE stock_id=root_id AND lot_id=late)=800;
 SELECT revision INTO rev FROM catalog.store_items WHERE id=item;
 j:=inventory.transfer_measured_branch_stock(m,store,item,'mass',gen_random_uuid(),branch,'to_branch',500,rev);
 ASSERT jsonb_typeof(j)='object','transfer: '||j::text;
 SELECT id INTO child FROM inventory.stock WHERE parent_stock_id=root_id AND branch_id=branch;
 j:=catalog.public_variable_offer(store,item); rev:=(j->>'revision')::bigint;
 ASSERT j->>'centralAvailableBase'='900' AND j->'pickupStock'->0->>'availableBase'='500';
 ASSERT inventory.transfer_branch_stock(m,store,item,gen_random_uuid(),branch,'from_branch',100,rev)='404'::jsonb;
 oid:=commerce.create_measured_pickup_order(c,store,gen_random_uuid(),item,'mass',300,rev,2500,'YER',branch,branch_rev,NULL);
 ASSERT oid>0, 'branch create: '||oid;
 ASSERT (SELECT quantity FROM inventory.reservations WHERE order_id=oid AND stock_id=child)=300;
 ASSERT commerce.cancel_customer_order(c,oid,1)=2;
 ASSERT (SELECT available_qty FROM inventory.stock WHERE id=child)=500;
 rev:=(catalog.owner_variable_offer(m,store,item)->>'revision')::bigint;
 ASSERT commerce.create_measured_pickup_order(c,store,gen_random_uuid(),item,'mass',902,rev,2500,'YER',NULL,NULL,central)=-3;
 ASSERT commerce.create_measured_pickup_order(c,store,gen_random_uuid(),item,'mass',2147483647,rev,9007199254740991,'YER',NULL,NULL,central)=-2;
 -- A full eligible wallet refund uses the original measured amount and
 -- requires explicit full physical receipt and operator attestation.
 INSERT INTO finance.store_agreement_versions(id,store_id,currency,commission_bps,commission_basis,collector,payment_mode,rounding,effective,scope)
 VALUES('29827000-0000-4000-8000-000000000001',store,'YER',500,'order_total','platform','wallet','truncate_minor',
  tstzrange(now()-interval '1 hour',now()+interval '1 hour','[)'),'synthetic_preview');
 INSERT INTO finance.agreement_consents(version_id,person_id,evidence_ref)
 VALUES('29827000-0000-4000-8000-000000000001',19827002,gen_random_uuid());
 INSERT INTO finance.agreement_reviews(version_id,consenting_person_id,reviewer_person_id,evidence_ref)
 VALUES('29827000-0000-4000-8000-000000000001',19827002,19827001,gen_random_uuid());
 INSERT INTO finance.agreement_activations(version_id,store_id,currency,effective,activated_by,evidence_ref)
 SELECT id,store_id,currency,effective,19827001,gen_random_uuid() FROM finance.store_agreement_versions
 WHERE id='29827000-0000-4000-8000-000000000001';
 ASSERT finance.credit_customer_wallet(op,19827003,gen_random_uuid(),10000,'YER')>0;
 oid:=commerce.create_measured_pickup_order(c,store,gen_random_uuid(),item,'mass',400,rev,2500,'YER',branch,branch_rev,NULL);
 ASSERT oid>0, 'financial order: '||oid;
 ASSERT (SELECT total_minor FROM commerce.orders WHERE id=oid)=1000;
 ASSERT finance.hold_order_payment(c,oid,gen_random_uuid())>0;
 ASSERT commerce.transition_store_order(m,store,oid,1,'accept')=2;
 ASSERT commerce.transition_store_order(m,store,oid,2,'mark_ready')=3;
 ASSERT commerce.transition_store_order(m,store,oid,3,'complete')=4;
 ASSERT (SELECT state FROM inventory.reservations WHERE order_id=oid AND stock_id=child)='consumed';
 ASSERT finance.settle_order_by_policy(op,oid)>0;
 PERFORM commerce.request_after_delivery_review(c,oid,'damaged_item');
 PERFORM commerce.ack_after_delivery_review(m,store,oid);
 ASSERT commerce.record_return_inspection(m,store,oid,item,'receive',1,NULL)='404'::jsonb;
 ASSERT commerce.record_measured_return_inspection(other,store,oid,item,'mass',400,'inspect','apparently_intact')='404'::jsonb;
 ASSERT commerce.record_measured_return_inspection(m,store,oid,item,'mass',399,'receive',NULL)='404'::jsonb;
 ASSERT commerce.record_measured_return_inspection(m,store,oid,item,'mass',400,'inspect','apparently_intact')='409'::jsonb;
 receipt:=commerce.record_measured_return_inspection(m,store,oid,item,'mass',400,'receive',NULL);
 ASSERT jsonb_typeof(receipt)='object', 'receive return: '||receipt::text;
 ASSERT commerce.record_measured_return_inspection(m,store,oid,item,'mass',400,'receive',NULL)=receipt;
 receipt:=commerce.record_measured_return_inspection(m,store,oid,item,'mass',400,'inspect','apparently_intact');
 ASSERT receipt->>'condition'='apparently_intact';
 ASSERT commerce.record_measured_return_inspection(m,store,oid,item,'mass',400,'inspect','damaged')='409'::jsonb;
 measured:=commerce.measured_quantity_projection(oid,item);
 version:=finance.return_evidence_version(finance.return_evidence_snapshot(oid,item));
 -- A non-operator cannot distinguish measured orders from unknown orders.
 ASSERT finance.attest_return_coupon_evidence(other,oid,item,version,false)='403'::jsonb;
 ASSERT finance.attest_return_coupon_evidence(other,9007199254740991,item,version,false)='403'::jsonb;
 ASSERT finance.attest_return_coupon_evidence(op,9007199254740991,item,version,false)='404'::jsonb;
 ASSERT finance.attest_return_evidence(op,oid,item,version)='409'::jsonb;
 ASSERT finance.attest_return_measured_evidence(other,oid,item,version,measured)='403'::jsonb;
 ASSERT finance.attest_return_measured_evidence(op,oid,item,version,measured-'requestedBase')='409'::jsonb;
 ASSERT finance.attest_return_measured_evidence(op,oid,item,version,measured)->>'state'='recorded';
 ASSERT finance.read_partial_inspected_wallet_refund(op,oid,item)='409'::jsonb;
 refund:=finance.read_inspected_wallet_refund(op,oid,item);
 ASSERT refund->>'status'='eligible' AND refund->>'amountMinor'='1000','refund: '||refund::text;
 version:=refund->>'evidenceVersion';
 refund:=finance.refund_inspected_wallet_order(op,oid,item,gen_random_uuid(),version,'full_return_verified');
 ASSERT refund->>'status'='recorded','record refund: '||refund::text;
 ASSERT commerce.measured_quantity_projection(oid,item)=measured;
 ASSERT (SELECT amount_minor FROM finance.journal_entries WHERE idempotency_key='order_hold:'||oid::text)=1000;
END;
$$;
ROLLBACK;
