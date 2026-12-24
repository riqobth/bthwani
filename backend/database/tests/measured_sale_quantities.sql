\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (19826001),(19826002),(19826003),(19826004);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('19826001-0000-4000-8000-000000000001',19826001),
 ('19826002-0000-4000-8000-000000000001',19826002),
 ('19826003-0000-4000-8000-000000000001',19826003),
 ('19826004-0000-4000-8000-000000000001',19826004);
INSERT INTO operators.operators(id,person_id,state) VALUES (19826001,19826001,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (19826002,19826002,'active');
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE
 op uuid:='19826001-0000-4000-8000-000000000001';
 merchant uuid:='19826002-0000-4000-8000-000000000001';
 customer uuid:='19826003-0000-4000-8000-000000000001';
 other uuid:='19826004-0000-4000-8000-000000000001';
 store bigint; city bigint; area bigint; v bigint; item bigint; stock uuid; rev bigint; oid bigint;
 request uuid:=gen_random_uuid(); create_request uuid:=gen_random_uuid(); update_request uuid:=gen_random_uuid();
 j jsonb; k jsonb; measured jsonb; r jsonb;
 central jsonb:=jsonb_build_object('name','Measured store','city','Aden','address','Street');
BEGIN
 store:=merchants.create_draft(merchant,gen_random_uuid(),'Measured store');
 ASSERT merchants.save_draft(merchant,store,1,'Measured store','Aden','Street','Grocery','submitted')=2;
 ASSERT merchants.review_submission(op,store,2,'publish','')=3;
 city:=geography.create_city(op,'YE','Measured city');
 area:=geography.create_service_area(op,city,'Measured area');
 ASSERT merchants.set_store_availability(merchant,store,1,true,'',true,true,next_service_area_ids=>ARRAY[area]::bigint[])=2;
 j:=catalog.save_shared_product(op,0,0,'Rice','Brand','Bulk','{}','00000000000017');
 v:=(j->>'variantId')::bigint; ASSERT v>0;
 ASSERT catalog.create_variable_sale_offer(other,store,v,create_request,'mass',2500,'YER',2000,true) IS NULL;
 j:=catalog.create_variable_sale_offer(merchant,store,v,create_request,'mass',2500,'YER',2000,true);
 ASSERT jsonb_typeof(j)='object', 'create variable: '||j::text;
 item:=(j->>'itemId')::bigint; ASSERT item>0;
 ASSERT catalog.create_variable_sale_offer(merchant,store,v,create_request,'mass',2500,'YER',2000,true)=j;
 ASSERT catalog.create_variable_sale_offer(merchant,store,v,create_request,'volume',2500,'YER',2000,true)='409'::jsonb;
 j:=catalog.owner_variable_offer(merchant,store,item);
 ASSERT j->>'kind'='mass' AND j->>'baseUnit'='غ' AND j->>'rateMinor'='2500', 'owner: '||coalesce(j::text,'null');
 stock:=(j->>'stockId')::uuid; rev:=(j->>'revision')::bigint;
 ASSERT jsonb_array_length(catalog.owner_variable_offers(merchant,store,0))=1;
 ASSERT jsonb_array_length(catalog.owner_variable_offers(other,store,0))=0;
 ASSERT catalog.owner_variable_offer(other,store,item) IS NULL;
 j:=catalog.public_variable_offer(store,item);
 ASSERT j->>'availableBase'='2000' AND j->>'centralAvailableBase'='2000' AND j->'pickupStock'='[]'::jsonb,
   'public: '||coalesce(j::text,'null');
 ASSERT jsonb_array_length(catalog.public_variable_offers(store,0,NULL))=1;
 ASSERT jsonb_array_length(catalog.public_variable_offers(store,0,'00000000000017'))=1;
 ASSERT jsonb_array_length(catalog.public_catalogue_page(store,0))=0;
 ASSERT jsonb_array_length(catalog.public_catalogue_lookup(store,ARRAY[item]))=0;
 ASSERT jsonb_array_length(catalog.public_catalogue_with_pickup(store))=0;
 ASSERT jsonb_array_length(catalog.public_gtin_catalogue(store,'00000000000017',true))=0;
 ASSERT NOT EXISTS(SELECT FROM catalog.owner_items WHERE id=item);
 ASSERT commerce.create_order_with_saved_address(customer,store,gen_random_uuid(),ARRAY[item],ARRAY[1],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet',false,NULL,NULL,NULL)=-3;
 ASSERT commerce.create_measured_pickup_order(customer,store,gen_random_uuid(),item,'mass',400,rev,2500,'YER',NULL,NULL,NULL)=-2;
 ASSERT commerce.create_measured_pickup_order(customer,store,gen_random_uuid(),item,'mass',400,rev,2500,'YER',NULL,NULL,
   jsonb_set(central,'{address}','"Different"'))=-1;
 ASSERT commerce.create_measured_pickup_order(other,store,gen_random_uuid(),item,'volume',400,rev,2500,'YER',NULL,NULL,central)=-1;
 ASSERT commerce.create_measured_pickup_order(customer,store,gen_random_uuid(),item,'mass',1,rev,2501,'YER',NULL,NULL,central)=-2;
 ASSERT commerce.create_measured_pickup_order(customer,store,gen_random_uuid(),item,'mass',0,rev,2500,'YER',NULL,NULL,central)=-2;
 ASSERT commerce.create_measured_pickup_order(customer,store,gen_random_uuid(),item,'mass',1,rev,2500,'YER',NULL,NULL,central)=-2;
 oid:=commerce.create_measured_pickup_order(customer,store,request,item,'mass',400,rev,2500,'YER',NULL,NULL,central);
 ASSERT oid>0, 'checkout result '||oid;
 ASSERT (SELECT pickup_location FROM commerce.customer_orders WHERE provider_subject=customer AND id=oid)=central;
 ASSERT commerce.create_measured_pickup_order(customer,store,request,item,'mass',400,rev,2500,'YER',NULL,NULL,
   jsonb_set(central,'{address}','"Different"'))=-1;
 ASSERT commerce.create_measured_pickup_order(customer,store,request,item,'mass',400,rev,2500,'YER',NULL,NULL,central)=oid;
 ASSERT commerce.create_measured_pickup_order(customer,store,request,item,'mass',800,rev,2500,'YER',NULL,NULL,central)=-1;
 ASSERT commerce.create_order_with_saved_address(customer,store,request,ARRAY[item],ARRAY[1],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet',false,NULL,NULL,NULL)=-1;
 SELECT measured_quantity INTO measured FROM commerce.customer_order_items WHERE provider_subject=customer AND order_id=oid;
 ASSERT measured->>'requestedBase'='400' AND measured->>'amountMinor'='1000', 'projection: '||coalesce(measured::text,'null');
 ASSERT (SELECT measured_quantity=measured FROM commerce.store_order_items x WHERE x.provider_subject=merchant AND x.order_id=oid);
 ASSERT (SELECT measured_quantity=measured FROM commerce.operator_order_items x WHERE x.order_id=oid);
 ASSERT NOT EXISTS(SELECT FROM commerce.customer_order_items x WHERE x.provider_subject=other AND x.order_id=oid);
 ASSERT commerce.create_measured_pickup_order(customer,store,gen_random_uuid(),item,'mass',2000,rev,2500,'YER',NULL,NULL,central)=-3;
 j:=catalog.owner_variable_offer(merchant,store,item); rev:=(j->>'revision')::bigint;
 ASSERT catalog.update_item(merchant,store,item,rev,'Rice','غ',2500,'YER',1500,true)=0;
 ASSERT inventory.receive_stock(merchant,store,item,gen_random_uuid(),stock,10,'unsafe')='404'::jsonb;
 ASSERT inventory.receive_measured_stock(other,store,item,'mass',gen_random_uuid(),stock,10,'denied')='404'::jsonb;
 r:=inventory.receive_measured_stock(merchant,store,item,'mass',gen_random_uuid(),stock,50,'measured receipt');
 ASSERT jsonb_typeof(r)='object', 'receive: '||r::text;
 rev:=(catalog.owner_variable_offer(merchant,store,item)->>'revision')::bigint;
 j:=catalog.update_variable_sale_offer(merchant,store,item,update_request,rev,'mass',3000,'YER',false);
 ASSERT j->>'revision' IS NOT NULL, 'update: '||j::text;
 ASSERT catalog.update_variable_sale_offer(merchant,store,item,update_request,rev,'mass',3000,'YER',false)=j;
 ASSERT catalog.update_variable_sale_offer(merchant,store,item,update_request,rev,'mass',3001,'YER',false)='409'::jsonb;
 ASSERT catalog.public_variable_offer(store,item) IS NULL;
 ASSERT catalog.owner_variable_offer(merchant,store,item) IS NOT NULL;
 -- Re-enable at the new rate, then reject an old terms revision even
 -- when the caller supplies the current rate.
 r:=catalog.update_variable_sale_offer(merchant,store,item,gen_random_uuid(),
   (j->>'revision')::bigint,'mass',3000,'YER',true);
 ASSERT r->>'revision' IS NOT NULL;
 ASSERT commerce.create_measured_pickup_order(customer,store,gen_random_uuid(),item,'mass',400,
   rev,3000,'YER',NULL,NULL,central)=-1;

 ASSERT commerce.create_measured_pickup_order(customer,store,request,item,'mass',400,
   (measured->>'offerRevision')::bigint,2500,'YER',NULL,NULL,central)=oid;
END;
$$;
ROLLBACK;
