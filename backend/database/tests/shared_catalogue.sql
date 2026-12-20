\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (8981),(8982),(8983),(8984);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('89810000-0000-4000-8000-000000000001',8981),
 ('89820000-0000-4000-8000-000000000001',8982),
 ('89830000-0000-4000-8000-000000000001',8983),
 ('89840000-0000-4000-8000-000000000001',8984);
INSERT INTO operators.operators(id,person_id,state) VALUES (8981,8981,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (8982,8982,'active'),(8983,8983,'active');
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE
 op uuid:='89810000-0000-4000-8000-000000000001';
 a uuid:='89820000-0000-4000-8000-000000000001';
 b uuid:='89830000-0000-4000-8000-000000000001';
 other uuid:='89840000-0000-4000-8000-000000000001';
 ka uuid:='89820000-0000-4000-8000-000000000003';
 kb uuid:='89830000-0000-4000-8000-000000000003';
 sa bigint; sb bigint; product bigint; variant bigint; ia bigint; ib bigint; private_item bigint; j jsonb;
 city bigint; area bigint; order_id bigint;
BEGIN
 sa:=merchants.create_draft(a,'89820000-0000-4000-8000-000000000002','متجر أ');
 sb:=merchants.create_draft(b,'89830000-0000-4000-8000-000000000002','متجر ب');
 ASSERT catalog.save_shared_product(a,0,0,'حليب','علامة','لتر','{}','00000000000017') IS NULL;
 j:=catalog.save_shared_product(op,0,0,'حليب','علامة','لتر','{"volume":"1L"}','00000000000017');
 product:=(j->>'productId')::bigint; variant:=(j->>'variantId')::bigint;
 ASSERT product>0 AND variant>0;
 ASSERT catalog.save_shared_product(op,0,0,'مكرر','','لتر','{}','00000000000017')='409'::jsonb;
 ASSERT catalog.shared_catalogue_page(a,NULL,'',0) IS NULL;
 ASSERT catalog.shared_catalogue_page(a,sb,'',0) IS NULL;
 ASSERT jsonb_array_length(catalog.shared_catalogue_page(a,sa,'00000000000017',0))=1;
 ASSERT catalog.create_shared_catalogue_offer(other,sa,variant,ka,'قطعة',100,'YER',10,true) IS NULL;
 j:=catalog.create_shared_catalogue_offer(a,sa,variant,ka,'قطعة',100,'YER',10,true);
 ia:=(j->>'itemId')::bigint; ASSERT ia>0;
 ASSERT catalog.create_shared_catalogue_offer(a,sa,variant,ka,'قطعة',100,'YER',10,true)=j;
 ASSERT catalog.create_item(a,sa,ka,'حليب · لتر','قطعة',100,'YER',10,true)=-1;
 ASSERT catalog.create_shared_catalogue_offer(a,sa,variant,ka,'قطعة',101,'YER',10,true)='409'::jsonb;
 ASSERT catalog.create_shared_catalogue_offer(a,sa,variant,'89820000-0000-4000-8000-000000000004','قطعة',100,'YER',10,true)='409'::jsonb;
 j:=catalog.create_shared_catalogue_offer(b,sb,variant,kb,'قطعة',200,'YER',20,true);
 ib:=(j->>'itemId')::bigint; ASSERT ib>0 AND ib<>ia;
 ASSERT catalog.shared_variant_stores(a,variant,0) IS NULL;
 ASSERT jsonb_array_length(catalog.shared_variant_stores(op,variant,0))=2;
 ASSERT jsonb_array_length(catalog.shared_variant_stores(op,variant,sa))=1;
 private_item:=catalog.create_item(a,sa,'89820000-0000-4000-8000-000000000005','خاص','قطعة',300,'YER',5,true);
 ASSERT private_item>0;
 ASSERT catalog.owner_gtin(a,sa,ia)='00000000000017';
 ASSERT catalog.set_owner_gtin(a,sa,ia,'00000000000017','')=409;
 ASSERT catalog.update_shared_product(a,product,1,'اسم جديد','علامة') IS NULL;
 ASSERT catalog.update_shared_product(op,product,1,'اسم جديد','علامة')->>'revision'='2';
 ASSERT catalog.update_shared_product(op,product,1,'تعارض','علامة')='409'::jsonb;
 ASSERT EXISTS(SELECT FROM catalog.owner_items WHERE id=ia AND title='اسم جديد · لتر' AND price_minor=100 AND stock_qty=10 AND revision=2);
 ASSERT EXISTS(SELECT FROM catalog.owner_items WHERE id=ib AND title='اسم جديد · لتر' AND price_minor=200 AND stock_qty=20 AND revision=2);
 ASSERT EXISTS(SELECT FROM catalog.owner_items WHERE id=private_item AND title='خاص' AND revision=1);
 ASSERT NOT EXISTS(SELECT FROM catalog.owner_items WHERE provider_subject=a AND id=ib);
 ASSERT jsonb_array_length(catalog.shared_catalogue_page(op,NULL,'اسم جديد',0))=1;
 ASSERT catalog.set_owner_gtin(a,sa,private_item,'','00000000000024')=200;
 ASSERT catalog.update_shared_variant(a,variant,2,'٢ لتر','{}','') IS NULL;
 ASSERT catalog.update_shared_variant(op,variant,2,'٢ لتر','{}','00000000000024')='409'::jsonb;
 j:=catalog.update_shared_variant(op,variant,2,'٢ لتر','{"volume":2}','00000000000017');
 ASSERT j->>'revision'='3' AND j->>'label'='٢ لتر';
 ASSERT EXISTS(SELECT FROM catalog.owner_items WHERE id=ia AND title='اسم جديد · ٢ لتر' AND price_minor=100 AND stock_qty=10 AND revision=3);
 ASSERT EXISTS(SELECT FROM catalog.owner_items WHERE id=ib AND title='اسم جديد · ٢ لتر' AND price_minor=200 AND stock_qty=20 AND revision=3);
 ASSERT catalog.update_shared_variant(op,variant,2,'قديم','{}','')='409'::jsonb;
 ASSERT catalog.save_shared_product(op,product,3,'اسم مختلف','علامة','نصف لتر','{}','')='409'::jsonb;
 j:=catalog.save_shared_product(op,product,3,'اسم جديد','علامة','نصف لتر','{}','');
 ASSERT j->>'productId'=product::text AND j->>'revision'='4';
 ASSERT catalog.link_shared_identity(b,sa,private_item,(j->>'variantId')::bigint,1) IS NULL;
 ASSERT catalog.link_shared_identity(a,sa,private_item,(j->>'variantId')::bigint,1)='409'::jsonb;
 ASSERT catalog.set_owner_gtin(a,sa,private_item,'00000000000024','')=200;
 ASSERT catalog.link_shared_identity(a,sa,private_item,(j->>'variantId')::bigint,1)->>'itemId'=private_item::text;
 ASSERT catalog.link_shared_identity(a,sa,private_item,(j->>'variantId')::bigint,1)->>'itemId'=private_item::text;
 ASSERT EXISTS(SELECT FROM catalog.owner_items WHERE id=private_item AND title='اسم جديد · نصف لتر' AND price_minor=300 AND stock_qty=5 AND revision=2);
 ASSERT catalog.create_item(a,sa,'89820000-0000-4000-8000-000000000005','خاص','قطعة',300,'YER',5,true)=private_item;
 ASSERT catalog.create_shared_catalogue_offer(a,sa,(j->>'variantId')::bigint,
  '89820000-0000-4000-8000-000000000005','قطعة',300,'YER',5,true)='409'::jsonb;
 city:=geography.create_city(op,'YE','مدينة الكتالوج');
 area:=geography.create_service_area(op,city,'منطقة الكتالوج');
 ASSERT merchants.save_draft(a,sa,1,'متجر أ','مدينة الكتالوج','شارع','بقالة','submitted')=2;
 ASSERT merchants.review_submission(op,sa,2,'publish_direct','')=3;
 ASSERT merchants.set_store_availability(a,sa,1,true,'',true,true,next_service_area_ids=>ARRAY[area]::bigint[])=2;
 order_id:=commerce.create_order(other,sa,'89840000-0000-4000-8000-000000000009',ARRAY[ia]::bigint[],ARRAY[1]);
 ASSERT order_id>0;
 ASSERT catalog.update_shared_product(op,product,4,'اسم بعد الطلب','علامة')->>'revision'='5';
 ASSERT EXISTS(SELECT FROM catalog.owner_items WHERE id=ia AND title='اسم بعد الطلب · ٢ لتر' AND price_minor=100 AND stock_qty=9);
 ASSERT EXISTS(SELECT FROM catalog.owner_items WHERE id=ib AND title='اسم بعد الطلب · ٢ لتر' AND price_minor=200 AND stock_qty=20);
 ASSERT EXISTS(SELECT FROM jsonb_array_elements(catalog.public_catalogue_page(sa,0)) x
  WHERE x->>'title'='اسم بعد الطلب · ٢ لتر' AND (x->>'id')::bigint=ia);
 ASSERT EXISTS(SELECT FROM jsonb_array_elements(catalog.public_gtin_catalogue(sa,'00000000000017',true)) x
  WHERE x->>'title'='اسم بعد الطلب · ٢ لتر' AND (x->>'id')::bigint=ia);
END;
$$;
RESET ROLE;
DO $$
BEGIN
 ASSERT EXISTS(SELECT FROM commerce.order_items i JOIN commerce.orders o ON o.id=i.order_id
  WHERE o.request_id='89840000-0000-4000-8000-000000000009'
  AND i.title='اسم جديد · ٢ لتر' AND i.unit_price_minor=100 AND i.quantity=1);
END;
$$;
ROLLBACK;
