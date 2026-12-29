-- Run after checkout_saleable_verify.sql in the disposable verification database.
BEGIN;
INSERT INTO identity.staff_store_epochs(store_id) VALUES(902002) ON CONFLICT DO NOTHING;
INSERT INTO identity.identity_links(provider_subject,person_id)
 VALUES('00000000-0000-4000-8000-000000902002',902002);
INSERT INTO identity.store_access_grants(person_id,store_id) VALUES(902002,902002);
INSERT INTO identity.people(id) VALUES(902004),(902005);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('00000000-0000-4000-8000-000000902004',902004),
 ('00000000-0000-4000-8000-000000902005',902005);
INSERT INTO operators.operators(id,person_id,state) VALUES(902003,902003,'active');
UPDATE inventory.stock_lots SET expires_on=timezone('Asia/Aden',clock_timestamp())::date+2
 WHERE root_stock_id='00000000-0000-4000-8000-000000902006';
DO $test$
DECLARE
 owner_subject uuid:='00000000-0000-4000-8000-000000902002';
 customer uuid:='00000000-0000-4000-8000-000000902001';
 operator_subject uuid:='00000000-0000-4000-8000-000000902003';
 orders_subject uuid:='00000000-0000-4000-8000-000000902004';
 catalog_subject uuid:='00000000-0000-4000-8000-000000902005';
 code text; invite uuid; catalog_invite uuid; result jsonb;
 first_order bigint; rejected_order bigint; privacy_order bigint; account_id bigint; held bigint; projection jsonb; policy_version bigint;
