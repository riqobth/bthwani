-- Run after checkout_saleable_verify.sql in a disposable database.
BEGIN;
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES('00000000-0000-4000-8000-000000902002',902002);
INSERT INTO identity.store_access_grants(person_id,store_id) VALUES(902002,902002);
DO $test$
DECLARE
 customer uuid:='00000000-0000-4000-8000-000000902001';
 merchant uuid:='00000000-0000-4000-8000-000000902002';
 outsider uuid:='00000000-0000-4000-8000-000000902003';
 key uuid:=gen_random_uuid(); permission jsonb; reviewed jsonb; o bigint; second bigint; revised jsonb;
 alternative bigint; new_version text; version text; prior_key uuid;
BEGIN
 IF NOT commerce.valid_preparation_note('بدون ملح') OR NOT commerce.valid_preparation_note(repeat('أ',300))
  OR commerce.valid_preparation_note(repeat('أ',301)) OR commerce.valid_preparation_note(' نص')
  OR commerce.valid_preparation_note(U&'\00A0نص') OR commerce.valid_preparation_note(E'نص\nآخر')
 THEN RAISE EXCEPTION 'Note validation failed'; END IF;
 permission:=catalog.owner_offer_preparation_note(merchant,902002,902002);
 version:=permission->>'identityVersion';
 PERFORM catalog.save_offer_preparation_note(merchant,902002,902002,gen_random_uuid(),0,version,true);
 IF (SELECT offer->>'preparationNoteIdentityVersion' FROM catalog.public_store_items WHERE id=902002) IS DISTINCT FROM version
 THEN RAISE EXCEPTION 'Public identity fence missing'; END IF;
 reviewed:=jsonb_build_object('requestId',key,'storeId',902002,'items',jsonb_build_array(
  jsonb_build_object('itemId',902002,'preparationNote',jsonb_build_object('text','بدون ملح','identityVersion',version))));
 IF commerce.save_checkout_attempt(customer,key,reviewed)<>1 THEN RAISE EXCEPTION 'Could not save review'; END IF;
 o:=commerce.create_order_on_stock_typed(customer,902002,key,ARRAY[902002::bigint],ARRAY[1],NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL);
 IF o<=0 THEN RAISE EXCEPTION 'Order creation failed %',o; END IF;
 IF commerce.bind_order_preparation_notes(outsider,o,key,reviewed)<>-1
  OR commerce.bind_order_preparation_notes(customer,o,key,jsonb_set(reviewed,'{items,0,preparationNote,text}','" نص"'))<>-2
  OR commerce.bind_order_preparation_notes(customer,o,key,jsonb_set(reviewed,'{items,0,preparationNote,text}','"مختلف"'))<>-1
  OR commerce.bind_order_preparation_notes(customer,o,key,reviewed)<>1
 THEN RAISE EXCEPTION 'Binding authorization or validation failed'; END IF;
 IF (SELECT preparation_note FROM commerce.customer_order_items WHERE order_id=o AND provider_subject=customer) IS DISTINCT FROM 'بدون ملح'
  OR (SELECT preparation_note FROM commerce.store_order_items WHERE order_id=o AND provider_subject=merchant) IS DISTINCT FROM 'بدون ملح'
  OR EXISTS(SELECT FROM commerce.customer_order_items WHERE order_id=o AND provider_subject=outsider)
  OR EXISTS(SELECT FROM commerce.store_order_items WHERE order_id=o AND provider_subject=outsider)
 THEN RAISE EXCEPTION 'Scoped projection failed'; END IF;
 PERFORM catalog.save_offer_preparation_note(merchant,902002,902002,gen_random_uuid(),1,version,false);
 IF commerce.bind_order_preparation_notes(customer,o,key,reviewed)<>1
  OR commerce.bind_order_preparation_notes(customer,o,key,jsonb_set(reviewed,'{items,0,preparationNote,text}','"تغيير"'))<>-1
  OR commerce.bind_order_preparation_notes(customer,o,key,reviewed #- '{items,0,preparationNote}')<>-1
 THEN RAISE EXCEPTION 'Replay changed bound notes'; END IF;
 BEGIN
  UPDATE commerce.order_preparation_notes SET notes='{}' WHERE order_id=o;
  RAISE EXCEPTION 'Bound notes were mutable';
 EXCEPTION WHEN object_not_in_prerequisite_state THEN NULL;
 END;
 PERFORM commerce.close_checkout_attempt(customer,key);
 IF commerce.bind_order_preparation_notes(customer,o,key,reviewed)<>1
 THEN RAISE EXCEPTION 'Closed historical attempt could not replay'; END IF;
 key:=gen_random_uuid();
 revised:=jsonb_set(reviewed,'{requestId}',to_jsonb(key));
 IF commerce.save_checkout_attempt(customer,key,revised)<>1 THEN RAISE EXCEPTION 'Second review failed'; END IF;
 second:=commerce.create_order_on_stock_typed(customer,902002,key,ARRAY[902002::bigint],ARRAY[1],NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL);
 IF second<=0 THEN RAISE EXCEPTION 'Second order creation failed %',second; END IF;
 IF commerce.bind_order_preparation_notes(customer,second,key,revised)<>-1 THEN RAISE EXCEPTION 'Disabled permission accepted'; END IF;
 INSERT INTO catalog.variants(product_id,label) VALUES(902003,'Alternative') RETURNING id INTO alternative;
 UPDATE catalog.store_skus SET variant_id=alternative WHERE id='00000000-0000-4000-8000-000000902005';
 UPDATE catalog.store_skus SET variant_id=902004 WHERE id='00000000-0000-4000-8000-000000902005';
 new_version:=catalog.owner_offer_preparation_note(merchant,902002,902002)->>'identityVersion';
 IF new_version=version THEN RAISE EXCEPTION 'Identity ABA was not fenced'; END IF;
 PERFORM catalog.save_offer_preparation_note(merchant,902002,902002,gen_random_uuid(),2,new_version,true);
 IF commerce.bind_order_preparation_notes(customer,second,key,revised)<>-1
  OR catalog.lock_offer_preparation_note_version(902002,902002,version)
  OR NOT catalog.lock_offer_preparation_note_version(902002,902002,new_version)
 THEN RAISE EXCEPTION 'Stale identity fence was accepted'; END IF;
 IF commerce.bind_order_preparation_notes(customer,second,key,revised #- '{items,0,preparationNote}')<>-1
 THEN RAISE EXCEPTION 'A reviewed note was silently removed'; END IF;
 prior_key:=key;
 -- Roll back the unreviewed order after checking the direct-call guard.
 BEGIN
  key:=gen_random_uuid();
  second:=commerce.create_order_on_stock_typed(customer,902002,key,ARRAY[902002::bigint],ARRAY[1],NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL);
  IF second<=0 THEN RAISE EXCEPTION 'Direct order failed %',second; END IF;
  revised:=jsonb_set(jsonb_set(revised,'{requestId}',to_jsonb(key)),
   '{items,0,preparationNote,identityVersion}',to_jsonb(new_version));
  IF commerce.bind_order_preparation_notes(customer,second,key,revised)<>-1
  THEN RAISE EXCEPTION 'Unreviewed note accepted'; END IF;
  RAISE no_data_found;
 EXCEPTION WHEN no_data_found THEN NULL;
 END;
 -- Reconfirm the new identity through a new reviewed checkout.
 PERFORM commerce.close_checkout_attempt(customer,prior_key);
 key:=gen_random_uuid();
 revised:=jsonb_set(jsonb_set(revised,'{requestId}',to_jsonb(key)),
  '{items,0,preparationNote,identityVersion}',to_jsonb(new_version));
 IF commerce.save_checkout_attempt(customer,key,revised)<>1 THEN RAISE EXCEPTION 'New review failed'; END IF;
 second:=commerce.create_order_on_stock_typed(customer,902002,key,ARRAY[902002::bigint],ARRAY[1],NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL);
 IF second<=0 OR commerce.bind_order_preparation_notes(customer,second,key,revised)<>1
 THEN RAISE EXCEPTION 'Reconfirmed identity failed %',second; END IF;
END $test$;
ROLLBACK;
