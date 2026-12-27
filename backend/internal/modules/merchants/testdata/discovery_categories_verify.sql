-- Exercise Operator-managed discovery categories in an isolated transaction.
BEGIN;
INSERT INTO identity.people(id) VALUES (904001);
INSERT INTO identity.identity_links(provider_subject,person_id)
VALUES ('00000000-0000-4000-8000-000000904001',904001);
INSERT INTO operators.operators(id,person_id,state) VALUES (904001,904001,'active');

DO $test$
DECLARE
    actor uuid := '00000000-0000-4000-8000-000000904001';
    request_key uuid := '00000000-0000-4000-8000-000000904002';
    payload jsonb := '{"nameAr":"فئة تجريبية","destination":"stores","icon":"grid","sortOrder":10,"active":true}';
    created jsonb;
    updated jsonb;
BEGIN
    IF merchants.manage_discovery_category('00000000-0000-4000-8000-000000904099',0,request_key,NULL,payload) IS NOT NULL THEN
        RAISE EXCEPTION 'Unauthorized discovery category creation was allowed';
    END IF;
    created := merchants.manage_discovery_category(actor,0,request_key,NULL,payload);
    IF jsonb_typeof(created) IS DISTINCT FROM 'object' OR created->>'revision' IS DISTINCT FROM '1'
       OR merchants.manage_discovery_category(actor,0,request_key,NULL,payload) IS DISTINCT FROM created THEN
        RAISE EXCEPTION 'Discovery category creation or replay failed';
    END IF;
    IF merchants.manage_discovery_category(actor,0,request_key,NULL,payload || '{"nameAr":"اسم مختلف"}') <> '409'::jsonb THEN
        RAISE EXCEPTION 'Conflicting discovery category replay was accepted';
    END IF;
    updated := merchants.manage_discovery_category(actor,(created->>'id')::bigint,NULL,1,
        payload || '{"active":false}');
    IF updated->>'revision' IS DISTINCT FROM '2' OR updated->>'active' IS DISTINCT FROM 'false'
       OR merchants.manage_discovery_category(actor,(created->>'id')::bigint,NULL,1,payload) <> '409'::jsonb THEN
        RAISE EXCEPTION 'Discovery category revision or retirement failed';
    END IF;
    IF merchants.discovery_category_page(NULL,false) <> '[]'::jsonb
       OR (SELECT count(*) FROM merchants.discovery_category_events WHERE category_id=(created->>'id')::bigint) <> 2 THEN
        RAISE EXCEPTION 'Discovery category visibility or audit failed';
    END IF;
END;
$test$;
ROLLBACK;
