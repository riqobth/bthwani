-- Run after checkout_saleable_verify.sql in a disposable database.
BEGIN;
INSERT INTO identity.identity_links(provider_subject,person_id)
 VALUES('00000000-0000-4000-8000-000000902002',902002);
INSERT INTO identity.store_access_grants(person_id,store_id) VALUES(902002,902002);
DO $test$
DECLARE
 merchant uuid:='00000000-0000-4000-8000-000000902002';
 outsider uuid:='00000000-0000-4000-8000-000000902003';
 key uuid:=gen_random_uuid();
 initial jsonb; saved jsonb; current_state jsonb; public_offer jsonb; alternative bigint; category jsonb; product jsonb; measured jsonb; measured_id bigint;
BEGIN
 initial:=catalog.owner_offer_preparation_note(merchant,902002,902002);
 IF initial#>>'{identity,productId}' IS DISTINCT FROM '902003'
  OR initial#>>'{identity,variantId}' IS DISTINCT FROM '902004'
  OR initial#>>'{identity,title}' IS DISTINCT FROM 'Synthetic item'
  OR initial#>>'{identity,label}' IS DISTINCT FROM 'Unit'
  OR initial#>>'{identity,unit}' IS DISTINCT FROM 'unit'
  OR initial->>'revision' IS DISTINCT FROM '0' OR initial->>'enabled' IS DISTINCT FROM 'false'
  OR initial->>'stale' IS DISTINCT FROM 'false'
  OR catalog.offer_preparation_note_allowed(902002,902002)
  OR catalog.owner_offer_preparation_note(outsider,902002,902002)<>'404'::jsonb
  OR catalog.owner_offer_preparation_note(merchant,999999,902002)<>'404'::jsonb
  OR catalog.save_offer_preparation_note(outsider,902002,902002,key,0,initial->>'identityVersion',true)<>'404'::jsonb
 THEN RAISE EXCEPTION 'Default permission or scope invalid: %',initial; END IF;
 saved:=catalog.save_offer_preparation_note(merchant,902002,902002,key,0,initial->>'identityVersion',true);
 IF saved->>'revision' IS DISTINCT FROM '1' OR saved->>'enabled' IS DISTINCT FROM 'true'
  OR NOT catalog.offer_preparation_note_allowed(902002,902002)
  OR NOT catalog.lock_offer_preparation_note(902002,902002)
  OR (SELECT offer->>'preparationNoteAllowed' FROM catalog.public_store_items WHERE id=902002) IS DISTINCT FROM 'true'
  OR (SELECT offer->>'preparationNoteIdentityVersion' FROM catalog.public_store_items WHERE id=902002)
     IS DISTINCT FROM initial->>'identityVersion'
  OR catalog.offer_preparation_note_allowed(999999,902002)
  OR catalog.save_offer_preparation_note(merchant,902002,902002,key,0,initial->>'identityVersion',true)<>saved
  OR catalog.save_offer_preparation_note(merchant,902002,902002,key,0,initial->>'identityVersion',false)<>'409'::jsonb
  OR catalog.save_offer_preparation_note(merchant,902002,902002,gen_random_uuid(),0,initial->>'identityVersion',false)<>'409'::jsonb
 THEN RAISE EXCEPTION 'Permission save or replay failed: %',saved; END IF;
 -- Exercise the public Catalogue operation as the actual runtime role.
 -- Its private views and helper functions are owned by Catalogue.
 EXECUTE 'SET LOCAL ROLE scope_runtime';
 SELECT value INTO public_offer FROM jsonb_array_elements(catalog.public_catalogue(902002))
  WHERE value->>'id'='902002';
 EXECUTE 'RESET ROLE';
 IF public_offer->>'preparationNoteAllowed' IS DISTINCT FROM 'true'
  OR public_offer->>'preparationNoteIdentityVersion' IS DISTINCT FROM initial->>'identityVersion'
 THEN RAISE EXCEPTION 'Runtime public permission projection failed'; END IF;
 UPDATE catalog.store_items SET price_minor=price_minor+1,revision=revision+1 WHERE id=902002;
 IF NOT catalog.offer_preparation_note_allowed(902002,902002)
  OR catalog.owner_offer_preparation_note(merchant,902002,902002)->>'identityVersion' IS DISTINCT FROM initial->>'identityVersion'
 THEN RAISE EXCEPTION 'Price-only change invalidated permission'; END IF;
 INSERT INTO catalog.variants(product_id,label) VALUES(902003,'Alternative') RETURNING id INTO alternative;
 UPDATE catalog.store_skus SET variant_id=alternative WHERE id='00000000-0000-4000-8000-000000902005';
 UPDATE catalog.store_skus SET variant_id=902004 WHERE id='00000000-0000-4000-8000-000000902005';
 current_state:=catalog.owner_offer_preparation_note(merchant,902002,902002);
 IF current_state->>'stale' IS DISTINCT FROM 'true' OR current_state->>'enabled' IS DISTINCT FROM 'false'
  OR current_state->>'identityVersion'=initial->>'identityVersion'
  OR catalog.offer_preparation_note_allowed(902002,902002)
  OR catalog.lock_offer_preparation_note(902002,902002)
  OR catalog.save_offer_preparation_note(merchant,902002,902002,gen_random_uuid(),1,initial->>'identityVersion',true)<>'409'::jsonb
  OR catalog.save_offer_preparation_note(merchant,902002,902002,key,0,initial->>'identityVersion',true)<>saved
 THEN RAISE EXCEPTION 'Identity ABA or replay failed: %',current_state; END IF;
 saved:=catalog.save_offer_preparation_note(merchant,902002,902002,gen_random_uuid(),1,current_state->>'identityVersion',true);
 IF saved->>'revision' IS DISTINCT FROM '2' OR NOT catalog.offer_preparation_note_allowed(902002,902002)
 THEN RAISE EXCEPTION 'Reconfirmation failed'; END IF;
 saved:=catalog.save_offer_preparation_note(merchant,902002,902002,gen_random_uuid(),2,current_state->>'identityVersion',false);
 IF saved->>'revision' IS DISTINCT FROM '3' OR catalog.offer_preparation_note_allowed(902002,902002)
 THEN RAISE EXCEPTION 'Disable failed'; END IF;
 BEGIN
  UPDATE catalog.offer_preparation_note_policies SET enabled=true WHERE item_id=902002;
  RAISE EXCEPTION 'Policy history was mutable';
 EXCEPTION WHEN check_violation THEN NULL;
 END;
 -- Measured food Offers use the same permission and public projection.
 INSERT INTO operators.operators(id,person_id,state) VALUES(902003,902003,'active');
 category:=catalog.manage_product_category(outsider,'create',0,gen_random_uuid(),NULL,
  '{"nameAr":"تصنيف التحضير التجريبي","nameEn":"Preparation test","aliases":[],"active":true,"parentId":null,"sortOrder":10,"icon":"grid"}');
 product:=catalog.create_categorized_public_product(outsider,gen_random_uuid(),(category->>'id')::bigint,
  'منتج بالقياس','','غرام','{}','04006381333948');
 measured:=catalog.create_variable_sale_offer(merchant,902002,(product->>'variantId')::bigint,
  gen_random_uuid(),'mass',200,'USD',10000,true);
 measured_id:=(measured->>'itemId')::bigint;
 current_state:=catalog.owner_offer_preparation_note(merchant,902002,measured_id);
 IF catalog.public_variable_offer(902002,measured_id)->'preparationNoteAllowed' IS NOT NULL
 THEN RAISE EXCEPTION 'Measured permission defaulted on'; END IF;
 saved:=catalog.save_offer_preparation_note(merchant,902002,measured_id,gen_random_uuid(),0,current_state->>'identityVersion',true);
 IF saved->>'enabled' IS DISTINCT FROM 'true'
  OR catalog.public_variable_offer(902002,measured_id)->>'preparationNoteAllowed' IS DISTINCT FROM 'true'
  OR catalog.public_variable_offer(902002,measured_id)->>'preparationNoteIdentityVersion' IS DISTINCT FROM current_state->>'identityVersion'
 THEN RAISE EXCEPTION 'Measured permission not exposed'; END IF;
 UPDATE identity.store_access_grants SET revoked_at=clock_timestamp() WHERE person_id=902002 AND store_id=902002;
 IF catalog.owner_offer_preparation_note(merchant,902002,902002)<>'404'::jsonb
  OR catalog.save_offer_preparation_note(merchant,902002,902002,key,0,initial->>'identityVersion',true)<>'404'::jsonb
 THEN RAISE EXCEPTION 'Revoked actor retained access'; END IF;
END $test$;
ROLLBACK;
