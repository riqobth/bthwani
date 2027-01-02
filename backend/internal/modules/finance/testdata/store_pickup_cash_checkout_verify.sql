-- Exercise the real checkout and merchant transition with synthetic agreements.
BEGIN;
DO $$
DECLARE shop bigint; item bigint; owner uuid; customer uuid; version uuid:=gen_random_uuid();
 ord bigint; rev bigint;
BEGIN
 SELECT store_id INTO STRICT shop FROM merchants.store_drafts WHERE original_name='سوق الحي التجريبي';
 SELECT id INTO STRICT item FROM catalog.store_items WHERE store_id=shop ORDER BY id LIMIT 1;
 SELECT provider_subject INTO STRICT owner FROM identity.identity_links WHERE person_id=1;
 SELECT provider_subject INTO STRICT customer FROM identity.identity_links WHERE person_id=7101;
 INSERT INTO finance.store_agreement_versions(id,store_id,currency,commission_bps,commission_basis,collector,payment_mode,rounding,effective,scope)
 VALUES(version,shop,'YER',500,'order_total','store','cash','truncate_minor',tstzrange('2020-01-01','2100-01-01','[)'),'synthetic_preview');
 IF finance.consent_merchant_agreement_version(owner,shop,version) IS NULL THEN RAISE EXCEPTION 'Consent failed'; END IF;
 INSERT INTO finance.agreement_reviews(version_id,consenting_person_id,reviewer_person_id,evidence_ref)
 VALUES(version,1,5,gen_random_uuid());
 INSERT INTO finance.agreement_activations(version_id,store_id,currency,effective,activated_by,evidence_ref)
 SELECT id,store_id,currency,effective,5,gen_random_uuid() FROM finance.store_agreement_versions WHERE id=version;
 IF finance.customer_checkout_payment_readiness(shop,'YER')<>'pickup_cash' THEN RAISE EXCEPTION 'Readiness mismatch'; END IF;
 ord:=commerce.create_order_with_tender(customer,shop,gen_random_uuid(),ARRAY[item],ARRAY[1],
  'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'cash',true);
 IF ord<=0 THEN RAISE EXCEPTION 'Pickup checkout rejected: %',ord; END IF;
 SELECT revision INTO rev FROM commerce.orders WHERE id=ord;
 rev:=commerce.transition_store_order(owner,shop,ord,rev,'accept');
 IF rev<=0 THEN RAISE EXCEPTION 'Accept failed'; END IF;
 rev:=commerce.transition_store_order(owner,shop,ord,rev,'mark_ready');
 IF rev<=0 THEN RAISE EXCEPTION 'Ready failed'; END IF;
 rev:=commerce.transition_store_order(owner,shop,ord,rev,'complete');
 IF rev<=0 OR NOT EXISTS(SELECT FROM finance.store_pickup_cash_receipts WHERE order_id=ord)
 THEN RAISE EXCEPTION 'Completion failed'; END IF;
 IF NOT EXISTS(SELECT FROM commerce.customer_orders WHERE id=ord AND payment_status='cash_collected')
 THEN RAISE EXCEPTION 'Customer collection readback failed'; END IF;
END $$;
ROLLBACK;
