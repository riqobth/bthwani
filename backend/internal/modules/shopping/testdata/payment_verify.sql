DO $$
DECLARE customer uuid; op uuid; area bigint; site bigint; req bigint; rev bigint; qrev bigint;
 cmd uuid:='00000000-0000-4000-8000-000000903921'; wallet uuid:='00000000-0000-4000-8000-000000903922';
 receipt jsonb; before_balance bigint; after_balance bigint; second bigint; r2 bigint; q2 bigint;
 vehicle bigint; grp bigint; ev bigint; cleared jsonb;
BEGIN
 SELECT provider_subject INTO STRICT customer FROM identity.identity_links WHERE person_id=1;
 SELECT provider_subject INTO STRICT op FROM identity.identity_links WHERE person_id=5;
 SELECT id INTO STRICT area FROM geography.service_areas WHERE active ORDER BY id LIMIT 1;
 receipt:=shopping.save_site(op,0,'00000000-0000-4000-8000-000000903920',NULL,'اختبار الدفع','payment-verify.example',true);
 site:=(receipt->>'id')::bigint;
 SELECT id,revision INTO STRICT req,rev FROM shopping.create_request_for_site(customer,
  '00000000-0000-4000-8000-000000903923','https://payment-verify.example/item','',1,
  jsonb_build_object('kind','manual','serviceAreaId',area,'address','عنوان تجريبي','recipientName','عميل تجريبي'),site);
 qrev:=shopping.issue_quote_with_estimate(op,req,rev,1,'USD',2500,700,300,1000,
  clock_timestamp()+interval '1 day',clock_timestamp()+interval '5 days');
 IF (SELECT initial_minor FROM finance.shopping_quote_terms t JOIN shopping.quotes q ON q.id=t.quote_id WHERE q.request_id=req)<>3600
 THEN RAISE EXCEPTION 'Incorrect installment'; END IF;
 BEGIN
  PERFORM finance.accept_shopping_quote(customer,req,qrev,1,'split',3500);
  RAISE EXCEPTION 'Incorrect amount accepted';
 EXCEPTION WHEN SQLSTATE 'PT409' THEN NULL; END;
 BEGIN
  PERFORM finance.accept_shopping_quote(customer,req,qrev,1,'split',3600);
  RAISE EXCEPTION 'Unfunded wallet accepted';
 EXCEPTION WHEN SQLSTATE 'PT402' THEN NULL; END;
 IF (SELECT state FROM shopping.requests WHERE id=req)<>'quoted' THEN RAISE EXCEPTION 'Failed payment changed quote'; END IF;
 INSERT INTO finance.synthetic_wallet_bindings(provider,wallet_ref,role,person_id,merchant_id)
 VALUES('synthetic-a',wallet,'customer',1,NULL);
 receipt:=finance.reconcile_synthetic_topup(op,'synthetic-a','00000000-0000-4000-8000-000000903924',wallet,'confirmed','USD',10000,0,10000);
 IF receipt->>'status'<>'confirmed' THEN RAISE EXCEPTION 'Topup failed'; END IF;
 rev:=finance.accept_shopping_quote(customer,req,qrev,1,'split',3600);
 IF finance.accept_shopping_quote(customer,req,qrev,1,'split',3600)<>rev OR finance.shopping_paid(req,1)<>3600
 THEN RAISE EXCEPTION 'Initial replay duplicated payment'; END IF;
 BEGIN
  PERFORM finance.pay_shopping_balance(customer,req,rev,900);
  RAISE EXCEPTION 'Premature balance accepted';
 EXCEPTION WHEN SQLSTATE 'PT409' THEN NULL; END;
 rev:=shopping.begin_purchase(op,req,rev,cmd);
 rev:=shopping.record_purchase_outcome(op,req,rev,cmd,'unknown',NULL,'network timeout');
 BEGIN
  PERFORM shopping.begin_purchase(op,req,rev,'00000000-0000-4000-8000-000000903925');
  RAISE EXCEPTION 'Duplicate unknown purchase allowed';
 EXCEPTION WHEN SQLSTATE 'PT409' THEN NULL; END;
 rev:=shopping.record_purchase_outcome(op,req,rev,cmd,'confirmed','synthetic-order-1',NULL);
 rev:=shopping.record_hub_receipt(op,req,rev,'سليم تجريبي');
 ALTER TABLE shopping.requests DISABLE TRIGGER guard_shopping_custody;
 BEGIN
  UPDATE shopping.requests SET state='grouped_assigned',revision=revision+1 WHERE id=req;
  RAISE EXCEPTION 'Unpaid distribution allowed';
 EXCEPTION WHEN SQLSTATE 'PT409' THEN NULL; END;
 ALTER TABLE shopping.requests ENABLE TRIGGER guard_shopping_custody;
 rev:=finance.pay_shopping_balance(customer,req,rev,900);
 IF finance.pay_shopping_balance(customer,req,rev-1,900)<>rev OR finance.shopping_paid(req,1)<>4500
 THEN RAISE EXCEPTION 'Balance replay duplicated payment'; END IF;
 SELECT balance_minor INTO STRICT after_balance FROM finance.accounts
 WHERE owner_type='customer' AND owner_id=1 AND account_kind='available' AND currency='USD';
 IF after_balance<>5500 THEN RAISE EXCEPTION 'Incorrect wallet balance %',after_balance; END IF;
 -- Synthetic custody evidence exercises the Finance posting independently of dispatch.
 INSERT INTO fulfillment.captains(person_id,active) VALUES(7102,true) ON CONFLICT DO NOTHING;
 INSERT INTO fulfillment.registered_vehicles(captain_person_id,vehicle_type,plate_number,make_model,color)
 VALUES(7102,'car','SHOPPING-TEST','Synthetic','white') RETURNING id INTO vehicle;
 INSERT INTO fulfillment.shopping_groups(captain_person_id,vehicle_id,selection_revision,identity_revision,selected_by)
 VALUES(7102,vehicle,1,1,5) RETURNING id INTO grp;
 INSERT INTO fulfillment.shopping_group_items(group_id,request_id,request_revision,state,revision)
 VALUES(grp,req,rev,'delivered',2);
 INSERT INTO fulfillment.shopping_group_proofs(group_id,request_id,code_digest,confirmed_by,confirmed_key,confirmed_at)
 VALUES(grp,req,'synthetic',1,'00000000-0000-4000-8000-000000903927',clock_timestamp());
 UPDATE shopping.requests SET state='delivered',revision=revision+1 WHERE id=req;
 INSERT INTO fulfillment.shopping_group_events(group_id,request_id,actor_id,action)
 VALUES(grp,req,1,'confirm_delivery') RETURNING id INTO ev;
 BEGIN
  PERFORM finance.clear_shopping_delivery(customer,ev);
  RAISE EXCEPTION 'Customer cleared a settlement';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 cleared:=finance.clear_shopping_delivery(op,ev);
 IF finance.clear_shopping_delivery(op,ev)<>cleared OR
  shopping.finance_custody_evidence(ev)->>'settlementState'<>'clearing_recorded' OR
  (SELECT count(*) FROM finance.journal_entries WHERE reference_type='shopping_settle' AND reference_id=req)<>1
 THEN RAISE EXCEPTION 'Settlement replay failed'; END IF;
 SELECT id,revision INTO STRICT second,r2 FROM shopping.create_request_for_site(customer,
  '00000000-0000-4000-8000-000000903926','https://payment-verify.example/item2','',1,
  jsonb_build_object('kind','manual','serviceAreaId',area,'address','عنوان تجريبي','recipientName','عميل تجريبي'),site);
 q2:=shopping.issue_quote_with_estimate(op,second,r2,1,'USD',1000,0,0,1000,
  clock_timestamp()+interval '1 day',clock_timestamp()+interval '5 days');
 r2:=finance.accept_shopping_quote(customer,second,q2,1,'full',2000);
 r2:=shopping.cancel_request(customer,second,r2);
 SELECT balance_minor INTO STRICT before_balance FROM finance.accounts
 WHERE owner_type='customer' AND owner_id=1 AND account_kind='available' AND currency='USD';
 IF before_balance<>after_balance OR NOT EXISTS(SELECT FROM finance.journal_entries
   WHERE reference_type='shopping_refund' AND reference_id=second)
 THEN RAISE EXCEPTION 'Cancellation did not refund exactly once'; END IF;
 BEGIN
  PERFORM finance.publish_shopping_policy(customer,1,10000,'00000000-0000-4000-8000-000000903928');
  RAISE EXCEPTION 'Customer published a policy';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 receipt:=finance.publish_shopping_policy(op,1,10000,'00000000-0000-4000-8000-000000903928');
 IF receipt->>'initialBps'<>'10000' OR
    finance.publish_shopping_policy(op,1,10000,'00000000-0000-4000-8000-000000903928')<>receipt
 THEN RAISE EXCEPTION 'Policy replay failed'; END IF;
 IF (SELECT initial_minor FROM finance.shopping_quote_terms t JOIN shopping.quotes q ON q.id=t.quote_id
      WHERE q.request_id=req)<>3600 THEN RAISE EXCEPTION 'Published policy changed accepted quote'; END IF;
END $$;
