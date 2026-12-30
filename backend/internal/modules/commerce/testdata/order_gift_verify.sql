-- The synthetic checkout fixture supplies the purchaser and Store.
BEGIN;
UPDATE inventory.stock_lots SET expires_on=timezone('Asia/Aden',clock_timestamp())::date+2
 WHERE root_stock_id='00000000-0000-4000-8000-000000902006';
DO $$
DECLARE
 subject uuid:='00000000-0000-4000-8000-000000902001';
 other uuid:='00000000-0000-4000-8000-000000902003';
 key uuid:=gen_random_uuid(); legacy_key uuid:=gen_random_uuid();
 reviewed jsonb; legacy jsonb; target bigint; old_order bigint;
BEGIN
 reviewed:=jsonb_build_object('requestId',key,'storeId',902002,'gift',jsonb_build_object('message','Happy birthday'));
 IF commerce.save_checkout_attempt(subject,key,reviewed)<>1 THEN RAISE EXCEPTION 'Could not save gift attempt'; END IF;
 target:=commerce.create_order_with_tender(subject,902002,key,ARRAY[902002::bigint],ARRAY[1],
  'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet',false);
 IF target<=0 OR commerce.bind_order_gift(subject,target,key,reviewed)<>1 THEN RAISE EXCEPTION 'Could not bind gift'; END IF;
 IF commerce.bind_order_gift(subject,target,key,reviewed)<>1
  OR commerce.bind_order_gift(subject,target,key,reviewed-'gift')<>-1
  OR commerce.bind_order_gift(subject,target,key,jsonb_set(reviewed,'{gift,message}','"Changed"'))<>-1
  OR commerce.bind_order_gift(other,target,key,reviewed)<>-1
 THEN RAISE EXCEPTION 'Gift replay or authorization failed'; END IF;
 IF commerce.customer_gift_receipt_available(subject,target) IS DISTINCT FROM true
  OR commerce.customer_gift_receipt_available(other,target) IS DISTINCT FROM false
  OR (SELECT gift FROM commerce.customer_order_gifts WHERE provider_subject=subject AND order_id=target)
   IS DISTINCT FROM reviewed->'gift'
 THEN RAISE EXCEPTION 'Gift receipt ownership failed'; END IF;
 INSERT INTO commerce.order_safety_commands(order_id,version,request_id,actor_id,action,reason,order_revision)
 VALUES(target,1,gen_random_uuid(),902003,'hold','Synthetic review',1);
 IF commerce.customer_gift_receipt_available(subject,target) IS DISTINCT FROM false THEN
  RAISE EXCEPTION 'Safety hold did not suppress the gift receipt'; END IF;
 BEGIN
  UPDATE commerce.order_gifts SET gift='{}' WHERE order_id=target;
  RAISE EXCEPTION 'Gift was mutable';
 EXCEPTION WHEN SQLSTATE '55000' THEN NULL; END;

 -- A historical order without a creation marker cannot acquire a gift.
 old_order:=commerce.create_order_with_tender(subject,902002,legacy_key,ARRAY[902002::bigint],ARRAY[1],
  'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet',false);
 IF old_order<=0 THEN RAISE EXCEPTION 'Could not create historical fixture'; END IF;
 SET LOCAL session_replication_role=replica;
 DELETE FROM commerce.order_gifts WHERE order_id=old_order;
 SET LOCAL session_replication_role=origin;
 legacy:=jsonb_build_object('requestId',legacy_key,'storeId',902002);
 IF commerce.bind_order_gift(subject,old_order,legacy_key,legacy)<>1
  OR commerce.save_checkout_attempt(subject,legacy_key,legacy||'{"gift":{}}'::jsonb)<>-1
  OR commerce.bind_order_gift(subject,old_order,legacy_key,legacy||'{"gift":{}}'::jsonb)<>-1
 THEN RAISE EXCEPTION 'Historical order accepted a gift'; END IF;
END $$;
ROLLBACK;
