BEGIN;
SET LOCAL ROLE scope_runtime;
DO $test$
DECLARE
 customer uuid:='00000000-0000-4000-8000-000000918001';
 other_person uuid:='00000000-0000-4000-8000-000000918003';
 key uuid:='00000000-0000-4000-8000-000000918020';
 result jsonb; replay jsonb;
BEGIN
 IF finance.captain_tip_context(other_person,'delivery',918010)<>'404'::jsonb OR
    finance.give_captain_tip(other_person,'ride',918011,key,100,'YER')<>'404'::jsonb THEN
  RAISE EXCEPTION 'Unrelated customer accessed tip'; END IF;
 IF finance.give_captain_tip(customer,'ride',918011,key,1001,'YER')<>'409'::jsonb OR
    finance.give_captain_tip(customer,'ride',918011,key,100,'USD')<>'409'::jsonb OR
    finance.give_captain_tip(customer,'ride',918011,key,0,'YER')<>'400'::jsonb THEN
  RAISE EXCEPTION 'Invalid tip accepted'; END IF;
 result:=finance.give_captain_tip(customer,'delivery',918010,key,200,'YER');
 IF (result#>>'{tip,amountMinor}')::bigint<>200 THEN RAISE EXCEPTION 'Delivery tip failed: %',result; END IF;
 replay:=finance.give_captain_tip(customer,'delivery',918010,key,200,'YER');
 IF result IS DISTINCT FROM replay OR
    finance.give_captain_tip(customer,'delivery',918010,key,201,'YER')<>'409'::jsonb OR
    finance.give_captain_tip(customer,'ride',918011,key,200,'YER')<>'409'::jsonb OR
    finance.give_captain_tip(customer,'delivery',918010,'00000000-0000-4000-8000-000000918021',200,'YER')<>'409'::jsonb
 THEN RAISE EXCEPTION 'Tip replay or conflict failed'; END IF;
 result:=finance.give_captain_tip(customer,'ride',918011,'00000000-0000-4000-8000-000000918022',300,'YER');
 IF (result#>>'{tip,amountMinor}')::bigint<>300 OR
    finance.captain_tip_context(customer,'ride',918011) IS DISTINCT FROM result THEN
  RAISE EXCEPTION 'Ride tip readback failed: %',result; END IF;
 IF jsonb_array_length(finance.list_captain_earnings('00000000-0000-4000-8000-000000918002')->'tips')<>2 OR
    finance.list_captain_earnings(other_person) IS NOT NULL THEN
  RAISE EXCEPTION 'Captain tip readback was not scoped'; END IF;
END;
$test$;
RESET ROLE;
DO $$ BEGIN
 IF (SELECT balance_minor FROM finance.accounts WHERE owner_type='customer' AND owner_id=918001 AND account_kind='available' AND currency='YER')<>500 OR
    (SELECT balance_minor FROM finance.accounts WHERE owner_type='captain' AND owner_id=918002 AND account_kind='earned' AND currency='YER')<>500 OR
    (SELECT count(*) FROM finance.captain_tips WHERE customer_id=918001)<>2 OR
    EXISTS(SELECT FROM finance.postings p JOIN finance.captain_tips t ON t.entry_id=p.entry_id
      GROUP BY p.entry_id HAVING sum(p.amount_minor)<>0 OR count(*)<>2)
 THEN RAISE EXCEPTION 'Tip ledger does not balance'; END IF;
END $$;
ROLLBACK;
