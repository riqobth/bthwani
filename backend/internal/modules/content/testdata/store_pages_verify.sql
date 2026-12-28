-- The isolated checkout fixture supplies a published Store and a different Customer.
BEGIN;
INSERT INTO identity.identity_links(provider_subject,person_id)
 VALUES ('00000000-0000-4000-8000-000000902002',902002);
INSERT INTO identity.store_access_grants(person_id,store_id) VALUES(902002,902002);
SET LOCAL ROLE scope_runtime;
DO $test$
DECLARE owner_id uuid:='00000000-0000-4000-8000-000000902002';
 other_id uuid:='00000000-0000-4000-8000-000000902001';
 request_id uuid:='00000000-0000-4000-8000-000000980021';
 first jsonb; withdrawn jsonb;
BEGIN
 IF content.store_pages(other_id,902002,false) IS DISTINCT FROM '404'::jsonb OR
  content.change_store_page(other_id,902002,'returns',0,request_id,'published','إرجاع','') IS DISTINCT FROM '404'::jsonb OR
  content.store_pages(NULL,999999999,true) IS DISTINCT FROM '404'::jsonb OR
  content.store_pages(NULL,902002,true) IS DISTINCT FROM '[]'::jsonb
 THEN RAISE EXCEPTION 'Store page access or initial state failed'; END IF;
 first:=content.change_store_page(owner_id,902002,'returns',0,request_id,'published','إرجاع','Returns');
 IF first->>'revision' IS DISTINCT FROM '1' OR first->>'status' IS DISTINCT FROM 'published' OR first->>'effectiveAt' IS NULL OR
  jsonb_array_length(content.store_pages(NULL,902002,true)) IS DISTINCT FROM 1 OR
  content.change_store_page(owner_id,902002,'returns',0,request_id,'published','إرجاع','Returns') IS DISTINCT FROM first OR
  content.change_store_page(owner_id,902002,'returns',0,request_id,'published','نص مختلف','') IS DISTINCT FROM '409'::jsonb OR
  content.change_store_page(owner_id,902002,'returns',0,'00000000-0000-4000-8000-000000980022','published','نص','') IS DISTINCT FROM '409'::jsonb OR
  content.change_store_page(owner_id,902002,'faq',0,request_id,'published','نص','') IS DISTINCT FROM '409'::jsonb
 THEN RAISE EXCEPTION 'Publication or replay failed: %',first; END IF;
 withdrawn:=content.change_store_page(owner_id,902002,'returns',1,'00000000-0000-4000-8000-000000980023','withdrawn','','');
 IF withdrawn->>'revision' IS DISTINCT FROM '2' OR content.store_pages(NULL,902002,true) IS DISTINCT FROM '[]'::jsonb OR
  jsonb_array_length(content.store_page_history(owner_id,902002,'returns',0)) IS DISTINCT FROM 2 OR
  content.store_page_history(other_id,902002,'returns',0) IS DISTINCT FROM '404'::jsonb OR
  content.change_store_page(owner_id,902002,'returns',0,request_id,'published','إرجاع','Returns') IS DISTINCT FROM first OR
  content.store_pages(NULL,902002,true) IS DISTINCT FROM '[]'::jsonb
 THEN RAISE EXCEPTION 'Withdrawal, history or old replay failed'; END IF;
 IF content.change_store_page(owner_id,902002,'returns',2,'00000000-0000-4000-8000-000000980024','withdrawn','','') IS DISTINCT FROM '409'::jsonb OR
  content.change_store_page(owner_id,902002,'returns',2,'00000000-0000-4000-8000-000000980024','published','','') IS DISTINCT FROM '400'::jsonb
 THEN RAISE EXCEPTION 'Invalid change was accepted'; END IF;
 first:=content.change_store_page(owner_id,902002,'returns',2,'00000000-0000-4000-8000-000000980024','published','نسخة جديدة','');
 IF first->>'revision' IS DISTINCT FROM '3' OR jsonb_array_length(content.store_pages(NULL,902002,true)) IS DISTINCT FROM 1 OR
  jsonb_array_length(content.store_page_history(owner_id,902002,'returns',2)) IS DISTINCT FROM 1
 THEN RAISE EXCEPTION 'Republication or history cursor failed'; END IF;
END;
$test$;
RESET ROLE;
UPDATE identity.store_access_grants SET revoked_at=clock_timestamp() WHERE person_id=902002 AND store_id=902002;
SET LOCAL ROLE scope_runtime;
DO $test$
BEGIN
 IF content.store_pages('00000000-0000-4000-8000-000000902002',902002,false) IS DISTINCT FROM '404'::jsonb OR
  content.store_page_history('00000000-0000-4000-8000-000000902002',902002,'returns',0) IS DISTINCT FROM '404'::jsonb OR
  content.change_store_page('00000000-0000-4000-8000-000000902002',902002,'returns',0,
   '00000000-0000-4000-8000-000000980021','published','إرجاع','Returns') IS DISTINCT FROM '404'::jsonb
 THEN RAISE EXCEPTION 'Revoked owner retained access'; END IF;
END;
$test$;
ROLLBACK;
