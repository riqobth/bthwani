\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (8991),(8992);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('89910000-0000-4000-8000-000000000001',8991),
 ('89920000-0000-4000-8000-000000000001',8992);
INSERT INTO operators.operators(id,person_id,state) VALUES (8991,8991,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (8992,8992,'active');
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE
 op uuid := '89910000-0000-4000-8000-000000000001';
 merch uuid := '89920000-0000-4000-8000-000000000001';
 store bigint; draft bigint; item bigint; i integer;
 first_page jsonb; second_page jsonb; last_page jsonb; full_catalogue jsonb;
BEGIN
 store:=merchants.create_draft(merch,'89920000-0000-4000-8000-000000000002','متجر الصفحات');
 PERFORM merchants.save_draft(merch,store,1,'متجر الصفحات','مدينة','شارع','بقالة','submitted');
 PERFORM merchants.review_submission(op,store,2,'publish_direct','');
 FOR i IN 1..50 LOOP
  item:=catalog.create_item(merch,store,md5('page-test-'||i)::uuid,'صنف '||i,'قطعة',500,'YER',10,true);
 END LOOP;
 PERFORM catalog.create_item(merch,store,md5('page-hidden')::uuid,'صنف مخفي','قطعة',500,'YER',10,false);
 first_page:=catalog.public_catalogue_page(store,0);
 ASSERT jsonb_array_length(first_page)=24;
 second_page:=catalog.public_catalogue_page(store,(first_page->23->>'id')::bigint);
 ASSERT jsonb_array_length(second_page)=24;
 last_page:=catalog.public_catalogue_page(store,(second_page->23->>'id')::bigint);
 ASSERT jsonb_array_length(last_page)=2;
 ASSERT catalog.public_catalogue_page(store,(last_page->1->>'id')::bigint)='[]'::jsonb;
 full_catalogue:=catalog.public_catalogue_with_pickup(store);
 ASSERT first_page||second_page||last_page=full_catalogue;
 ASSERT catalog.public_catalogue_page(store+1,0)='[]'::jsonb;
 draft:=merchants.create_draft(merch,'89920000-0000-4000-8000-000000000003','متجر مسودة');
 PERFORM catalog.create_item(merch,draft,md5('page-draft')::uuid,'صنف مسودة','قطعة',500,'YER',10,true);
 ASSERT catalog.public_catalogue_page(draft,0)='[]'::jsonb;
END;
$$;
ROLLBACK;
