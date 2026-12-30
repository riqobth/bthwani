-- Disposable database only. No synthetic campaign is installed by migrations.
BEGIN;
SET session_replication_role=replica;
INSERT INTO identity.people(id) SELECT n FROM generate_series(927001,927012) n;
INSERT INTO identity.identity_links(provider_subject,person_id)
 SELECT ('00000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid,n FROM generate_series(927001,927012) n;
INSERT INTO operators.operators(id,person_id,state) VALUES(927012,927012,'active');
SET session_replication_role=origin;
DO $test$
DECLARE q jsonb; n integer; subject uuid:='00000000-0000-4000-8000-000000927001';
 op uuid:='00000000-0000-4000-8000-000000927012'; req uuid:=gen_random_uuid();
BEGIN
 IF has_function_privilege('scope_runtime','promotions.earn_loyalty_points(uuid,text,bigint,bigint,bigint,text,bigint)','EXECUTE')
  OR has_table_privilege('scope_runtime','promotions.synthetic_wheel_draws','INSERT')
 THEN RAISE EXCEPTION 'Synthetic authority is too broad'; END IF;
 IF promotions.synthetic_wheel_state(subject,false) IS NOT NULL THEN RAISE EXCEPTION 'Unseeded wheel available'; END IF;
 INSERT INTO promotions.synthetic_wheel_campaigns VALUES('local-prize-wheel-v1',3000,7000,9500,100,300);
 q:=promotions.synthetic_wheel_state(subject,false);
 IF q->>'remainingPoints'<>'3000' OR q->'result'<>'null'::jsonb THEN RAISE EXCEPTION 'Initial state %',q; END IF;
 BEGIN
  PERFORM promotions.synthetic_wheel_state(subject,true);
  RAISE EXCEPTION 'Unauthorized operator read';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN
  PERFORM promotions.set_synthetic_wheel_budget(subject,req,0,1);
  RAISE EXCEPTION 'Unauthorized budget change';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 q:=promotions.set_synthetic_wheel_budget(op,req,0,1);
 IF q->>'budgetPoints'<>'1' OR q->>'budgetRevision'<>'1' OR q->'odds'->2->>'points'<>'300'
 THEN RAISE EXCEPTION 'Reduced budget invalid %',q; END IF;
 q:=promotions.set_synthetic_wheel_budget(op,req,0,1);
 IF q->>'budgetRevision'<>'1' THEN RAISE EXCEPTION 'Replay changed revision'; END IF;
 BEGIN
  PERFORM promotions.set_synthetic_wheel_budget(op,req,0,2);
  RAISE EXCEPTION 'Changed replay accepted';
 EXCEPTION WHEN SQLSTATE 'BT013' THEN NULL; END;
 BEGIN
  PERFORM promotions.set_synthetic_wheel_budget(op,gen_random_uuid(),0,3000);
  RAISE EXCEPTION 'Stale revision accepted';
 EXCEPTION WHEN SQLSTATE 'BT013' THEN NULL; END;
 BEGIN
  PERFORM promotions.spin_synthetic_wheel(subject,0);
  RAISE EXCEPTION 'Reduced budget accepted a draw';
 EXCEPTION WHEN SQLSTATE 'BT012' THEN NULL; END;
 q:=promotions.set_synthetic_wheel_budget(op,gen_random_uuid(),1,3000);
 IF q->>'budgetRevision'<>'2' THEN RAISE EXCEPTION 'Restore failed %',q; END IF;
 q:=promotions.spin_synthetic_wheel(subject,0);
 IF q->>'prizeUnits'<>'0' OR (SELECT count(*) FROM promotions.loyalty_entries WHERE request_id IN
  (SELECT draw_id FROM promotions.synthetic_wheel_draws))<>0 THEN RAISE EXCEPTION 'Zero prize credited'; END IF;
 q:=promotions.spin_synthetic_wheel('00000000-0000-4000-8000-000000927002',7000);
 IF q->>'prizeUnits'<>'100' THEN RAISE EXCEPTION 'Middle award failed %',q; END IF;
 FOR n IN 927003..927011 LOOP
  q:=promotions.spin_synthetic_wheel(('00000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid,9999);
  IF q->>'prizeUnits'<>'300' THEN RAISE EXCEPTION 'Award failed %',q; END IF;
 END LOOP;
 q:=promotions.synthetic_wheel_state('00000000-0000-4000-8000-000000927012',true);
 IF q->>'remainingPoints'<>'200' OR q->>'awardedPoints'<>'2800' OR q->'result'<>'null'::jsonb THEN
  RAISE EXCEPTION 'Operator aggregate incorrect %',q; END IF;
 BEGIN
  PERFORM promotions.set_synthetic_wheel_budget(op,gen_random_uuid(),2,2799);
  RAISE EXCEPTION 'Committed awards reduced';
 EXCEPTION WHEN SQLSTATE 'BT013' THEN NULL; END;
 q:=promotions.set_synthetic_wheel_budget(op,gen_random_uuid(),2,2800);
 IF q->>'remainingPoints'<>'0' OR q->>'budgetRevision'<>'3' THEN RAISE EXCEPTION 'Final budget failed %',q; END IF;
 BEGIN
  DELETE FROM promotions.synthetic_wheel_budget_revisions;
  RAISE EXCEPTION 'Budget evidence deleted';
 EXCEPTION WHEN object_not_in_prerequisite_state THEN NULL; END;
 BEGIN
  PERFORM promotions.spin_synthetic_wheel('00000000-0000-4000-8000-000000927012',0);
  RAISE EXCEPTION 'Exhausted campaign accepted';
 EXCEPTION WHEN SQLSTATE 'BT012' THEN NULL; END;
 q:=promotions.spin_synthetic_wheel(subject,9999);
 IF q->>'prizeUnits'<>'0' OR q->>'remainingBudgetUnits'<>'3000' THEN RAISE EXCEPTION 'Replay changed %',q; END IF;
 IF (SELECT points_balance FROM promotions.loyalty_accounts WHERE person_id=927002 AND program_scope='synthetic_platform')<>100
  OR promotions.read_my_loyalty_accounts('00000000-0000-4000-8000-000000927002',NULL)->'accounts'<>'[]'::jsonb
 THEN RAISE EXCEPTION 'Synthetic points leaked or missing'; END IF;
 BEGIN
  PERFORM promotions.redeem_loyalty_points('00000000-0000-4000-8000-000000927002',gen_random_uuid(),
   'synthetic_platform',NULL,927002,1,'platform',NULL);
  RAISE EXCEPTION 'Synthetic points redeemable';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 BEGIN
  UPDATE promotions.synthetic_wheel_draws SET points=0 WHERE person_id=927002;
  RAISE EXCEPTION 'Draw changed';
 EXCEPTION WHEN object_not_in_prerequisite_state THEN NULL; END;
END $test$;
ROLLBACK;
