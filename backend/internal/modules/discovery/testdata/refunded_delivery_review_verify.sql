-- Run after the synthetic loyalty delivery inside a transaction that is rolled back.
-- Attach a matching synthetic preview agreement to exercise the verified refund path.
DO $test$
DECLARE c uuid; m uuid; op uuid; n bigint; shop bigint; item bigint; qty integer;
 v text; result jsonb; rid bigint; refund_key uuid:=gen_random_uuid(); refund_version text;
BEGIN
 SELECT provider_subject INTO STRICT c FROM identity.identity_links WHERE person_id=7101;
 SELECT provider_subject INTO STRICT m FROM identity.identity_links WHERE person_id=1;
 SELECT provider_subject INTO STRICT op FROM identity.identity_links WHERE person_id=5;
 SELECT id,store_id INTO STRICT n,shop FROM commerce.orders WHERE request_id='00000000-0000-4000-8000-00000000d0b0';
 -- Attach a synthetic preview agreement matching the captured commission.
 PERFORM set_config('session_replication_role','replica',true);
 INSERT INTO finance.store_agreement_versions(id,store_id,currency,commission_bps,commission_basis,collector,payment_mode,rounding,effective,scope)
 VALUES('00000000-0000-4000-8000-00000000d0e1',shop,'YER',500,'order_total','platform','wallet','truncate_minor',
  tstzrange('2020-01-01','2100-01-01','[)'),'synthetic_preview');
 INSERT INTO finance.agreement_activations(version_id,store_id,currency,effective,activated_by,evidence_ref)
 VALUES('00000000-0000-4000-8000-00000000d0e1',shop,'YER',tstzrange('2020-01-01','2100-01-01','[)'),5,
  '00000000-0000-4000-8000-00000000d0e1');
 UPDATE finance.order_commission_terms SET source='preview_agreement',agreement_version_id='00000000-0000-4000-8000-00000000d0e1'
 WHERE order_id=n;
 PERFORM set_config('session_replication_role','origin',true);
 IF NOT EXISTS(SELECT FROM fulfillment.deliveries WHERE order_id=n AND stage='delivered')
 THEN RAISE EXCEPTION 'A delivered handoff is required'; END IF;
 INSERT INTO finance.synthetic_refund_approvers(person_id) VALUES(5) ON CONFLICT DO NOTHING;
 PERFORM commerce.request_after_delivery_review(c,n,'wrong_item');
 PERFORM commerce.ack_after_delivery_review(m,shop,n);
 FOR item,qty IN SELECT item_id,quantity FROM commerce.order_items WHERE order_id=n LOOP
  result:=commerce.record_return_inspection(m,shop,n,item,'receive',qty,NULL);
  IF jsonb_typeof(result)<>'object' THEN RAISE EXCEPTION 'Receive %',result; END IF;
  result:=commerce.record_return_inspection(m,shop,n,item,'inspect',NULL,'apparently_intact');
  IF jsonb_typeof(result)<>'object' THEN RAISE EXCEPTION 'Inspect %',result; END IF;
 END LOOP;
 v:=finance.return_evidence_version(finance.return_evidence_snapshot(n,(SELECT min(item_id) FROM commerce.order_items WHERE order_id=n)));
 result:=finance.attest_return_coupon_evidence(op,n,(SELECT min(item_id) FROM commerce.order_items WHERE order_id=n),v,EXISTS(SELECT FROM promotions.order_redemptions WHERE order_id=n));
 IF result->>'state' IS DISTINCT FROM 'recorded' THEN RAISE EXCEPTION 'Attestation %',result; END IF;
 SELECT min(item_id) INTO item FROM commerce.order_items WHERE order_id=n;
 result:=finance.read_inspected_wallet_refund(op,n,item);
 IF result->>'evidenceVersion' IS NULL THEN RAISE EXCEPTION 'Candidate %',result; END IF;
 refund_version:=result->>'evidenceVersion';
 result:=finance.refund_inspected_wallet_order(op,n,item,refund_key,refund_version,'full_return_verified');
 IF (result->>'amountMinor')::bigint IS DISTINCT FROM (SELECT total_minor FROM commerce.orders WHERE id=n)
 OR finance.refund_inspected_wallet_order(op,n,item,refund_key,refund_version,'full_return_verified') IS DISTINCT FROM result
 THEN RAISE EXCEPTION 'Full refund or replay failed %',result; END IF;
 IF jsonb_typeof(result)<>'object' THEN RAISE EXCEPTION 'Refund %',result; END IF;
 IF (SELECT status FROM commerce.orders WHERE id=n)<>'completed' THEN RAISE EXCEPTION 'Delivered status lost'; END IF;
 result:=discovery.order_store_rating(c,n,4,NULL);
 IF result->>'score' IS DISTINCT FROM '4' THEN RAISE EXCEPTION 'Rating %',result; END IF;
 result:=discovery.customer_review(c,n,'Synthetic review after refund');
 IF result->>'state' IS DISTINCT FROM 'pending' THEN RAISE EXCEPTION 'Review %',result; END IF;
 IF discovery.order_store_rating(m,n,5,NULL) IS DISTINCT FROM '404'::jsonb
 OR discovery.customer_review(m,n,'Unauthorized') IS DISTINCT FROM '404'::jsonb
 THEN RAISE EXCEPTION 'Unauthorized review accepted'; END IF;
 SELECT id INTO STRICT rid FROM discovery.store_reviews WHERE order_id=n;
 result:=discovery.decide_review(op,rid,1,'published','Synthetic moderation');
 IF result->>'state' IS DISTINCT FROM 'published'
 OR discovery.order_store_rating(c,n,NULL,NULL)->>'score' IS DISTINCT FROM '4'
 THEN RAISE EXCEPTION 'Moderation or readback failed %',result; END IF;
END $test$;
