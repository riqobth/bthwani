-- Run only in the isolated migration verification database. Seed prerequisites
-- without unrelated triggers, then exercise the actual capture and pay triggers.
BEGIN;
SET LOCAL session_replication_role=replica;
INSERT INTO identity.people(id) VALUES (990001),(990002),(990003),(990004),(990005);
INSERT INTO identity.identity_links(provider_subject,person_id)
VALUES ('00000000-0000-4000-8000-000000990001',990001),
       ('00000000-0000-4000-8000-000000990003',990003);
INSERT INTO operators.operators(id,person_id,state) VALUES (990001,990001,'active');
INSERT INTO finance.synthetic_captain_pay_approvers(person_id) VALUES (990001);
INSERT INTO fulfillment.captains(person_id,active) VALUES (990003,true),(990004,true);
INSERT INTO merchants.merchants(id,person_id,state) VALUES (990005,990005,'active');
INSERT INTO merchants.store_owners(store_id,merchant_id)
SELECT n,990005 FROM generate_series(990101,990106) n;
INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor,
 handover_method,delivery_service_area_id,delivery_city_name,delivery_service_area_name,delivery_address,recipient_name,delivery_source)
SELECT n,('00000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid,990002,n,'completed',
 CASE WHEN n=990105 THEN 'EUR' ELSE 'USD' END,100,'delivery',990101,'City','Area','Address','Recipient','bthwani'
FROM generate_series(990101,990106) n;
INSERT INTO finance.store_agreement_versions(id,store_id,currency,commission_bps,commission_basis,collector,payment_mode,rounding,effective,scope)
SELECT ('00000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid,n,CASE WHEN n=990105 THEN 'EUR' ELSE 'USD' END,
 1250,'order_total','platform',CASE
  WHEN n IN (990103,990104) AND current_setting('bthwani.verify_choice_agreement',true)='on' THEN 'choice'
  WHEN n=990103 THEN 'cash' WHEN n=990104 THEN 'mixed' ELSE 'wallet' END,
 'truncate_minor',tstzrange('2020-01-01','2100-01-01','[)'),'synthetic_preview'
FROM generate_series(990101,990106) n;
INSERT INTO finance.order_commission_terms(order_id,commission_bps,source,agreement_version_id)
SELECT n,1250,'preview_agreement',('00000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid
FROM generate_series(990101,990106) n;
INSERT INTO fulfillment.deliveries(order_id,captain_id,stage)
SELECT n,990003,'delivered' FROM generate_series(990101,990106) n;
INSERT INTO finance.accounts(id,owner_type,owner_id,account_kind,currency,balance_minor) VALUES
 (990001,'customer',990002,'available','USD',0),(990002,'platform',0,'escrow','USD',240),
 (990003,'platform',0,'clearing','USD',0),(990004,'captain',990003,'earned','USD',0);
INSERT INTO finance.journal_entries(id,idempotency_key,reference_type,reference_id,currency,amount_minor) VALUES
 (990001,'order_hold:990101','order_hold',990101,'USD',100),
 (990002,'order_hold:990102','order_hold',990102,'USD',100),
 (990003,'synthetic-cod-990103','cod_collect',990103,'USD',100),
 (990004,'order_hold:990104','order_hold',990104,'USD',40),
 (990005,'synthetic-cod-990104','cod_collect',990104,'USD',60),
 (990006,'order_hold:990106','order_hold',990106,'USD',100);
INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES
 (990001,990001,-100),(990001,990002,100),
 (990002,990001,-99),(990002,990002,100),
 (990003,990003,100),(990003,990004,-100),
 (990004,990001,-40),(990004,990002,40),
 (990005,990003,60),(990005,990004,-60),
 (990006,990001,-100),(990006,990002,100);
INSERT INTO finance.order_tenders(order_id,mode) VALUES (990103,'cash'),(990104,'mixed');
INSERT INTO finance.order_tender_splits(order_id,wallet_minor,cash_minor,currency) VALUES (990104,40,60,'USD');
INSERT INTO finance.cod_reservations(order_id,assignment_revision,captain_person_id,account_id,currency,amount_minor,state)
VALUES (990103,1,990003,990004,'USD',100,'collected'),(990104,1,990003,990004,'USD',60,'collected');
SET LOCAL session_replication_role=origin;

DO $$
DECLARE n bigint;
BEGIN
  PERFORM set_config('session_replication_role','replica',true);
  UPDATE fulfillment.deliveries SET stage='assigned' WHERE order_id=990101;
  PERFORM set_config('session_replication_role','origin',true);
  BEGIN
    INSERT INTO fulfillment.events(order_id,revision,actor_id,action) VALUES (990101,1,990003,'claim');
    RAISE EXCEPTION 'An eligible claim without a policy was accepted';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
  IF EXISTS (SELECT FROM fulfillment.events WHERE order_id=990101) OR
     EXISTS (SELECT FROM finance.synthetic_captain_pay_assignments WHERE order_id=990101) THEN
    RAISE EXCEPTION 'Rejected claim left evidence';
  END IF;
  BEGIN
    PERFORM finance.approve_captain_pay_policy('00000000-0000-4000-8000-000000990099',
      '00000000-0000-4000-8000-000000990010','USD',10);
    RAISE EXCEPTION 'Unauthorized policy approval was accepted';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  PERFORM finance.approve_captain_pay_policy('00000000-0000-4000-8000-000000990001',
    '00000000-0000-4000-8000-000000990010','USD',10);
  PERFORM set_config('session_replication_role','replica',true);
  UPDATE fulfillment.deliveries SET stage='delivered' WHERE order_id=990101;
  UPDATE fulfillment.deliveries SET stage='assigned' WHERE order_id=990105;
  PERFORM set_config('session_replication_role','origin',true);
  BEGIN
    INSERT INTO fulfillment.events(order_id,revision,actor_id,action) VALUES (990105,1,990003,'claim');
    RAISE EXCEPTION 'A claim with a different currency was accepted';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
  PERFORM set_config('session_replication_role','replica',true);
  UPDATE fulfillment.deliveries SET stage='delivered' WHERE order_id=990105;
  PERFORM set_config('session_replication_role','origin',true);
  FOR n IN 990101..990104 LOOP
    PERFORM set_config('session_replication_role','replica',true);
    UPDATE fulfillment.deliveries SET stage='assigned' WHERE order_id=n;
    PERFORM set_config('session_replication_role','origin',true);
    INSERT INTO fulfillment.events(order_id,revision,actor_id,action) VALUES (n,1,990003,'claim');
    PERFORM set_config('session_replication_role','replica',true);
    IF n IN (990103,990104) THEN
      UPDATE commerce.orders SET status='ready' WHERE id=n;
      PERFORM set_config('session_replication_role','origin',true);
      IF NOT finance.platform_cash_selected(n) OR
         (finance.captain_order_cash_due('00000000-0000-4000-8000-000000990003',n)->>'amountMinor')::bigint
           IS DISTINCT FROM (CASE WHEN n=990103 THEN 100::bigint ELSE 60::bigint END) OR
         finance.captain_order_cash_due('00000000-0000-4000-8000-000000990004',n) IS NOT NULL THEN
        RAISE EXCEPTION 'Captain cash due or authorization failed for %',n;
      END IF;
      PERFORM set_config('session_replication_role','replica',true);
      UPDATE commerce.orders SET status='completed' WHERE id=n;
    END IF;
    UPDATE fulfillment.deliveries SET stage='delivered' WHERE order_id=n;
    PERFORM set_config('session_replication_role','origin',true);
  END LOOP;
  PERFORM finance.approve_captain_pay_policy('00000000-0000-4000-8000-000000990001',
    '00000000-0000-4000-8000-000000990011','USD',20);
  PERFORM set_config('session_replication_role','replica',true);
  UPDATE fulfillment.deliveries SET stage='assigned' WHERE order_id=990106;
  PERFORM set_config('session_replication_role','origin',true);
  INSERT INTO fulfillment.events(order_id,revision,actor_id,action) VALUES (990106,1,990003,'claim');
  PERFORM set_config('session_replication_role','replica',true);
  UPDATE fulfillment.deliveries SET stage='delivered' WHERE order_id=990106;
  PERFORM set_config('session_replication_role','origin',true);
END $$;

-- Simulate reassignment and delivery states. The new claim still executes the
-- real capture trigger, and must bind the new captain and policy version.
SET LOCAL session_replication_role=replica;
UPDATE fulfillment.deliveries SET captain_id=990004,stage='assigned' WHERE order_id=990101;
SET LOCAL session_replication_role=origin;
INSERT INTO fulfillment.events(order_id,revision,actor_id,action) VALUES (990101,2,990004,'claim');
SET LOCAL session_replication_role=replica;
UPDATE fulfillment.deliveries SET stage='delivered' WHERE order_id BETWEEN 990101 AND 990104;
SET LOCAL session_replication_role=origin;
INSERT INTO fulfillment.events(order_id,revision,actor_id,action) VALUES
 (990101,3,990004,'receive'),(990103,2,990003,'receive'),(990104,2,990003,'receive');

DO $$
BEGIN
  IF NOT EXISTS (SELECT FROM finance.synthetic_captain_earnings e JOIN finance.synthetic_captain_pay_assignments a
    USING (order_id,assignment_revision,captain_id) JOIN finance.synthetic_captain_pay_policies p ON p.version=a.policy_version
    WHERE e.order_id=990101 AND e.captain_id=990004 AND e.assignment_revision=2 AND p.amount_minor=20) THEN
    RAISE EXCEPTION 'Wallet earning did not use the current claim and policy';
  END IF;
  IF EXISTS (SELECT FROM finance.synthetic_captain_earnings WHERE order_id IN (990103,990104)) THEN
    RAISE EXCEPTION 'Cash pay was credited before collection';
  END IF;
  BEGIN
    INSERT INTO fulfillment.events(order_id,revision,actor_id,action) VALUES (990102,2,990003,'receive');
    RAISE EXCEPTION 'Unbalanced wallet evidence was accepted';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
  IF EXISTS (SELECT FROM finance.synthetic_captain_earnings WHERE order_id=990102) OR
     EXISTS (SELECT FROM fulfillment.events WHERE order_id=990102 AND revision=2) THEN
    RAISE EXCEPTION 'Rejected payment evidence left a posting or event';
  END IF;
END $$;

-- Collection after receipt invokes the separate COD confirmation trigger.
INSERT INTO finance.cod_custody(order_id,captain_person_id,store_id,currency,amount_minor,status,collect_request_id,collect_entry_id)
VALUES (990103,990003,990103,'USD',100,'collected','00000000-0000-4000-8000-000000990013',990003),
       (990104,990003,990104,'USD',60,'collected','00000000-0000-4000-8000-000000990014',990005);
DO $$
DECLARE n bigint;
BEGIN
  FOR n IN SELECT unnest(ARRAY[990101,990103,990104]::bigint[]) LOOP PERFORM finance.confirm_captain_earnings(n); END LOOP;
  IF (SELECT count(*) FROM finance.synthetic_captain_earnings WHERE order_id IN (990101,990103,990104))<>3 OR
     (SELECT count(*) FROM finance.journal_entries WHERE reference_type='captain_earn' AND reference_id IN (990101,990103,990104))<>3 THEN
    RAISE EXCEPTION 'Wallet, cash, mixed, or replay produced incorrect earning count';
  END IF;
  IF EXISTS (SELECT FROM finance.journal_entries j LEFT JOIN finance.postings p ON p.entry_id=j.id
    WHERE j.reference_type='captain_earn' AND j.reference_id IN (990101,990103,990104)
    GROUP BY j.id HAVING count(p.id)<>2 OR coalesce(sum(p.amount_minor),0)<>0) THEN
    RAISE EXCEPTION 'Captain earning postings are not balanced';
  END IF;
END $$;
ROLLBACK;
