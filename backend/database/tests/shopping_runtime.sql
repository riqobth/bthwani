-- Exercise the application role and the quote boundary without privileged reads.
BEGIN;
INSERT INTO identity.people(id) VALUES (992901),(992902),(992903);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('a0000000-0000-4000-8000-000000000001',992901),
 ('a0000000-0000-4000-8000-000000000002',992902),
 ('a0000000-0000-4000-8000-000000000003',992903);
INSERT INTO operators.operators(id,person_id,state) VALUES (992901,992901,'active');
INSERT INTO shopping.grants(person_id,capability) VALUES (992901,'sourcing_manage');
INSERT INTO developer.grants(person_id,capability) VALUES (992901,'credentials_manage');
INSERT INTO developer.scope_grants(person_id,capability,owner_scope) VALUES (992901,'credentials_manage','tenant-a');
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE
 op uuid := 'a0000000-0000-4000-8000-000000000001';
 customer uuid := 'a0000000-0000-4000-8000-000000000002';
 other_customer uuid := 'a0000000-0000-4000-8000-000000000003';
 request_id bigint;
BEGIN
 PERFORM * FROM developer.list_credentials(op,NULL);
 BEGIN
  PERFORM * FROM developer.list_credentials(other_customer,NULL);
  RAISE EXCEPTION 'ungranted developer read succeeded';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
 END;
 BEGIN
  PERFORM 1 FROM developer.api_credentials;
  RAISE EXCEPTION 'direct table access succeeded';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
 END;
 PERFORM developer.create_credential(op,'tenant-a','btw_abcdef12',repeat('a',64),ARRAY['orders:read'],NULL);
 BEGIN
  PERFORM developer.create_credential(op,'tenant-b','btw_abcdef13',repeat('b',64),ARRAY['orders:read'],NULL);
  RAISE EXCEPTION 'foreign credential created';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
 END;
 request_id := shopping.create_request(customer,'https://example.com/item','blue',1);
 IF (SELECT count(*) FROM shopping.list_customer_requests(other_customer,NULL)) <> 0 THEN
  RAISE EXCEPTION 'foreign customer read succeeded';
 END IF;
 PERFORM shopping.issue_quote(op,request_id,1,1,'USD',5000,0,0,0,clock_timestamp()+interval '1 hour');
 PERFORM shopping.issue_quote(op,request_id,2,2,'USD',7000,0,0,0,clock_timestamp()+interval '1 hour');
 BEGIN
  PERFORM shopping.accept_quote(customer,request_id,3,1);
  RAISE EXCEPTION 'replaced quote accepted';
 EXCEPTION WHEN SQLSTATE 'PT409' THEN NULL;
 END;
 BEGIN
  PERFORM shopping.accept_quote(other_customer,request_id,3,2);
  RAISE EXCEPTION 'foreign customer accepted';
 EXCEPTION WHEN SQLSTATE 'PT409' THEN NULL;
 END;
 IF shopping.accept_quote(customer,request_id,3,2) <> 4 THEN RAISE EXCEPTION 'wrong revision'; END IF;
 BEGIN
  PERFORM shopping.cancel_request(customer,request_id,3);
  RAISE EXCEPTION 'stale cancellation succeeded';
 EXCEPTION WHEN SQLSTATE 'PT409' THEN NULL;
 END;
END;
$$;
RESET ROLE;
ROLLBACK;
