BEGIN;
SET LOCAL session_replication_role=replica;
INSERT INTO identity.people(id) VALUES (927001),(927002),(927003),(927004);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('00000000-0000-4000-8000-000000927001',927001),
 ('00000000-0000-4000-8000-000000927002',927002),
 ('00000000-0000-4000-8000-000000927003',927003),
 ('00000000-0000-4000-8000-000000927004',927004);
INSERT INTO fulfillment.captains(person_id,active) VALUES(927001,true),(927004,true);
INSERT INTO operators.operators(id,person_id,state) VALUES(927002,927002,'active');
INSERT INTO merchants.stores(id,name) VALUES(927010,'Synthetic cash');
INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor,delivery_source,handover_method,
 delivery_service_area_id,delivery_city_name,delivery_service_area_name,delivery_address,recipient_name)
 SELECT n,('00000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid,927003,927010,'completed','XTS',1000,'bthwani','delivery',927010,'City','Area','Address','Recipient'
 FROM generate_series(927101,927104) n;
INSERT INTO finance.order_tenders(order_id,mode) VALUES(927101,'cash'),(927102,'cash'),(927103,'cash'),(927104,'cash');
INSERT INTO finance.store_agreement_versions(id,store_id,currency,commission_bps,commission_basis,collector,payment_mode,rounding,effective,scope)
 VALUES('00000000-0000-4000-8000-000000927010',927010,'XTS',1250,'order_total','platform','cash','truncate_minor',
 tstzrange('2020-01-01','2100-01-01','[)'),'synthetic_preview');
INSERT INTO finance.order_commission_terms(order_id,commission_bps,source,agreement_version_id)
 SELECT n,1250,'preview_agreement','00000000-0000-4000-8000-000000927010' FROM generate_series(927101,927104) n;
INSERT INTO fulfillment.deliveries(order_id,captain_id,stage)
 SELECT n,927001,'delivered' FROM generate_series(927101,927104) n;
INSERT INTO finance.cod_reservations(order_id,assignment_revision,captain_person_id,account_id,currency,amount_minor,state)
 SELECT n,1,927001,927001,'XTS',CASE WHEN n=927104 THEN 999 ELSE 1000 END,'reserved' FROM generate_series(927101,927104) n;
SET LOCAL session_replication_role=origin;
DO $test$
DECLARE captain uuid:='00000000-0000-4000-8000-000000927001';
 outsider uuid:='00000000-0000-4000-8000-000000927004';
 op uuid:='00000000-0000-4000-8000-000000927002';
 key uuid:='00000000-0000-4000-8000-000000927201'; r jsonb; before_count bigint;
BEGIN
 SELECT count(*) INTO before_count FROM finance.journal_entries;
 IF finance.report_cod_discrepancy(outsider,927101,key,900)<>'404'::jsonb
  OR finance.report_cod_discrepancy(captain,927101,key,1000)<>'409'::jsonb
  OR finance.report_cod_discrepancy(captain,927104,key,900)<>'409'::jsonb
  OR finance.report_cod_discrepancy(captain,927101,key,-1)<>'400'::jsonb
 THEN RAISE EXCEPTION 'Invalid actor, amount or coverage accepted'; END IF;
 r:=finance.report_cod_discrepancy(captain,927101,key,900);
 IF r->>'differenceMinor' IS DISTINCT FROM '-100' OR r->>'expectedMinor' IS DISTINCT FROM '1000'
  OR finance.report_cod_discrepancy(captain,927101,key,900) IS DISTINCT FROM r
  OR finance.read_captain_cod_discrepancy(captain,927101) IS DISTINCT FROM r
  OR finance.read_captain_cod_discrepancy(outsider,927101)<>'404'::jsonb
  OR finance.report_cod_discrepancy(captain,927101,key,901)<>'409'::jsonb
  OR finance.record_cod_collection_actual(captain,927101,key,1000)<>'409'::jsonb
  OR finance.record_cod_collection_actual(captain,927101,gen_random_uuid(),1000)<>'409'::jsonb
 THEN RAISE EXCEPTION 'Report replay, conflict or fencing failed %',r; END IF;
 IF finance.report_cod_discrepancy(captain,927102,gen_random_uuid(),1100)->>'differenceMinor' IS DISTINCT FROM '100'
  OR finance.report_cod_discrepancy(captain,927103,gen_random_uuid(),0)->>'differenceMinor' IS DISTINCT FROM '-1000'
 THEN RAISE EXCEPTION 'Overage or zero failed'; END IF;
 IF finance.list_operator_cod_discrepancies(outsider,NULL)<>'403'::jsonb
  OR NOT EXISTS(SELECT FROM jsonb_array_elements(finance.list_operator_cod_discrepancies(op,927102)) e WHERE e->>'orderId'='927101')
  OR EXISTS(SELECT FROM jsonb_array_elements(finance.list_operator_cod_discrepancies(op,927102)) e WHERE (e->>'orderId')::bigint>=927102)
 THEN RAISE EXCEPTION 'Operator access or pagination failed'; END IF;
 IF (SELECT count(*) FROM finance.journal_entries)<>before_count
  OR EXISTS(SELECT FROM finance.cod_reservations WHERE order_id BETWEEN 927101 AND 927104 AND state<>'reserved')
  OR EXISTS(SELECT FROM finance.cod_custody WHERE order_id BETWEEN 927101 AND 927104)
 THEN RAISE EXCEPTION 'Unresolved discrepancy changed the ledger or reservation'; END IF;
 BEGIN
  UPDATE finance.cod_discrepancies SET net_cash_minor=901 WHERE order_id=927101;
  RAISE EXCEPTION 'Mutable cash evidence';
 EXCEPTION WHEN object_not_in_prerequisite_state THEN NULL; END;
 -- Support referral and Finance acknowledgement are internal evidence only.
 IF support.read_cod_referral(outsider,927101)<>'403'::jsonb
  OR support.write_cod_referral(outsider,927101,key,0,'refer_to_finance','Review')<>'403'::jsonb
  OR support.write_cod_referral(op,927101,key,1,'finance_acknowledge','Review')<>'409'::jsonb
 THEN RAISE EXCEPTION 'Referral authorization or sequence failed'; END IF;
 r:=support.write_cod_referral(op,927101,key,0,'refer_to_finance','Review shortage');
 IF r->>'revision' IS DISTINCT FROM '1'
  OR support.write_cod_referral(op,927101,key,0,'refer_to_finance','Review shortage') IS DISTINCT FROM r
  OR support.write_cod_referral(op,927101,key,0,'refer_to_finance','Changed')<>'409'::jsonb
  OR support.write_cod_referral(op,927101,gen_random_uuid(),0,'refer_to_finance','Competing')<>'409'::jsonb
 THEN RAISE EXCEPTION 'Referral replay or conflict failed'; END IF;
 r:=support.write_cod_referral(op,927101,gen_random_uuid(),1,'finance_acknowledge','Received for review');
 IF r->>'revision' IS DISTINCT FROM '2'
  OR jsonb_array_length(support.read_cod_referral(op,927101))<>2
  OR support.write_cod_referral(op,927101,gen_random_uuid(),1,'finance_acknowledge','Again')<>'409'::jsonb
  OR (SELECT count(*) FROM finance.journal_entries)<>before_count
  OR NOT EXISTS(SELECT FROM finance.cod_reservations WHERE order_id=927101 AND state='reserved')
 THEN RAISE EXCEPTION 'Finance acknowledgement changed financial state or duplicated'; END IF;
 BEGIN
  DELETE FROM support.cod_referral_reviews WHERE order_id=927101;
  RAISE EXCEPTION 'Mutable referral evidence';
 EXCEPTION WHEN object_not_in_prerequisite_state THEN NULL; END;
 UPDATE fulfillment.captains SET active=false WHERE person_id=927001;
 IF finance.read_captain_cod_discrepancy(captain,927101)<>'404'::jsonb
  OR finance.report_cod_discrepancy(captain,927101,key,900)<>'404'::jsonb
 THEN RAISE EXCEPTION 'Revoked captain retained access'; END IF;
END $test$;
ROLLBACK;
