-- The checkout fixture supplies the Customer, another person and the Store.
BEGIN;
SET LOCAL session_replication_role=replica;
INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor)
OVERRIDING SYSTEM VALUE VALUES
 (980201,'00000000-0000-4000-8000-000000980201',902001,902002,'pending','USD',100),
 (980202,'00000000-0000-4000-8000-000000980202',902001,902002,'pending','USD',100),
 (980203,'00000000-0000-4000-8000-000000980203',902003,902002,'pending','USD',100);
SET LOCAL session_replication_role=origin;
DO $test$
DECLARE customer uuid:='00000000-0000-4000-8000-000000902001';
 other_id uuid:='00000000-0000-4000-8000-000000902003';
 first_key uuid:='00000000-0000-4000-8000-000000980210';
 reply_key uuid:='00000000-0000-4000-8000-000000980211';
 first_case jsonb; second_case jsonb; result jsonb; page jsonb; reply jsonb;
 first_id bigint; cursor_id bigint; entries bigint; postings bigint; n integer;
BEGIN
 SELECT count(*) INTO entries FROM finance.journal_entries;
 SELECT count(*) INTO postings FROM finance.postings;
 IF support.customer_cases(customer,NULL,980201)<>'{"items":[],"more":false}'::jsonb OR
  support.customer_cases(customer,NULL,980203)<>'404'::jsonb OR
  support.customer_cases(other_id,NULL,980201)<>'404'::jsonb OR
  support.customer_cases(customer,NULL,999999)<>'404'::jsonb OR
  support.customer_cases(customer,NULL,0)<>'400'::jsonb OR
  support.customer_cases('00000000-0000-4000-8000-000000000000',NULL,NULL)<>'404'::jsonb
 THEN RAISE EXCEPTION 'Order-scoped support authorization failed'; END IF;
 first_case:=support.create_case(customer,980201,first_key,'First problem','Initial details',NULL);
 first_id:=(first_case->>'id')::bigint;
 second_case:=support.create_case(customer,980201,'00000000-0000-4000-8000-000000980212',
  'Separate problem','Other details',NULL);
 IF (second_case->>'id')::bigint=first_id OR
  support.create_case(customer,980201,first_key,'First problem','Initial details',NULL)<>first_case OR
  support.create_case(customer,980201,first_key,'First problem','Changed details',NULL)<>'409'::jsonb
 THEN RAISE EXCEPTION 'Distinct case or replay failed'; END IF;
 FOR n IN 1..49 LOOP
  PERFORM support.create_case(customer,980201,('00000000-0000-4000-8000-'||lpad((980300+n)::text,12,'0'))::uuid,
   'Related '||n,'Details',NULL);
  PERFORM support.create_case(customer,980202,('00000000-0000-4000-8000-'||lpad((980400+n)::text,12,'0'))::uuid,
   'Other order '||n,'Details',NULL);
 END LOOP;
 PERFORM support.create_case(other_id,980203,'00000000-0000-4000-8000-000000980220','Private','Details',NULL);
 page:=support.customer_cases(customer,NULL,980201);
 IF jsonb_array_length(page->'items')<>50 OR page->>'more'<>'true' OR EXISTS(
  SELECT FROM jsonb_array_elements(page->'items') c WHERE (c->>'orderId')::bigint<>980201)
 THEN RAISE EXCEPTION 'Filter was not applied before pagination: %',page; END IF;
 cursor_id:=(page->'items'->49->>'latestMessageId')::bigint;
 result:=support.customer_cases(customer,cursor_id,980201);
 IF jsonb_array_length(result->'items')<>1 OR result->>'more'<>'false' OR
  (result->'items'->0->>'id')::bigint<>first_id
 THEN RAISE EXCEPTION 'Scoped cursor lost the older case: %',result; END IF;
 IF support.reply(other_id,false,first_id,reply_key,'Unauthorized')<>'404'::jsonb THEN
  RAISE EXCEPTION 'Foreign Customer replied'; END IF;
 reply:=support.reply(customer,false,first_id,reply_key,'Additional details');
 IF reply->>'body'<>'Additional details' OR support.reply(customer,false,first_id,reply_key,'Additional details')<>reply OR
  support.reply(customer,false,first_id,reply_key,'Changed details')<>'409'::jsonb
 THEN RAISE EXCEPTION 'Related reply replay failed'; END IF;
 page:=support.customer_cases(customer,NULL,980201);
 IF (page->'items'->0->>'id')::bigint<>first_id OR
  (support.read_case(customer,false,first_id,NULL)->'items'->0->>'id')::bigint<>(reply->>'id')::bigint
 THEN RAISE EXCEPTION 'Reply did not update order activity and readback'; END IF;
 IF (SELECT count(*) FROM finance.journal_entries)<>entries OR (SELECT count(*) FROM finance.postings)<>postings
 THEN RAISE EXCEPTION 'Support created a financial effect'; END IF;
END;
$test$;
ROLLBACK;