BEGIN
 policy_version:=(identity.staff_read(operator_subject,'operator-policy',NULL)->>'version')::bigint;
 result:=identity.staff_request(operator_subject,'publish',NULL,NULL,jsonb_build_object(
  'requestId',gen_random_uuid(),'expectedVersion',policy_version,'roles',jsonb_build_array('orders','catalog'),
  'maximumInvitationSeconds',3600,'maximumAccessSeconds',3600));
 IF (result->>'version')::bigint IS DISTINCT FROM policy_version+1 THEN RAISE EXCEPTION 'Policy publication failed: %',result; END IF;
 code:=encode(sha256(convert_to(gen_random_uuid()::text,'UTF8')),'hex');
 result:=identity.staff_request(owner_subject,'issue',902002,NULL,jsonb_build_object(
  'requestId',gen_random_uuid(),'tokenHash',code,'role','orders','invitationSeconds',3600,'accessSeconds',3600));
 invite:=(result->'invitation'->>'id')::uuid;
 IF invite IS NULL OR result->'invitation'->>'status' IS DISTINCT FROM 'pending'
  OR commerce.store_order_projection_subject(orders_subject,902002) IS NOT NULL
 THEN RAISE EXCEPTION 'Pending invitation granted access: %',result; END IF;
 result:=identity.staff_request(orders_subject,'claim',NULL,NULL,jsonb_build_object('tokenHash',code,
  'requestId',gen_random_uuid(),'expectedRevision',1,'accept',true));
 IF result->>'status' IS DISTINCT FROM 'accepted'
  OR commerce.store_order_projection_subject(orders_subject,902002) IS DISTINCT FROM owner_subject
  OR commerce.store_order_projection_subject(orders_subject,902003) IS NOT NULL
 THEN RAISE EXCEPTION 'Scoped order access failed: %',result; END IF;
 code:=encode(sha256(convert_to(gen_random_uuid()::text,'UTF8')),'hex');
 result:=identity.staff_request(owner_subject,'issue',902002,NULL,jsonb_build_object(
  'requestId',gen_random_uuid(),'tokenHash',code,'role','catalog','invitationSeconds',3600,'accessSeconds',3600));
 catalog_invite:=(result->'invitation'->>'id')::uuid;
 result:=identity.staff_request(catalog_subject,'claim',NULL,NULL,jsonb_build_object('tokenHash',code,
  'requestId',gen_random_uuid(),'expectedRevision',1,'accept',true));
 IF result->>'status' IS DISTINCT FROM 'accepted'
  OR commerce.store_order_projection_subject(catalog_subject,902002) IS NOT NULL
 THEN RAISE EXCEPTION 'Catalog role gained order access'; END IF;
 SELECT coalesce(max(version),0) INTO policy_version FROM commerce.order_cancellation_policies;
 PERFORM commerce.publish_cancellation_policy(operator_subject,gen_random_uuid(),policy_version,true,true,true,true);
 first_order:=commerce.create_order_with_tender(customer,902002,gen_random_uuid(),
  ARRAY[902002::bigint],ARRAY[1],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet',false);
 rejected_order:=commerce.create_order_with_tender(customer,902002,gen_random_uuid(),
  ARRAY[902002::bigint],ARRAY[1],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet',false);
 IF first_order<=0 OR rejected_order<=0 THEN RAISE EXCEPTION 'Order setup failed'; END IF;
 account_id:=finance.ensure_account('customer',902001,'available','USD');
 UPDATE finance.accounts SET balance_minor=balance_minor+1000 WHERE id=account_id;
 held:=finance.hold_order_payment_fenced(customer,first_order,gen_random_uuid(),1,100,'USD');
 IF held<=0 THEN RAISE EXCEPTION 'First hold failed'; END IF;
 held:=finance.hold_order_payment_fenced(customer,rejected_order,gen_random_uuid(),1,100,'USD');
 IF held<=0 THEN RAISE EXCEPTION 'Second hold failed'; END IF;
 IF NOT first_order=ANY(commerce.store_order_page_ids(
     commerce.store_order_projection_subject(orders_subject,902002),902002,'all',NULL))
  OR NOT EXISTS(SELECT FROM commerce.store_orders
    WHERE provider_subject=commerce.store_order_projection_subject(orders_subject,902002) AND id=first_order)
  OR commerce.order_cancellation_preview(orders_subject,rejected_order,902002)->>'allowed' IS DISTINCT FROM 'true'
 THEN RAISE EXCEPTION 'Staff order projection or cancellation preview failed'; END IF;
 IF commerce.transition_store_order(catalog_subject,902002,first_order,1,'accept')<>0
  OR commerce.transition_store_order(orders_subject,902003,first_order,1,'accept')<>0
  OR commerce.transition_store_order(orders_subject,902002,first_order,1,'accept')<>2
  OR commerce.transition_store_order(orders_subject,902002,first_order,1,'accept')<>2
  OR commerce.transition_store_order(orders_subject,902002,first_order,2,'mark_ready')<>3
 THEN RAISE EXCEPTION 'Staff order transition or replay failed'; END IF;
 IF commerce.transition_store_order(orders_subject,902002,rejected_order,1,'reject')<>2
 THEN RAISE EXCEPTION 'Staff rejection failed'; END IF;
 IF commerce.transition_store_order(orders_subject,902002,rejected_order,1,'reject')<>2
 THEN RAISE EXCEPTION 'Staff rejection replay failed'; END IF;
 IF (SELECT actor_id FROM commerce.order_cancellation_decisions WHERE order_id=rejected_order) IS DISTINCT FROM 902004::bigint
  OR NOT finance.wallet_order_transfer_evidence(rejected_order,true)
 THEN RAISE EXCEPTION 'Staff rejection attribution or release failed'; END IF;
 IF commerce.participant_order_safety_batch(orders_subject,ARRAY[rejected_order,first_order])->'items'->0->>'orderId'
    IS DISTINCT FROM rejected_order::text
  OR commerce.participant_order_safety(orders_subject,first_order)->>'orderId' IS DISTINCT FROM first_order::text
  OR commerce.participant_order_safety(catalog_subject,first_order)<>'404'::jsonb
 THEN RAISE EXCEPTION 'Staff safety scope failed'; END IF;
 -- Exercise the actual list and detail query with an active and historical delivery.
 privacy_order:=commerce.create_order_with_tender(customer,902002,gen_random_uuid(),
  ARRAY[902002::bigint],ARRAY[1],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet',false);
 IF privacy_order<=0 THEN RAISE EXCEPTION 'Privacy order setup failed'; END IF;
 PERFORM set_config('session_replication_role','replica',true);
 UPDATE commerce.orders SET handover_method='delivery',delivery_source='store',
  delivery_service_area_id=902002,delivery_city_name='City',delivery_service_area_name='Area',
  delivery_address='Private street',recipient_name='Private recipient' WHERE id=privacy_order;
 PERFORM set_config('session_replication_role','origin',true);
 SELECT x INTO projection FROM pg_temp.staff_order_projection(owner_subject,902002,privacy_order,'') x;
 IF projection->>'delivery_address' IS DISTINCT FROM 'Private street'
  OR projection->>'recipient_name' IS DISTINCT FROM 'Private recipient'
 THEN RAISE EXCEPTION 'Owner destination projection failed: %',projection; END IF;
 SELECT x INTO projection FROM pg_temp.staff_order_projection(orders_subject,902002,privacy_order,'') x;
 IF projection IS NULL OR projection->>'delivery_address' IS DISTINCT FROM ''
  OR projection->>'recipient_name' IS DISTINCT FROM ''
  OR projection->'assigned_vehicle' IS DISTINCT FROM 'null'::jsonb
  OR projection->'payment_split' IS DISTINCT FROM 'null'::jsonb
  OR projection->'applied_coupon' IS DISTINCT FROM 'null'::jsonb
 THEN RAISE EXCEPTION 'Staff detail disclosed private data: %',projection; END IF;
 PERFORM set_config('session_replication_role','replica',true);
 UPDATE commerce.orders SET status='completed' WHERE id=privacy_order;
 PERFORM set_config('session_replication_role','origin',true);
 SELECT x INTO projection FROM pg_temp.staff_order_projection(orders_subject,902002,NULL,'all') x
  WHERE (x->>'id')::bigint=privacy_order;
 IF projection IS NULL OR projection->>'delivery_address' IS DISTINCT FROM ''
  OR projection->>'recipient_name' IS DISTINCT FROM ''
 THEN RAISE EXCEPTION 'Staff history disclosed private data: %',projection; END IF;
 SELECT x INTO projection FROM pg_temp.staff_order_projection(orders_subject,902002,privacy_order,'') x;
 IF projection IS NULL OR projection->>'delivery_address' IS DISTINCT FROM ''
  OR projection->>'recipient_name' IS DISTINCT FROM ''
 THEN RAISE EXCEPTION 'Staff direct history lookup disclosed private data: %',projection; END IF;
 result:=identity.staff_request(owner_subject,'revoke',902002,invite,jsonb_build_object(
  'requestId',gen_random_uuid(),'expectedRevision',2));
 IF result->>'status' IS DISTINCT FROM 'revoked'
  OR commerce.store_order_projection_subject(orders_subject,902002) IS NOT NULL
  OR commerce.transition_store_order(orders_subject,902002,first_order,3,'complete')<>0
 THEN RAISE EXCEPTION 'Revoked staff retained order access: %',result; END IF;
 IF commerce.transition_store_order(owner_subject,902002,first_order,3,'complete')<>4
 THEN RAISE EXCEPTION 'Owner completion after staff revocation failed'; END IF;
END;
$test$;
ROLLBACK;
