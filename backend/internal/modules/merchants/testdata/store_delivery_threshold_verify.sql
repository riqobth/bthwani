-- Run on the disposable verification database. All changes are rolled back.
BEGIN;
SET LOCAL session_replication_role=replica;
INSERT INTO identity.people(id) VALUES(925001),(925002),(925003);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('00000000-0000-4000-8000-000000925001',925001),
 ('00000000-0000-4000-8000-000000925002',925002),
 ('00000000-0000-4000-8000-000000925003',925003);
INSERT INTO operators.operators(id,person_id,state) VALUES(925001,925001,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES(925002,925002,'active'),(925003,925003,'active');
INSERT INTO merchants.stores(id,name) VALUES(925002,'Synthetic threshold Store'),(925003,'Other synthetic Store');
INSERT INTO merchants.store_owners(store_id,merchant_id) VALUES(925002,925002),(925003,925003);
INSERT INTO identity.store_access_grants(person_id,store_id) VALUES(925002,925002),(925003,925003);
INSERT INTO catalog.store_items(id,store_id,request_id,unit,price_minor,currency,sku_id,stock_id) VALUES
 (925002,925002,'00000000-0000-4000-8000-000000925010','unit',100,'USD',
  '00000000-0000-4000-8000-000000925011','00000000-0000-4000-8000-000000925012');
SET LOCAL session_replication_role=origin;
DO $test$
DECLARE op uuid:='00000000-0000-4000-8000-000000925001';
 owner_id uuid:='00000000-0000-4000-8000-000000925002';
 other_id uuid:='00000000-0000-4000-8000-000000925003';
 k uuid:='00000000-0000-4000-8000-000000925020';
 p jsonb; s jsonb; v bigint; pv bigint; pv2 bigint; pv3 bigint; pv4 bigint;
BEGIN
 IF merchants.operator_delivery_threshold_policy(owner_id)<>'404'::jsonb
  OR merchants.owner_store_delivery_thresholds(other_id,925002)<>'404'::jsonb
  OR merchants.save_store_delivery_thresholds(other_id,925002,k,0,0,'USD',100,500)<>'404'::jsonb
  OR merchants.publish_delivery_threshold_policy(owner_id,k,0,true,true)<>'404'::jsonb
 THEN RAISE EXCEPTION 'Threshold permissions failed'; END IF;
 p:=merchants.operator_delivery_threshold_policy(op); pv:=(p->>'version')::bigint;
 IF merchants.publish_delivery_threshold_policy(op,k,pv,NULL,true)<>'400'::jsonb
  OR merchants.save_store_delivery_thresholds(owner_id,925002,k,0,pv,'usd',100,500)<>'400'::jsonb
  OR merchants.save_store_delivery_thresholds(owner_id,925002,k,0,pv,'EUR',100,500)<>'400'::jsonb
  OR merchants.save_store_delivery_thresholds(owner_id,925002,k,0,pv,'USD',-1,500)<>'400'::jsonb
  OR merchants.save_store_delivery_thresholds(owner_id,925002,k,0,pv,NULL,100,NULL)<>'400'::jsonb
 THEN RAISE EXCEPTION 'Threshold input validation failed'; END IF;
 p:=merchants.publish_delivery_threshold_policy(op,'00000000-0000-4000-8000-000000925021',pv,true,true);
 pv:=(p->>'version')::bigint;
 IF pv IS NULL OR merchants.publish_delivery_threshold_policy(op,'00000000-0000-4000-8000-000000925021',
  (SELECT previous_version FROM merchants.delivery_threshold_platform_policies WHERE version=pv),true,true)<>p
  OR merchants.publish_delivery_threshold_policy(op,'00000000-0000-4000-8000-000000925021',
  (SELECT previous_version FROM merchants.delivery_threshold_platform_policies WHERE version=pv),false,true)<>'409'::jsonb
 THEN RAISE EXCEPTION 'Platform replay failed'; END IF;
 s:=merchants.save_store_delivery_thresholds(owner_id,925002,k,0,pv,'USD',100,500);
 v:=(s->>'version')::bigint;
 IF v<>1 OR s->>'effectiveMinimumMinor'<>'100' OR s->>'effectiveFreeThresholdMinor'<>'500'
  OR merchants.owner_store_delivery_thresholds(owner_id,925002)<>s
  OR merchants.save_store_delivery_thresholds(owner_id,925002,k,0,pv,'USD',100,500)<>s
  OR merchants.save_store_delivery_thresholds(owner_id,925002,k,0,pv,'USD',101,500)<>'409'::jsonb
  OR merchants.save_store_delivery_thresholds(owner_id,925002,'00000000-0000-4000-8000-000000925022',0,pv,'USD',100,500)<>'409'::jsonb
 THEN RAISE EXCEPTION 'Store write, replay or CAS failed: %',s; END IF;
 p:=merchants.publish_delivery_threshold_policy(op,'00000000-0000-4000-8000-000000925023',pv,true,true);
 pv2:=(p->>'version')::bigint;
 s:=merchants.owner_store_delivery_thresholds(owner_id,925002);
 IF s->>'effectiveMinimumMinor'<>'100' OR s->>'effectiveFreeThresholdMinor'<>'500'
  OR merchants.save_store_delivery_thresholds(owner_id,925002,'00000000-0000-4000-8000-000000925022',v,pv,'USD',100,500)<>'409'::jsonb
 THEN RAISE EXCEPTION 'Continuous policy or stale platform review failed: %',s; END IF;
 p:=merchants.publish_delivery_threshold_policy(op,'00000000-0000-4000-8000-000000925024',pv2,false,true);
 pv3:=(p->>'version')::bigint;
 s:=merchants.owner_store_delivery_thresholds(owner_id,925002);
 IF s->>'effectiveMinimumMinor' IS NOT NULL OR s->>'effectiveFreeThresholdMinor'<>'500'
  OR merchants.save_store_delivery_thresholds(owner_id,925002,'00000000-0000-4000-8000-000000925022',v,pv3,'USD',100,500)<>'409'::jsonb
 THEN RAISE EXCEPTION 'Revocation did not independently disable minimum: %',s; END IF;
 p:=merchants.publish_delivery_threshold_policy(op,'00000000-0000-4000-8000-000000925025',pv3,true,true);
 pv4:=(p->>'version')::bigint;
 s:=merchants.owner_store_delivery_thresholds(owner_id,925002);
 IF s->>'effectiveMinimumMinor' IS NOT NULL OR s->>'effectiveFreeThresholdMinor'<>'500'
  OR merchants.save_store_delivery_thresholds(owner_id,925002,k,0,pv,'USD',100,500)->>'effectiveMinimumMinor' IS NOT NULL
 THEN RAISE EXCEPTION 'Old minimum reactivated without Store consent: %',s; END IF;
 s:=merchants.save_store_delivery_thresholds(owner_id,925002,'00000000-0000-4000-8000-000000925022',v,pv4,'USD',100,500);
 IF s->>'version'<>'2' OR s->>'effectiveMinimumMinor'<>'100' OR s->>'effectiveFreeThresholdMinor'<>'500'
 THEN RAISE EXCEPTION 'Store reconfirmation failed: %',s; END IF;
 BEGIN
  UPDATE merchants.store_delivery_threshold_policies SET minimum_minor=101 WHERE store_id=925002;
  RAISE EXCEPTION 'Store history could be modified';
 EXCEPTION WHEN SQLSTATE '55000' THEN NULL; END;
 BEGIN
  DELETE FROM merchants.delivery_threshold_platform_policies WHERE version=pv;
  RAISE EXCEPTION 'Platform history could be deleted';
 EXCEPTION WHEN SQLSTATE '55000' THEN NULL; END;
 UPDATE identity.store_access_grants SET revoked_at=clock_timestamp() WHERE person_id=925002 AND store_id=925002;
 IF merchants.owner_store_delivery_thresholds(owner_id,925002)<>'404'::jsonb
  OR merchants.save_store_delivery_thresholds(owner_id,925002,'00000000-0000-4000-8000-000000925026',2,pv4,NULL,NULL,NULL)<>'404'::jsonb
 THEN RAISE EXCEPTION 'Revoked Store grant retained access'; END IF;
END;
$test$;
ROLLBACK;
