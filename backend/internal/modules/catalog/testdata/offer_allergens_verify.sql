-- All changes use synthetic fixtures and roll back with the transaction.
BEGIN;
INSERT INTO identity.identity_links(provider_subject,person_id)
 VALUES('00000000-0000-4000-8000-000000902002',902002);
INSERT INTO identity.store_access_grants(person_id,store_id) VALUES(902002,902002);
DO $test$
DECLARE
 merchant uuid:='00000000-0000-4000-8000-000000902002';
 other uuid:='00000000-0000-4000-8000-000000902003';
 op uuid:='00000000-0000-4000-8000-000000000101';
 key uuid:=gen_random_uuid(); original text; current_version text; state jsonb; saved jsonb; pub jsonb;
 declaration jsonb:='{"contains":["حليب"],"mayContain":["لوز"]}';
 category jsonb; product jsonb; measured jsonb; measured_id bigint; ledger bigint; orders bigint; stock bigint; alternative bigint;
BEGIN
 SELECT count(*) INTO ledger FROM finance.journal_entries;
 SELECT count(*) INTO orders FROM commerce.orders;
 SELECT sum(available_qty) INTO stock FROM inventory.stock;
 IF has_table_privilege('scope_runtime','catalog.offer_allergen_declarations','SELECT')
  OR has_table_privilege('scope_runtime','catalog.offer_allergen_declarations','INSERT')
  OR has_function_privilege('scope_runtime','catalog.allergen_identity_version(bigint)','EXECUTE')
  OR has_function_privilege('scope_runtime','catalog.lock_allergen_identity(bigint)','EXECUTE')
 THEN RAISE EXCEPTION 'Private allergen sources are exposed'; END IF;
 state:=catalog.owner_offer_allergens(merchant,902002,902002);
 original:=state->>'identityVersion';
 pub:=catalog.public_offer_allergens(902002,902002);
 IF original !~ '^[a-f0-9]{64}$' OR state->>'revision'<>'0' OR state->'declaration'<>'null'::jsonb
  OR state#>>'{identity,productId}'<>'902003' OR state#>>'{identity,variantId}'<>'902004'
  OR state#>>'{identity,label}'<>'Unit' OR state#>>'{identity,unit}'<>'unit'
  OR state->>'stale'<>'false' OR pub->>'kind'<>'fixed' OR pub->'declaration'<>'null'::jsonb
  OR catalog.owner_offer_allergens(other,902002,902002)<>'404'::jsonb
  OR catalog.save_offer_allergens(other,902002,902002,key,0,original,declaration)<>'404'::jsonb
  OR catalog.public_offer_allergens(902003,902002)<>'404'::jsonb
 THEN RAISE EXCEPTION 'Initial visibility or authorization failed: %, %',state,pub; END IF;
 IF pub#>'{offer,productTitle}' IS DISTINCT FROM catalog.public_related_catalogue(902002,902002,0)#>'{0,productTitle}'
  OR pub#>'{offer,optionLabel}' IS DISTINCT FROM catalog.public_related_catalogue(902002,902002,0)#>'{0,optionLabel}'
 THEN RAISE EXCEPTION 'Public detail and related offer identity disagree'; END IF;
 IF catalog.valid_allergen_declaration('null'::jsonb)
  OR catalog.valid_allergen_declaration('{"contains":[],"mayContain":[]}')
  OR catalog.valid_allergen_declaration('{"contains":["Milk"],"mayContain":["milk"]}')
  OR catalog.valid_allergen_declaration('{"contains":[" milk"],"mayContain":[]}')
  OR catalog.valid_allergen_declaration(jsonb_build_object('contains',jsonb_build_array(chr(160)||'milk'),'mayContain','[]'::jsonb))
  OR catalog.valid_allergen_declaration(jsonb_build_object('contains',jsonb_build_array('mi'||chr(159)||'lk'),'mayContain','[]'::jsonb))
  OR catalog.valid_allergen_declaration(jsonb_build_object('contains',jsonb_build_array(chr(65533)),'mayContain','[]'::jsonb))
  OR catalog.valid_allergen_declaration('{"contains":[1],"mayContain":[]}')
  OR catalog.valid_allergen_declaration('{"contains":["milk"],"mayContain":[],"extra":1}')
  OR NOT catalog.valid_allergen_declaration(declaration) OR NOT catalog.valid_allergen_declaration(NULL)
 THEN RAISE EXCEPTION 'Declaration validation failed'; END IF;
 saved:=catalog.save_offer_allergens(merchant,902002,902002,key,0,original,declaration);
 IF saved->>'revision'<>'1' OR saved->'declaration'<>declaration
  OR catalog.save_offer_allergens(merchant,902002,902002,key,0,original,declaration)<>saved
  OR catalog.save_offer_allergens(merchant,902002,902002,key,0,original,NULL)<>'409'::jsonb
  OR catalog.save_offer_allergens(merchant,902002,902002,gen_random_uuid(),0,original,declaration)<>'409'::jsonb
  OR catalog.public_offer_allergens(902002,902002)->'declaration'<>declaration
 THEN RAISE EXCEPTION 'Save, replay, conflict or readback failed: %',saved; END IF;
 BEGIN
  UPDATE catalog.offer_allergen_declarations SET declaration=NULL WHERE item_id=902002;
  RAISE EXCEPTION 'Declaration history was mutable';
 EXCEPTION WHEN check_violation THEN NULL;
 END;
 BEGIN
  DELETE FROM catalog.offer_allergen_declarations WHERE item_id=902002;
  RAISE EXCEPTION 'Declaration history could be deleted';
 EXCEPTION WHEN check_violation THEN NULL;
 END;
 UPDATE catalog.store_items SET price_minor=price_minor+1 WHERE id=902002;
 IF catalog.owner_offer_allergens(merchant,902002,902002)->>'identityVersion'<>original
 THEN RAISE EXCEPTION 'Price change invalidated product identity'; END IF;
 -- Restoring the old variant must not resurrect an old declaration.
 INSERT INTO catalog.variants(product_id,label) VALUES (902003,'Alternative') RETURNING id INTO alternative;
 UPDATE catalog.store_skus SET variant_id=alternative WHERE id='00000000-0000-4000-8000-000000902005';
 IF catalog.owner_offer_allergens(merchant,902002,902002)#>>'{identity,label}'<>'Alternative'
  OR catalog.public_offer_allergens(902002,902002)->'declaration'<>'null'::jsonb
 THEN RAISE EXCEPTION 'Current identity was not returned after reassignment'; END IF;
 UPDATE catalog.store_skus SET variant_id=902004 WHERE id='00000000-0000-4000-8000-000000902005';
 state:=catalog.owner_offer_allergens(merchant,902002,902002);
 current_version:=state->>'identityVersion';
 IF current_version=original OR state->>'stale'<>'true' OR state->'declaration'<>declaration
  OR catalog.public_offer_allergens(902002,902002)->'declaration'<>'null'::jsonb
  OR catalog.save_offer_allergens(merchant,902002,902002,gen_random_uuid(),1,original,declaration)<>'409'::jsonb
  OR catalog.save_offer_allergens(merchant,902002,902002,key,0,original,declaration)<>saved
 THEN RAISE EXCEPTION 'Identity ABA or historical replay failed: %',state; END IF;
 saved:=catalog.save_offer_allergens(merchant,902002,902002,gen_random_uuid(),1,current_version,declaration);
 IF saved->>'revision'<>'2' OR catalog.owner_offer_allergens(merchant,902002,902002)->>'stale'<>'false'
  OR catalog.public_offer_allergens(902002,902002)->'declaration'<>declaration
 THEN RAISE EXCEPTION 'Reconfirmation failed'; END IF;
 saved:=catalog.save_offer_allergens(merchant,902002,902002,gen_random_uuid(),2,current_version,NULL);
 IF saved->>'revision'<>'3' OR saved->'declaration'<>'null'::jsonb
  OR catalog.public_offer_allergens(902002,902002)->'declaration'<>'null'::jsonb
 THEN RAISE EXCEPTION 'Clear did not restore unknown state'; END IF;
 UPDATE identity.store_access_grants SET revoked_at=clock_timestamp() WHERE person_id=902002 AND store_id=902002;
 IF catalog.owner_offer_allergens(merchant,902002,902002)<>'404'::jsonb
  OR catalog.save_offer_allergens(merchant,902002,902002,key,0,original,declaration)<>'404'::jsonb
 THEN RAISE EXCEPTION 'Revoked Merchant could read or replay'; END IF;
 UPDATE identity.store_access_grants SET revoked_at=NULL WHERE person_id=902002 AND store_id=902002;
 IF (SELECT sum(available_qty) FROM inventory.stock)<>stock THEN
  RAISE EXCEPTION 'Declaration changed stock'; END IF;
 category:=catalog.manage_product_category(op,'create',0,gen_random_uuid(),NULL,
  '{"nameAr":"تصنيف الحساسية التجريبي","nameEn":"Allergen test","aliases":[],"active":true,"parentId":null,"sortOrder":10,"icon":"grid"}');
 product:=catalog.create_categorized_public_product(op,gen_random_uuid(),(category->>'id')::bigint,
  'منتج بالقياس','','غرام','{}','04006381333948');
 measured:=catalog.create_variable_sale_offer(merchant,902002,(product->>'variantId')::bigint,
  gen_random_uuid(),'mass',200,'USD',10000,true);
 measured_id:=(measured->>'itemId')::bigint;
 SELECT sum(available_qty) INTO stock FROM inventory.stock;
 state:=catalog.owner_offer_allergens(merchant,902002,measured_id);
 saved:=catalog.save_offer_allergens(merchant,902002,measured_id,gen_random_uuid(),0,state->>'identityVersion',declaration);
 pub:=catalog.public_offer_allergens(902002,measured_id);
 IF saved->>'revision'<>'1' OR pub->>'kind'<>'measured' OR pub->'declaration'<>declaration
  OR (pub#>>'{offer,itemId}')::bigint<>measured_id
 THEN RAISE EXCEPTION 'Measured declaration failed: %, %',saved,pub; END IF;
 UPDATE catalog.products SET title='عنوان جديد',revision=revision+1 WHERE id=(product->>'productId')::bigint;
 IF catalog.public_offer_allergens(902002,measured_id)->'declaration'<>'null'::jsonb
  OR catalog.owner_offer_allergens(merchant,902002,measured_id)->>'stale'<>'true'
 THEN RAISE EXCEPTION 'Changed product kept a declaration'; END IF;
 UPDATE catalog.store_items SET available=false WHERE id=902002;
 IF catalog.public_offer_allergens(902002,902002)<>'404'::jsonb
  OR (SELECT count(*) FROM finance.journal_entries)<>ledger OR (SELECT count(*) FROM commerce.orders)<>orders
  OR (SELECT sum(available_qty) FROM inventory.stock)<>stock
 THEN RAISE EXCEPTION 'Withdrawal or unrelated financial/stock invariants failed'; END IF;
END;
$test$;
ROLLBACK;
