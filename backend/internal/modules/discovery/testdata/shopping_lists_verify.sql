-- Uses the synthetic published offer and two Customers from checkout_saleable_verify.sql.
BEGIN;
DO $test$
DECLARE
 actor uuid := '00000000-0000-4000-8000-000000902001';
 other_actor uuid := '00000000-0000-4000-8000-000000902003';
 list_value jsonb := '[{"id":"00000000-0000-4000-8000-000000905001","name":"Test list","items":[{"storeId":902002,"itemId":902002,"quantity":2}]}]';
 result jsonb;
BEGIN
 IF discovery.shopping_lists(actor,NULL,NULL) IS DISTINCT FROM '{"revision":"0","lists":[]}'::jsonb THEN
  RAISE EXCEPTION 'Initial lists are not empty'; END IF;
 result:=discovery.shopping_lists(actor,0,list_value);
 IF result->>'revision' IS DISTINCT FROM '1' OR result->'lists' IS DISTINCT FROM list_value THEN
  RAISE EXCEPTION 'Lists were not saved: %',result; END IF;
 IF discovery.shopping_lists(actor,0,list_value) IS DISTINCT FROM result THEN
  RAISE EXCEPTION 'Identical retry did not return the saved result'; END IF;
 IF discovery.shopping_lists(actor,0,'[]'::jsonb) IS DISTINCT FROM '409'::jsonb THEN
  RAISE EXCEPTION 'Stale edit replaced a list'; END IF;
 IF discovery.shopping_lists(other_actor,NULL,NULL) IS DISTINCT FROM '{"revision":"0","lists":[]}'::jsonb THEN
  RAISE EXCEPTION 'Another Customer can see the lists'; END IF;
 IF discovery.shopping_lists(actor,1,'[{"id":"00000000-0000-4000-8000-000000905001","name":"Test","items":[{"storeId":902002,"itemId":902002,"quantity":0}]}]') <> '400'::jsonb OR
  discovery.shopping_lists(actor,1,'[{"id":"00000000-0000-4000-8000-000000905001","name":"Test","items":[{"storeId":902002,"itemId":999999,"quantity":1}]}]') <> '400'::jsonb OR
  discovery.shopping_lists(actor,1,'[{"id":"00000000-0000-4000-8000-000000905001","name":"Test","items":[{"storeId":902002,"itemId":902002,"quantity":1,"price":1}]}]') <> '400'::jsonb THEN
  RAISE EXCEPTION 'Invalid list data was accepted'; END IF;
 IF discovery.shopping_lists(actor,NULL,NULL) IS DISTINCT FROM result THEN
  RAISE EXCEPTION 'Rejected edits changed the saved lists'; END IF;
END;
$test$;
SET LOCAL session_replication_role=replica;
UPDATE catalog.store_items SET available=false WHERE id=902002;
SET LOCAL session_replication_role=origin;
DO $test$
DECLARE actor uuid := '00000000-0000-4000-8000-000000902001'; old jsonb;
BEGIN
 old:=discovery.shopping_lists(actor,NULL,NULL)->'lists';
 IF discovery.shopping_lists(actor,1,old)->>'revision' IS DISTINCT FROM '2' THEN
  RAISE EXCEPTION 'Withdrawn offer could not be retained'; END IF;
 IF discovery.shopping_lists(actor,2,'[]')->>'revision' IS DISTINCT FROM '3' THEN
  RAISE EXCEPTION 'List could not be removed'; END IF;
 IF discovery.shopping_lists(actor,3,old) IS DISTINCT FROM '400'::jsonb THEN
  RAISE EXCEPTION 'Withdrawn offer was newly added'; END IF;
END;
$test$;
ROLLBACK;
