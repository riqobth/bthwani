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
