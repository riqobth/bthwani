-- +goose Up
CREATE TABLE promotions.synthetic_wheel_budget_revisions (
 campaign_key text NOT NULL REFERENCES promotions.synthetic_wheel_campaigns(key),
 revision integer NOT NULL CHECK (revision BETWEEN 1 AND 2147483647),
 request_id uuid NOT NULL UNIQUE CHECK (request_id<>'00000000-0000-0000-0000-000000000000'),
 actor_person_id bigint NOT NULL REFERENCES identity.people(id),
 budget_points integer NOT NULL CHECK (budget_points BETWEEN 1 AND 1000000),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(campaign_key,revision)
);
-- +goose StatementBegin
CREATE FUNCTION promotions.synthetic_wheel_budget(target_key text) RETURNS TABLE(budget_points integer,revision integer)
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT coalesce(r.budget_points,c.budget_points),coalesce(r.revision,0)
 FROM promotions.synthetic_wheel_campaigns c
 LEFT JOIN LATERAL (SELECT b.budget_points,b.revision FROM promotions.synthetic_wheel_budget_revisions b
  WHERE b.campaign_key=c.key ORDER BY b.revision DESC LIMIT 1) r ON true
 WHERE c.key=target_key;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.synthetic_wheel_budget(target_key text) FROM PUBLIC;
-- +goose StatementBegin
CREATE FUNCTION promotions.fence_synthetic_wheel() RETURNS boolean
 LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF current_setting('transaction_isolation')<>'read committed' THEN
  RAISE EXCEPTION 'Synthetic wheel writes require read committed' USING ERRCODE='0A000'; END IF;
 PERFORM 1 FROM promotions.synthetic_wheel_campaigns WHERE key='local-prize-wheel-v1' FOR UPDATE;
 RETURN FOUND;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.fence_synthetic_wheel() FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION promotions.synthetic_wheel_state(subject uuid, operator_view boolean) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; c promotions.synthetic_wheel_campaigns; d promotions.synthetic_wheel_draws;
 spent bigint; budget integer; rev integer; result jsonb;
