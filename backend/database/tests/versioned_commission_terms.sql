\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
-- Synthetic fixture only. These are not approved commercial rates or actors.
INSERT INTO catalog.store_items
(id,store_id,request_id,title,unit,price_minor,currency,stock_qty)
VALUES (8201,8101,gen_random_uuid(),'Versioned terms fixture','piece',450,'YER',10),
       (8202,8101,gen_random_uuid(),'Expired currency fixture','piece',450,'USD',10);
INSERT INTO finance.store_agreement_versions
(id,store_id,currency,commission_bps,commission_basis,collector,payment_mode,rounding,effective,scope)
SELECT lpad(v.id::text,32,'0')::uuid,8101,v.currency,v.bps,
       'order_total','platform','wallet','truncate_minor',v.effective,'synthetic_preview'
FROM (VALUES
 (8201,'YER',400,tstzrange(now()-interval '1 hour',now()+interval '1 hour','[)')),
 (8202,'YER',0,tstzrange(now()+interval '1 hour',now()+interval '2 hours','[)')),
 (8203,'YER',200,tstzrange(now()-interval '30 minutes',now()+interval '30 minutes','[)')),
 (8204,'USD',300,tstzrange(now()-interval '2 hours',now()-interval '1 hour','[)'))
) v(id,currency,bps,effective);
DO $$
DECLARE v uuid := lpad('8201',32,'0');
BEGIN
    BEGIN
        INSERT INTO finance.agreement_reviews(version_id,consenting_person_id,reviewer_person_id,evidence_ref)
        VALUES (v,8102,8103,gen_random_uuid());
        RAISE EXCEPTION 'Expected consent prerequisite';
    EXCEPTION WHEN foreign_key_violation THEN NULL;
    END;
    BEGIN
        INSERT INTO finance.agreement_activations(version_id,store_id,currency,effective,activated_by,evidence_ref)
        SELECT id,store_id,currency,effective,8103,gen_random_uuid()
        FROM finance.store_agreement_versions WHERE id=v;
        RAISE EXCEPTION 'Expected review prerequisite';
    EXCEPTION WHEN foreign_key_violation THEN NULL;
    END;
    BEGIN
        UPDATE finance.store_agreement_versions SET commission_bps=500 WHERE id=v;
        RAISE EXCEPTION 'Expected immutable version';
    EXCEPTION WHEN check_violation THEN NULL;
    END;
