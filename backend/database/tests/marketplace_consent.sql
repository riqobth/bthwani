\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (8991),(8992),(8993);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('89910000-0000-4000-8000-000000000001',8991),
 ('89920000-0000-4000-8000-000000000001',8992),
 ('89930000-0000-4000-8000-000000000001',8993);
INSERT INTO operators.operators(id,person_id,state) VALUES (8991,8991,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (8992,8992,'active');
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE
 op uuid:='89910000-0000-4000-8000-000000000001';
 owner uuid:='89920000-0000-4000-8000-000000000001';
 other uuid:='89930000-0000-4000-8000-000000000001';
 city bigint; area bigint; store bigint; banner bigint; general bigint; coupon bigint; campaign bigint; expired_coupon bigint; expired_campaign bigint; item bigint; variant bigint; preview jsonb;
BEGIN
 ASSERT NOT has_table_privilege('scope_runtime','merchants.store_drafts','SELECT,INSERT,UPDATE,DELETE');
 city:=geography.create_city(op,'YE','مدينة الموافقة');
 area:=geography.create_service_area(op,city,'منطقة الموافقة');
 store:=merchants.create_draft(owner,'89920000-0000-4000-8000-000000000002','متجر الموافقة');
 ASSERT merchants.set_marketplace_consent(other,store,1,true)=0;
 ASSERT merchants.set_marketplace_consent(owner,store,1,true)=2;
 ASSERT NOT EXISTS(SELECT FROM merchants.published_stores WHERE id=store);
 ASSERT merchants.save_draft(owner,store,1,'متجر الموافقة','عدن','شارع 1','بقالة','submitted')=2;
 ASSERT merchants.review_submission(op,store,2,'publish','مراجعة')=3;
 ASSERT merchants.set_store_availability(owner,store,1,true,'',true,true,next_service_area_ids=>ARRAY[area]::bigint[])=2;
 variant:=(catalog.save_shared_product(op,0,0,'صنف المتجر','','قطعة','{}','00000000000017')->>'variantId')::bigint;
 item:=(catalog.create_shared_catalogue_offer(owner,store,variant,'89920000-0000-4000-8000-000000000004','قطعة',500,'YER',10,true)->>'itemId')::bigint;
 ASSERT (catalog.public_gtin_catalogue(store,'00000000000017',true)->0->>'id')::bigint=item;
 ASSERT jsonb_array_length(catalog.marketplace_barcode_offers('00000000000017',0))=1;
 ASSERT (catalog.marketplace_barcode_offers('00000000000017',0)->0->>'id')::bigint=item;
 ASSERT catalog.marketplace_barcode_offers('00000000000017',item)='[]'::jsonb;
 ASSERT catalog.marketplace_barcode_offers('00000000000018',0)='[]'::jsonb;
 ASSERT EXISTS(SELECT FROM merchants.published_stores WHERE id=store);
 ASSERT EXISTS(SELECT FROM merchants.direct_stores d WHERE d.id=store AND EXISTS(SELECT FROM merchants.published_stores m WHERE m.id=d.id));
 banner:=(content.operator_create_banner('متجر','','زيارة','store:'||store,'accent','published',1)->>'id')::bigint;
 general:=(content.operator_create_banner('تصفح','','تصفح','browse','accent','published',2)->>'id')::bigint;
 ASSERT EXISTS(SELECT FROM jsonb_array_elements(content.list_published_banners()) b WHERE (b->>'id')::bigint=banner);
 coupon:=(promotions.create_store_coupon(owner,store,'VISIBILITY10','خصم','percent_bps',1000,NULL,0,NULL,true,NULL,NULL)->>'id')::bigint;
 campaign:=(promotions.create_campaign(owner,store,coupon,'حملة',now()-interval '1 day',now()+interval '1 day',true)->>'id')::bigint;
 PERFORM promotions.feature_campaign(op,campaign,1,true);
 ASSERT EXISTS(SELECT FROM jsonb_array_elements(promotions.featured_campaigns()) c WHERE (c->>'id')::bigint=campaign);
 ASSERT EXISTS(SELECT FROM jsonb_array_elements(promotions.public_campaign_page(0)) c WHERE (c->>'id')::bigint=campaign);
 preview:=promotions.public_campaign_detail(store,campaign,true);
 ASSERT preview->>'code'='VISIBILITY10' AND preview->>'discountType'='percent_bps'
  AND (preview->>'discountValue')::bigint=1000;
 ASSERT promotions.public_campaign_detail(store+1,campaign,true) IS NULL;
 ASSERT merchants.save_pickup_branch(owner,store,'89920000-0000-4000-8000-000000000003',0,'فرع','شارع 2',area,true,true)->>'id' = '89920000-0000-4000-8000-000000000003';
 ASSERT jsonb_array_length(merchants.public_pickup_locations(store))=1;
 ASSERT merchants.set_marketplace_consent(owner,store,2,false)=3;
 ASSERT catalog.marketplace_barcode_offers('00000000000017',0)='[]'::jsonb;
 ASSERT merchants.set_marketplace_consent(owner,store,2,false)=3;
 ASSERT catalog.marketplace_barcode_offers('00000000000017',0)='[]'::jsonb;
 ASSERT merchants.set_marketplace_consent(owner,store,1,true)=-1;
 ASSERT NOT EXISTS(SELECT FROM merchants.published_stores WHERE id=store);
 ASSERT NOT EXISTS(SELECT FROM jsonb_array_elements(content.list_published_banners()) b WHERE (b->>'id')::bigint=banner);
 ASSERT EXISTS(SELECT FROM jsonb_array_elements(content.list_published_banners()) b WHERE (b->>'id')::bigint=general);
 ASSERT NOT EXISTS(SELECT FROM jsonb_array_elements(promotions.featured_campaigns()) c WHERE (c->>'id')::bigint=campaign);
 ASSERT promotions.public_campaign_detail(store,campaign,true) IS NULL;
 ASSERT promotions.public_campaign_detail(store,campaign,false)->>'code'='VISIBILITY10';
 ASSERT EXISTS(SELECT FROM jsonb_array_elements(promotions.public_store_campaigns(store)) c WHERE (c->>'id')::bigint=campaign);
 ASSERT (promotions.validate_store_coupon(store,'VISIBILITY10',1000,'YER')->>'valid')::boolean;
 ASSERT EXISTS(SELECT FROM merchants.direct_stores WHERE id=store);
 ASSERT EXISTS(SELECT FROM merchants.direct_stores d WHERE d.id=store AND NOT EXISTS(SELECT FROM merchants.published_stores m WHERE m.id=d.id));
 ASSERT jsonb_array_length(merchants.public_pickup_locations(store))=1;
 ASSERT (catalog.public_catalogue_page(store,0)->0->>'id')::bigint=item;
 ASSERT catalog.public_catalogue_page(store,0)->0=catalog.public_gtin_catalogue(store,'00000000000017',true)->0;
 ASSERT (catalog.public_gtin_catalogue(store,'00000000000017',false)->0->>'priceMinor')::bigint=500;
 ASSERT merchants.review_submission(op,store,3,'publish_direct','')=-1;
 ASSERT merchants.set_marketplace_consent(owner,store,3,true)=4;
 ASSERT EXISTS(SELECT FROM merchants.published_stores WHERE id=store);
 ASSERT EXISTS(SELECT FROM jsonb_array_elements(content.list_published_banners()) b WHERE (b->>'id')::bigint=banner);
 ASSERT merchants.set_store_availability(owner,store,2,true,'',true,true,true,
  '[[{"opensAt":"22:00","closesAt":"02:00"}],[{"opensAt":"10:00","closesAt":"12:00"}],[],[],[],[],[]]'::jsonb,
  '["2030-01-07"]'::jsonb)=3;
 ASSERT merchants.next_store_opening(store,'2030-01-06 20:00+03')='2030-01-06 22:00+03'::timestamptz;
 ASSERT merchants.next_store_opening(store,'2030-01-06 23:00+03') IS NULL;
 ASSERT merchants.next_store_opening(store,'2030-01-07 00:30+03')='2030-01-13 22:00+03'::timestamptz;
 ASSERT merchants.set_store_availability(owner,store,3,true,'',true,true,true,
  '[[{"opensAt":"22:00","closesAt":"02:00"}],[],[],[],[],[],[]]'::jsonb,
  '["2030-01-06"]'::jsonb)=4;
 ASSERT merchants.next_store_opening(store,'2030-01-06 21:00+03')='2030-01-07 00:00+03'::timestamptz;
 preview:=merchants.preview_store_schedule(owner,store,false,'[[],[],[],[],[],[],[]]','[]','2030-01-06 21:00+03');
 ASSERT preview='{"savedOpen":false,"proposedOpen":true,"revision":"4"}'::jsonb;
 ASSERT merchants.preview_store_schedule(other,store,false,'[[],[],[],[],[],[],[]]','[]','2030-01-06 21:00+03')='404'::jsonb;
 ASSERT merchants.preview_store_schedule(owner,store,true,'[]','[]','2030-01-06 21:00+03')='400'::jsonb;
 ASSERT (SELECT revision FROM merchants.owner_availability WHERE provider_subject=owner AND store_id=store)=4;
 ASSERT merchants.set_store_availability(owner,store,4,false,'توقف',true,true)=5;
 ASSERT merchants.next_store_opening(store,'2030-01-06 21:00+03') IS NULL;
 ASSERT merchants.set_store_availability(owner,store,5,true,'',true,true,true,
  '[[],[],[],[],[],[],[]]'::jsonb)=6;
 ASSERT merchants.next_store_opening(store,'2030-01-06 21:00+03') IS NULL;
 preview:=merchants.preview_store_schedule(owner,store,true,
  '[[{"opensAt":"22:00","closesAt":"02:00"}],[],[],[],[],[],[]]','[]','2030-01-07 01:00+03');
 ASSERT preview='{"savedOpen":false,"proposedOpen":true,"revision":"6"}'::jsonb;
 ASSERT merchants.set_store_availability(owner,store,6,true,'',true,true,true,
  '[[{"opensAt":"22:00","closesAt":"02:00"}],[],[],[],[],[],[]]'::jsonb,'[]'::jsonb)=7;
 ASSERT merchants.store_schedule_open(store,'2030-01-07 01:00+03')=(preview->>'proposedOpen')::boolean;
 preview:=merchants.preview_store_area(owner,store,area,ARRAY[]::bigint[]);
 ASSERT preview=jsonb_build_object('areaActive',true,'savedCovered',true,'proposedCovered',false,'proposalValid',true,'revision','7');
 ASSERT merchants.preview_store_area(other,store,area,ARRAY[]::bigint[])='404'::jsonb;
 ASSERT merchants.preview_store_area(owner,store,area,ARRAY[area,area])='400'::jsonb;
 ASSERT (SELECT revision FROM merchants.owner_availability WHERE provider_subject=owner AND store_id=store)=7;
 ASSERT geography.update_service_area(op,area,1,'منطقة الموافقة',false)=2;
 preview:=merchants.preview_store_area(owner,store,area,ARRAY[area]);
 ASSERT preview=jsonb_build_object('areaActive',false,'savedCovered',false,'proposedCovered',false,'proposalValid',false,'revision','7');
 ASSERT geography.update_service_area(op,area,2,'منطقة الموافقة',true)=3;
 preview:=merchants.preview_store_area(owner,store,area,ARRAY[]::bigint[]);
 ASSERT merchants.set_store_availability(owner,store,7,true,'',true,true,next_service_area_ids=>ARRAY[]::bigint[])=8;
 ASSERT jsonb_array_length((SELECT service_areas FROM merchants.owner_availability WHERE provider_subject=owner AND store_id=store))=0;
 ASSERT NOT (merchants.preview_store_area(owner,store,area,ARRAY[]::bigint[])->>'savedCovered')::boolean;
 preview:=merchants.preview_branch_pickup(owner,store,'89920000-0000-4000-8000-000000000003',area,true,false);
 ASSERT preview=jsonb_build_object('storePublished',true,'pickupEnabled',true,'areaActive',true,
  'savedListed',true,'proposedListed',false,'revision','1');
 ASSERT merchants.preview_branch_pickup(other,store,'89920000-0000-4000-8000-000000000003',area,true,true)='404'::jsonb;
 ASSERT merchants.preview_branch_pickup(owner,store,'00000000-0000-0000-0000-000000000000',area,true,true)='400'::jsonb;
 preview:=merchants.preview_branch_pickup(owner,store,'89920000-0000-4000-8000-000000000005',area,true,true);
 ASSERT (preview->>'proposedListed')::boolean AND NOT (preview->>'savedListed')::boolean AND preview->>'revision'='0';
 ASSERT jsonb_array_length(merchants.public_pickup_locations(store))=1;
 ASSERT merchants.set_store_availability(owner,store,8,true,'',false,true)=9;
 preview:=merchants.preview_branch_pickup(owner,store,'89920000-0000-4000-8000-000000000003',area,true,true);
 ASSERT NOT (preview->>'pickupEnabled')::boolean AND NOT (preview->>'savedListed')::boolean
  AND NOT (preview->>'proposedListed')::boolean;
 ASSERT merchants.set_store_availability(owner,store,9,true,'',true,true)=10;
 ASSERT geography.update_service_area(op,area,3,'منطقة الموافقة',false)=4;
 preview:=merchants.preview_branch_pickup(owner,store,'89920000-0000-4000-8000-000000000003',area,true,true);
 ASSERT NOT (preview->>'areaActive')::boolean AND NOT (preview->>'savedListed')::boolean
  AND NOT (preview->>'proposedListed')::boolean;
 ASSERT jsonb_array_length(merchants.public_pickup_locations(store))=0;
 expired_coupon:=(promotions.create_store_coupon(owner,store,'EXPIRED10','خصم منتهي','percent_bps',1000,NULL,0,NULL,true,
  now()-interval '3 days',now()-interval '2 days')->>'id')::bigint;
 expired_campaign:=(promotions.create_campaign(owner,store,expired_coupon,'حملة منتهية',now()-interval '1 day',now()+interval '1 day',true)->>'id')::bigint;
 ASSERT promotions.public_campaign_detail(store,expired_campaign,false) IS NULL;
 PERFORM promotions.set_store_coupon_active(owner,store,coupon,1,false);
 ASSERT promotions.public_campaign_detail(store,campaign,false) IS NULL;
 PERFORM promotions.set_store_coupon_active(owner,store,coupon,2,true);
 ASSERT promotions.public_campaign_detail(store,campaign,false) IS NOT NULL;
 PERFORM promotions.update_store_campaign(owner,store,campaign,2,false,true);
 ASSERT promotions.public_campaign_detail(store,campaign,false) IS NULL;
END;
$$;
ROLLBACK;