BEGIN
 IF operator_view IS TRUE THEN
  PERFORM promotions.loyalty_program_actor(subject,'platform',NULL);
 ELSE
  actor:=promotions.require_loyalty_person(subject,NULL);
 END IF;
 SELECT * INTO c FROM promotions.synthetic_wheel_campaigns WHERE key='local-prize-wheel-v1' FOR SHARE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 SELECT budget_points,revision INTO budget,rev FROM promotions.synthetic_wheel_budget(c.key);
 SELECT coalesce(sum(points),0) INTO spent FROM promotions.synthetic_wheel_draws WHERE campaign_key=c.key;
 IF actor IS NOT NULL THEN
  SELECT * INTO d FROM promotions.synthetic_wheel_draws WHERE campaign_key=c.key AND person_id=actor;
  IF FOUND THEN
   result:=jsonb_build_object('prizeUnits',d.points,'remainingBudgetUnits',d.remaining_points,
    'syntheticOnly',true,'commercialActivationPending',true);
  END IF;
 END IF;
 RETURN jsonb_build_object('budgetPoints',budget,'budgetRevision',rev,'awardedPoints',spent,
  'remainingPoints',budget-spent,'result',result,
  'odds',jsonb_build_array(
   jsonb_build_object('points',0,'chancesBps',c.first_threshold),
   jsonb_build_object('points',c.middle_points,'chancesBps',c.second_threshold-c.first_threshold),
   jsonb_build_object('points',c.maximum_points,'chancesBps',10000-c.second_threshold)));
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.synthetic_wheel_state(subject uuid, operator_view boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.synthetic_wheel_state(subject uuid, operator_view boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION promotions.spin_synthetic_wheel(subject uuid, roll integer) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; c promotions.synthetic_wheel_campaigns; d promotions.synthetic_wheel_draws;
 spent bigint; budget integer; rev integer; prize integer; balance bigint; draw uuid; credited jsonb; entry bigint;
BEGIN
 IF roll IS NULL OR roll NOT BETWEEN 0 AND 9999 THEN
  RAISE EXCEPTION 'Invalid server draw' USING ERRCODE='22023';
 END IF;
 actor:=promotions.require_loyalty_person(subject,NULL);
 IF NOT promotions.fence_synthetic_wheel() THEN RETURN NULL; END IF;
 SELECT * INTO c FROM promotions.synthetic_wheel_campaigns WHERE key='local-prize-wheel-v1';
 IF NOT FOUND THEN RETURN NULL; END IF;
 SELECT budget_points,revision INTO budget,rev FROM promotions.synthetic_wheel_budget(c.key);
 SELECT * INTO d FROM promotions.synthetic_wheel_draws WHERE campaign_key=c.key AND person_id=actor;
 IF FOUND THEN
  RETURN jsonb_build_object('prizeUnits',d.points,'remainingBudgetUnits',d.remaining_points,
   'syntheticOnly',true,'commercialActivationPending',true);
 END IF;
 SELECT coalesce(sum(points),0) INTO spent FROM promotions.synthetic_wheel_draws WHERE campaign_key=c.key;
 IF budget-spent<c.maximum_points THEN
  RAISE EXCEPTION 'Synthetic wheel capacity unavailable' USING ERRCODE='BT012';
 END IF;
 prize:=CASE WHEN roll<c.first_threshold THEN 0 WHEN roll<c.second_threshold THEN c.middle_points ELSE c.maximum_points END;
 draw:=gen_random_uuid();
 IF prize>0 THEN
  PERFORM pg_advisory_xact_lock(hashtextextended('promotions:loyalty-account:synthetic_platform:0:'||actor::text,0));
  SELECT points_balance INTO balance FROM promotions.loyalty_accounts
   WHERE program_scope='synthetic_platform' AND store_id IS NULL AND person_id=actor FOR UPDATE;
  IF coalesce(balance,0)::numeric+prize>9007199254740991 THEN
   RAISE EXCEPTION 'Synthetic points limit exceeded' USING ERRCODE='BT012';
  END IF;
  credited:=promotions.earn_loyalty_points(draw,'synthetic_platform',NULL,actor,prize,'platform',NULL);
  entry:=(credited->'entry'->>'id')::bigint;
 END IF;
 INSERT INTO promotions.synthetic_wheel_draws(campaign_key,person_id,draw_id,points,remaining_points,entry_id)
 VALUES(c.key,actor,draw,prize,budget-spent-prize,entry);
 RETURN jsonb_build_object('prizeUnits',prize,'remainingBudgetUnits',budget-spent-prize,
  'syntheticOnly',true,'commercialActivationPending',true);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.spin_synthetic_wheel(subject uuid, roll integer) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.spin_synthetic_wheel(subject uuid, roll integer) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION promotions.set_synthetic_wheel_budget(subject uuid,request_key uuid,expected integer,cap integer) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; previous promotions.synthetic_wheel_budget_revisions;
 budget integer; rev integer; spent bigint;
BEGIN
 actor:=promotions.loyalty_program_actor(subject,'platform',NULL);
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'
  OR expected IS NULL OR expected NOT BETWEEN 0 AND 2147483646 OR cap IS NULL OR cap NOT BETWEEN 1 AND 1000000
 THEN RAISE EXCEPTION 'Invalid synthetic budget' USING ERRCODE='22023'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('promotions:synthetic-wheel-budget:'||request_key::text,0));
 IF NOT promotions.fence_synthetic_wheel() THEN RETURN NULL; END IF;
 SELECT * INTO previous FROM promotions.synthetic_wheel_budget_revisions WHERE request_id=request_key;
 IF FOUND THEN
  IF previous.actor_person_id<>actor OR previous.revision<>expected+1 OR previous.budget_points<>cap
  THEN RAISE EXCEPTION 'Changed budget request' USING ERRCODE='BT013'; END IF;
  RETURN promotions.synthetic_wheel_state(subject,true);
 END IF;
 SELECT budget_points,revision INTO budget,rev FROM promotions.synthetic_wheel_budget('local-prize-wheel-v1');
 SELECT coalesce(sum(points),0) INTO spent FROM promotions.synthetic_wheel_draws WHERE campaign_key='local-prize-wheel-v1';
 IF rev<>expected OR cap<spent OR cap=budget THEN
  RAISE EXCEPTION 'Synthetic budget conflict' USING ERRCODE='BT013'; END IF;
 INSERT INTO promotions.synthetic_wheel_budget_revisions(campaign_key,revision,request_id,actor_person_id,budget_points)
 VALUES('local-prize-wheel-v1',rev+1,request_key,actor,cap);
 RETURN promotions.synthetic_wheel_state(subject,true);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.set_synthetic_wheel_budget(subject uuid,request_key uuid,expected integer,cap integer) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.set_synthetic_wheel_budget(subject uuid,request_key uuid,expected integer,cap integer) TO scope_runtime;
