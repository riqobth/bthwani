-- Runs in the disposable database with the synthetic identity from refund_seed.sql.
BEGIN;
DO $$
DECLARE
    publisher uuid := '00000000-0000-4000-8000-000000000101';
    customer uuid := '00000000-0000-4000-8000-000000000102';
    request_key uuid := '00000000-0000-4000-8000-000000903001';
    created jsonb;
    updated jsonb;
    v_site_id bigint;
BEGIN
    IF shopping.list_sites(publisher, true) IS NOT NULL OR
       shopping.save_site(publisher, 0, request_key, NULL, 'Test site', 'site-verify.example', true) IS NOT NULL THEN
        RAISE EXCEPTION 'An operator without publishing permission can manage sites';
    END IF;
    INSERT INTO shopping.site_publishers(person_id) VALUES (900101);
    IF shopping.list_sites(customer, true) IS NOT NULL OR
       shopping.save_site(customer, 0, request_key, NULL, 'Test site', 'site-verify.example', true) IS NOT NULL THEN
        RAISE EXCEPTION 'A customer can manage sites';
    END IF;
    created := shopping.save_site(publisher, 0, request_key, NULL, 'Test site', 'site-verify.example', true);
    v_site_id := (created->>'id')::bigint;
    IF v_site_id IS NULL OR created->>'revision' IS DISTINCT FROM '1' OR
       shopping.save_site(publisher, 0, request_key, NULL, 'Test site', 'site-verify.example', true) IS DISTINCT FROM created OR
       shopping.save_site(publisher, 0, request_key, NULL, 'Changed', 'site-verify.example', true) IS DISTINCT FROM '409'::jsonb THEN
        RAISE EXCEPTION 'Site creation or replay was inconsistent';
    END IF;
    IF NOT shopping.list_sites(NULL, false) @> jsonb_build_array(created) THEN
        RAISE EXCEPTION 'Published site missing from public readback';
    END IF;
    updated := shopping.save_site(publisher, v_site_id, NULL, 1, 'Test site', 'site-verify.example', false);
    IF updated->>'revision' IS DISTINCT FROM '2' OR updated->>'active' IS DISTINCT FROM 'false' OR
       shopping.save_site(publisher, v_site_id, NULL, 1, 'Test site', 'site-verify.example', false) IS DISTINCT FROM updated OR
       shopping.save_site(publisher, v_site_id, NULL, 1, 'Changed', 'site-verify.example', false) IS DISTINCT FROM '409'::jsonb OR
       shopping.list_sites(NULL, false) @> jsonb_build_array(updated) OR
       NOT shopping.list_sites(publisher, true) @> jsonb_build_array(updated) THEN
        RAISE EXCEPTION 'Site revision, replay, conflict or visibility was inconsistent';
    END IF;
    UPDATE shopping.site_publishers SET active=false WHERE person_id=900101;
    IF shopping.list_sites(publisher, true) IS NOT NULL OR
       shopping.save_site(publisher, v_site_id, NULL, 2, 'Changed', 'site-verify.example', true) IS NOT NULL THEN
        RAISE EXCEPTION 'Revoked site publishing permission remains effective';
    END IF;
    IF (SELECT count(*) FROM shopping.site_revisions WHERE site_id=v_site_id) <> 2 THEN
        RAISE EXCEPTION 'Site replay produced extra revisions';
    END IF;
END;
$$;
ROLLBACK;
