BEGIN;
SET LOCAL session_replication_role = replica;
INSERT INTO identity.people(id) VALUES (938101), (938102), (938103);
INSERT INTO identity.identity_links(provider_subject, person_id) VALUES
 ('00000000-0000-4000-8000-000000938101',938101),
 ('00000000-0000-4000-8000-000000938102',938102),
 ('00000000-0000-4000-8000-000000938103',938103);
SET LOCAL session_replication_role = origin;
DO $test$
DECLARE payer uuid:='00000000-0000-4000-8000-000000938101';
 recipient uuid:='00000000-0000-4000-8000-000000938102';
 outsider uuid:='00000000-0000-4000-8000-000000938103';
 page jsonb; last_id bigint; i integer;
BEGIN
 FOR i IN 1..101 LOOP
  PERFORM finance.issue_gift_credit(payer,gen_random_uuid(),938102,1000,0,'YER',NULL);
 END LOOP;
 page:=finance.read_my_gift_credits(payer,NULL);
 IF jsonb_array_length(page->'credits') IS DISTINCT FROM 100 OR page->>'nextBeforeId' IS NULL THEN
  RAISE EXCEPTION 'Missing first page'; END IF;
 last_id:=(page->>'nextBeforeId')::bigint;
 IF last_id IS DISTINCT FROM (page->'credits'->99->>'id')::bigint OR
    page->'credits'->0 ? 'events' THEN RAISE EXCEPTION 'Invalid page cursor or detail leak'; END IF;
 IF (page - 'credits' -> 'credits') IS NOT NULL THEN RAISE EXCEPTION 'Missing credits must be rejected'; END IF;
 IF finance.read_gift_credit(recipient,last_id)->>'id' IS DISTINCT FROM last_id::text THEN
  RAISE EXCEPTION 'List and detail recipient access differ'; END IF;
 page:=finance.read_my_gift_credits(payer,last_id);
 IF jsonb_array_length(page->'credits') IS DISTINCT FROM 1 OR page->>'nextBeforeId' IS NOT NULL
    OR (page->'credits'->0->>'id') IS NULL OR (page->'credits'->0->>'id')::bigint>=last_id THEN RAISE EXCEPTION 'Invalid final page'; END IF;
 IF jsonb_array_length(finance.read_my_gift_credits(recipient,NULL)->'credits') IS DISTINCT FROM 100 THEN
  RAISE EXCEPTION 'Recipient cannot recover selected gift'; END IF;
 IF jsonb_array_length(finance.read_my_gift_credits(outsider,NULL)->'credits') IS DISTINCT FROM 0 THEN
  RAISE EXCEPTION 'Unrelated customer saw gifts'; END IF;
 BEGIN
  PERFORM finance.read_my_gift_credits(gen_random_uuid(),NULL);
  RAISE EXCEPTION 'Unlinked subject accepted';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 IF EXISTS(SELECT FROM finance.gift_credits WHERE payer_person_id=938101 AND payer_debited) THEN
  RAISE EXCEPTION 'Pending gift debited payer'; END IF;
END;
$test$;
ROLLBACK;