END;
$$;
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE t text;
BEGIN
    FOREACH t IN ARRAY ARRAY['store_agreement_versions','agreement_consents','agreement_reviews','agreement_activations'] LOOP
        ASSERT NOT has_table_privilege('finance.'||t,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE');
    END LOOP;
    ASSERT NOT has_function_privilege('finance.capture_preview_order_terms(bigint)','EXECUTE');
    ASSERT finance.set_store_commission(lpad('8103',32,'0')::uuid,8101,500)=8101;
    ASSERT commerce.create_order(lpad('8101',32,'0')::uuid,8101,'82010000-0000-4000-8000-000000000001',ARRAY[8201]::bigint[],ARRAY[1])>0;
END;
$$;
RESET ROLE;
DO $$
BEGIN
    ASSERT (SELECT t.commission_bps=500 AND t.source='preview_configured' AND t.agreement_version_id IS NULL
        FROM finance.order_commission_terms t JOIN commerce.orders o ON o.id=t.order_id
        WHERE o.request_id='82010000-0000-4000-8000-000000000001');
END;
$$;
INSERT INTO finance.agreement_consents(version_id,person_id,evidence_ref)
SELECT id,8102,gen_random_uuid() FROM finance.store_agreement_versions;
DO $$
BEGIN
    BEGIN
        INSERT INTO finance.agreement_reviews(version_id,consenting_person_id,reviewer_person_id,evidence_ref)
        VALUES (lpad('8201',32,'0')::uuid,8102,8102,gen_random_uuid());
        RAISE EXCEPTION 'Expected independent review';
    EXCEPTION WHEN check_violation THEN NULL;
    END;
END;
$$;
INSERT INTO finance.agreement_reviews(version_id,consenting_person_id,reviewer_person_id,evidence_ref)
SELECT version_id,person_id,8103,gen_random_uuid() FROM finance.agreement_consents;
INSERT INTO finance.agreement_activations(version_id,store_id,currency,effective,activated_by,evidence_ref)
SELECT id,store_id,currency,effective,8103,gen_random_uuid()
FROM finance.store_agreement_versions WHERE id <> lpad('8203',32,'0')::uuid;
DO $$
DECLARE v uuid := lpad('8203',32,'0');
        edge timestamptz;
BEGIN
    BEGIN
        INSERT INTO finance.agreement_activations(version_id,store_id,currency,effective,activated_by,evidence_ref)
        SELECT id,store_id,currency,effective,8103,gen_random_uuid()
        FROM finance.store_agreement_versions WHERE id=v;
        RAISE EXCEPTION 'Expected overlapping schedule rejected';
    EXCEPTION WHEN exclusion_violation THEN NULL;
    END;
    SELECT upper(effective) INTO edge FROM finance.agreement_activations WHERE version_id=lpad('8201',32,'0')::uuid;
    ASSERT (SELECT version_id=lpad('8202',32,'0')::uuid FROM finance.agreement_activations
            WHERE store_id=8101 AND currency='YER' AND effective @> edge);
    ASSERT (SELECT version_id=lpad('8201',32,'0')::uuid FROM finance.agreement_activations
            WHERE store_id=8101 AND currency='YER' AND effective @> (edge-interval '1 microsecond'));
    BEGIN
        DELETE FROM finance.agreement_consents WHERE version_id=lpad('8201',32,'0')::uuid;
        RAISE EXCEPTION 'Expected immutable consent';
    EXCEPTION WHEN check_violation THEN NULL;
    END;
    BEGIN
        UPDATE finance.agreement_reviews SET evidence_ref=gen_random_uuid() WHERE version_id=lpad('8201',32,'0')::uuid;
        RAISE EXCEPTION 'Expected immutable review';
    EXCEPTION WHEN check_violation THEN NULL;
    END;
    BEGIN
        UPDATE finance.agreement_activations SET effective=tstzrange(now(),now()+interval '1 day','[)') WHERE version_id=lpad('8201',32,'0')::uuid;
        RAISE EXCEPTION 'Expected immutable activation';
    EXCEPTION WHEN check_violation THEN NULL;
    END;
END;
$$;
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE customer uuid := lpad('8101',32,'0');
        merchant uuid := lpad('8102',32,'0');
        op uuid := lpad('8103',32,'0');
        oid bigint;
        receipt bigint;
BEGIN
    ASSERT finance.set_store_commission(op,8101,600)=8101;
    oid:=commerce.create_order(customer,8101,'82010000-0000-4000-8000-000000000002',ARRAY[8201]::bigint[],ARRAY[1]);
    ASSERT oid>0;
    ASSERT commerce.create_order(customer,8101,'82010000-0000-4000-8000-000000000002',ARRAY[8201]::bigint[],ARRAY[1])=oid;
    ASSERT commerce.create_order(customer,8101,'82010000-0000-4000-8000-000000000003',ARRAY[8202]::bigint[],ARRAY[1])=-3;
    ASSERT finance.credit_customer_wallet(op,8101,gen_random_uuid(),1000,'YER')>0;
    ASSERT finance.hold_order_payment(customer,oid,gen_random_uuid())>0;
    ASSERT commerce.transition_store_order(merchant,8101,oid,1,'accept')=2;
    ASSERT commerce.transition_store_order(merchant,8101,oid,2,'mark_ready')=3;
    ASSERT commerce.transition_store_order(merchant,8101,oid,3,'complete')=4;
    ASSERT finance.settle_completed_order(merchant,8101,oid,600)=-1;
    receipt:=finance.settle_order_by_policy(op,oid);
    ASSERT receipt>0;
    ASSERT finance.settle_completed_order(merchant,8101,oid,400)=receipt;
END;
$$;
RESET ROLE;
DO $$
BEGIN
    ASSERT (SELECT t.commission_bps=400 AND t.source='preview_agreement'
        AND t.agreement_version_id=lpad('8201',32,'0')::uuid
        FROM finance.order_commission_terms t JOIN commerce.orders o ON o.id=t.order_id
        WHERE o.request_id='82010000-0000-4000-8000-000000000002');
    ASSERT (SELECT t.commission_bps=500 AND t.agreement_version_id IS NULL
        FROM finance.order_commission_terms t JOIN commerce.orders o ON o.id=t.order_id
        WHERE o.request_id='82010000-0000-4000-8000-000000000001');
    ASSERT NOT EXISTS (SELECT FROM commerce.orders WHERE request_id='82010000-0000-4000-8000-000000000003');
    ASSERT (SELECT stock_qty=10 FROM catalog.store_items WHERE id=8202);
    ASSERT (SELECT stock_qty=8 FROM catalog.store_items WHERE id=8201);
    ASSERT (SELECT j.settled_commission_bps=400
        FROM finance.journal_entries j JOIN commerce.orders o ON o.id=j.reference_id
        WHERE j.reference_type='order_settle' AND o.request_id='82010000-0000-4000-8000-000000000002');
    ASSERT NOT EXISTS (SELECT FROM finance.postings GROUP BY entry_id HAVING sum(amount_minor)<>0);
    ASSERT NOT EXISTS (SELECT FROM finance.accounts a LEFT JOIN
        (SELECT account_id,sum(amount_minor) total FROM finance.postings GROUP BY account_id) p ON p.account_id=a.id
        WHERE a.balance_minor<>coalesce(p.total,0));
END;
$$;
ROLLBACK;
