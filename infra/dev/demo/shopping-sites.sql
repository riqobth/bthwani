-- Local synthetic site approvals only. This does not authorize purchases.
-- Preserve subsequent Operator changes when the market is replayed.
DO $$
DECLARE
    publisher uuid;
    site record;
    receipt jsonb;
BEGIN
    SELECT provider_subject INTO STRICT publisher
      FROM identity.identity_links WHERE person_id=5;
    FOR site IN SELECT * FROM (VALUES
        ('00000000-0000-4000-8000-00000000d101'::uuid, 'شي إن (تجريبي)', 'shein.com'),
        ('00000000-0000-4000-8000-00000000d102'::uuid, 'علي إكسبريس (تجريبي)', 'aliexpress.com'),
        ('00000000-0000-4000-8000-00000000d103'::uuid, 'أمازون (تجريبي)', 'amazon.com'),
        ('00000000-0000-4000-8000-00000000d104'::uuid, 'نون (تجريبي)', 'noon.com')
    ) AS examples(key, name, domain)
    LOOP
        IF EXISTS (SELECT FROM shopping.sites WHERE domain=site.domain OR creation_key=site.key) THEN
            CONTINUE;
        END IF;
        receipt := shopping.save_site(publisher,0,site.key,NULL,site.name,site.domain,true);
        IF jsonb_typeof(receipt) IS DISTINCT FROM 'object' THEN
            RAISE EXCEPTION 'Synthetic shopping site failed: %',site.domain;
        END IF;
    END LOOP;
END $$;

-- The local Operator can publish synthetic payment policies.
INSERT INTO finance.shopping_policy_publishers(person_id,enabled) VALUES(5,true)
 ON CONFLICT(person_id) DO NOTHING;
INSERT INTO finance.shopping_settlement_approvers(person_id,enabled) VALUES(5,true)
 ON CONFLICT(person_id) DO NOTHING;

-- Synthetic wallet funding for the Customer shopping journey.
DO $$
DECLARE op uuid; wallet uuid:='00000000-0000-4000-8000-00000000e200'; receipt jsonb;
BEGIN
 SELECT provider_subject INTO STRICT op FROM identity.identity_links WHERE person_id=5;
 INSERT INTO finance.synthetic_wallet_bindings(provider,wallet_ref,role,person_id,merchant_id)
 VALUES('synthetic-a',wallet,'customer',1,NULL) ON CONFLICT DO NOTHING;
 IF NOT EXISTS(SELECT FROM finance.synthetic_wallet_bindings WHERE provider='synthetic-a'
  AND wallet_ref=wallet AND role='customer' AND person_id=1 AND merchant_id IS NULL)
 THEN RAISE EXCEPTION 'Conflicting synthetic shopping wallet'; END IF;
 receipt:=finance.reconcile_synthetic_topup(op,'synthetic-a','00000000-0000-4000-8000-00000000e201',
  wallet,'confirmed','YER',20000,0,20000);
 IF receipt->>'status' IS DISTINCT FROM 'confirmed' THEN RAISE EXCEPTION 'Shopping demo funding failed'; END IF;
END $$;
