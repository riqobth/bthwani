\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (89991),(89992);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('89991000-0000-4000-8000-000000000001',89991);
INSERT INTO merchants.merchants(id,person_id,state) VALUES (89991,89991,'active');
DO $$
DECLARE
 a bigint;
 b bigint;
 result jsonb;
 a_rank bigint;
 b_rank bigint;
BEGIN
 a:=merchants.create_draft('89991000-0000-4000-8000-000000000001','89991000-0000-4000-8000-000000000002','متجر أ');
 b:=merchants.create_draft('89991000-0000-4000-8000-000000000001','89991000-0000-4000-8000-000000000003','متجر ب');
 ASSERT a>0 AND b>a;
 INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor,created_at)
 SELECT 899920000+n,md5('ranking-a-'||n)::uuid,89992,a,'completed','USD',100,statement_timestamp()-interval '1 day'
 FROM generate_series(1,100) n
 UNION ALL
 SELECT 899930000+n,md5('ranking-b-'||n)::uuid,89992,b,'completed','YER',999999,statement_timestamp()-interval '1 day'
 FROM generate_series(1,100) n;
 EXECUTE 'SET LOCAL ROLE scope_runtime';
 result:=commerce.operator_platform_analytics(7);
 SELECT ord INTO a_rank FROM jsonb_array_elements(result->'topStores') WITH ORDINALITY AS x(e,ord)
 WHERE (e->>'storeId')::bigint=a;
 SELECT ord INTO b_rank FROM jsonb_array_elements(result->'topStores') WITH ORDINALITY AS x(e,ord)
 WHERE (e->>'storeId')::bigint=b;
 ASSERT a_rank IS NOT NULL AND b_rank IS NOT NULL AND a_rank<b_rank;
END;
$$;
ROLLBACK;
