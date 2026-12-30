-- +goose Up
-- Synthetic points have their own account scope and never enter ordinary redemption.
ALTER TABLE promotions.loyalty_accounts
 DROP CONSTRAINT loyalty_accounts_scope_check,
 DROP CONSTRAINT loyalty_accounts_store_scope_check,
 ADD CONSTRAINT loyalty_accounts_scope_check CHECK (program_scope IN ('platform','store','synthetic_platform')),
 ADD CONSTRAINT loyalty_accounts_store_scope_check CHECK (
  (program_scope IN ('platform','synthetic_platform') AND store_id IS NULL)
  OR (program_scope='store' AND store_id IS NOT NULL AND store_id>0));

CREATE TABLE promotions.synthetic_wheel_campaigns (
 key text PRIMARY KEY,
 budget_points integer NOT NULL CHECK (budget_points BETWEEN 1 AND 1000000),
 first_threshold integer NOT NULL CHECK (first_threshold BETWEEN 1 AND 9998),
 second_threshold integer NOT NULL CHECK (second_threshold BETWEEN 2 AND 9999),
 middle_points integer NOT NULL CHECK (middle_points>0),
 maximum_points integer NOT NULL CHECK (maximum_points>=middle_points),
 CHECK (second_threshold>first_threshold)
);
CREATE TABLE promotions.synthetic_wheel_draws (
 campaign_key text NOT NULL REFERENCES promotions.synthetic_wheel_campaigns(key),
 person_id bigint NOT NULL REFERENCES identity.people(id),
 draw_id uuid NOT NULL UNIQUE,
 points integer NOT NULL CHECK (points>=0),
 remaining_points integer NOT NULL CHECK (remaining_points>=0),
 entry_id bigint UNIQUE REFERENCES promotions.loyalty_entries(id),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY (campaign_key,person_id),
 CHECK ((points=0 AND entry_id IS NULL) OR (points>0 AND entry_id IS NOT NULL))
);
-- +goose StatementBegin
CREATE FUNCTION promotions.keep_synthetic_wheel_evidence() RETURNS trigger
 LANGUAGE plpgsql SET search_path TO 'pg_catalog' AS $$
BEGIN
 RAISE EXCEPTION 'Synthetic wheel evidence is immutable' USING ERRCODE='55000';
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.keep_synthetic_wheel_evidence() FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION promotions.earn_loyalty_points(req_id uuid, p_scope text, p_store_id bigint, p_person_id bigint, p_points bigint, p_funding_party text, p_order_id bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    a promotions.loyalty_accounts;
    e promotions.loyalty_entries;
BEGIN
    IF req_id IS NULL OR req_id = '00000000-0000-0000-0000-000000000000'::uuid
       OR p_scope IS NULL OR p_scope NOT IN ('platform', 'store', 'synthetic_platform')
       OR (p_scope IN ('platform','synthetic_platform') AND p_store_id IS NOT NULL)
       OR (p_scope = 'store' AND (p_store_id IS NULL OR p_store_id <= 0))
       OR (p_scope='synthetic_platform' AND (p_funding_party IS DISTINCT FROM 'platform' OR p_order_id IS NOT NULL))
       OR p_person_id IS NULL OR p_person_id <= 0
       OR p_points IS NULL OR p_points <= 0
       OR p_funding_party NOT IN ('platform', 'store', 'shared')
       OR (p_order_id IS NOT NULL AND p_order_id <= 0) THEN
        RAISE EXCEPTION 'invalid loyalty earn request' USING ERRCODE = '22023';
    END IF;

    SELECT * INTO e FROM promotions.loyalty_entries WHERE request_id = req_id;
    IF FOUND THEN
        SELECT * INTO a FROM promotions.loyalty_accounts WHERE id = e.account_id;
        IF e.entry_kind <> 'earn'
           OR e.points_delta <> p_points
           OR e.funding_party <> p_funding_party
           OR e.order_id IS DISTINCT FROM p_order_id
           OR a.program_scope <> p_scope
           OR a.store_id IS DISTINCT FROM p_store_id
           OR a.person_id <> p_person_id THEN
            RAISE EXCEPTION 'loyalty request_id conflict' USING ERRCODE = '40001';
        END IF;
        RETURN jsonb_build_object(
            'account', promotions.loyalty_account_json(a),
            'entry', promotions.loyalty_entry_json(e),
            'replayed', true
        );
    END IF;

    INSERT INTO promotions.loyalty_accounts (program_scope, store_id, person_id)
    VALUES (p_scope, p_store_id, p_person_id)
    ON CONFLICT (program_scope, (COALESCE(store_id, (0)::bigint)), person_id) DO NOTHING;

    SELECT * INTO a
    FROM promotions.loyalty_accounts
    WHERE program_scope = p_scope
      AND COALESCE(store_id, 0) = COALESCE(p_store_id, 0)
      AND person_id = p_person_id
    FOR UPDATE;

    INSERT INTO promotions.loyalty_entries (request_id, account_id, entry_kind, points_delta, funding_party, order_id)
    VALUES (req_id, a.id, 'earn', p_points, p_funding_party, p_order_id)
    RETURNING * INTO e;

    UPDATE promotions.loyalty_accounts
    SET points_balance = points_balance + p_points,
        revision = revision + 1,
        updated_at = clock_timestamp()
    WHERE id = a.id
    RETURNING * INTO a;

    RETURN jsonb_build_object(
        'account', promotions.loyalty_account_json(a),
        'entry', promotions.loyalty_entry_json(e),
        'replayed', false
    );
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.earn_loyalty_points(req_id uuid, p_scope text, p_store_id bigint, p_person_id bigint, p_points bigint, p_funding_party text, p_order_id bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION promotions.read_my_loyalty_accounts(subject uuid, before_account bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; result jsonb;
BEGIN
 actor:=promotions.require_loyalty_person(subject,NULL);
 IF before_account IS NOT NULL AND before_account NOT BETWEEN 1 AND 9007199254740991 THEN
  RAISE EXCEPTION 'invalid account cursor' USING ERRCODE='22023';
 END IF;
 WITH page AS (
  SELECT a AS account,a.id,row_number() OVER(ORDER BY a.id DESC) AS position
  FROM promotions.loyalty_accounts a
  WHERE a.person_id=actor AND a.program_scope IN ('platform','store') AND (before_account IS NULL OR a.id<before_account)
  ORDER BY a.id DESC LIMIT 101
 )
 SELECT jsonb_build_object(
  'accounts',coalesce(jsonb_agg(promotions.loyalty_account_json(account) ORDER BY id DESC)
    FILTER(WHERE position<=100),'[]'::jsonb),
  'nextBeforeId',CASE WHEN count(*)>100 THEN max(id) FILTER(WHERE position=100) ELSE NULL END
 ) INTO result FROM page;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.read_my_loyalty_accounts(subject uuid, before_account bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.read_my_loyalty_accounts(subject uuid, before_account bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION promotions.synthetic_wheel_state(subject uuid, operator_view boolean) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; c promotions.synthetic_wheel_campaigns; d promotions.synthetic_wheel_draws;
 spent bigint; result jsonb;
BEGIN
 IF operator_view IS TRUE THEN
  PERFORM promotions.loyalty_program_actor(subject,'platform',NULL);
 ELSE
  actor:=promotions.require_loyalty_person(subject,NULL);
 END IF;
 SELECT * INTO c FROM promotions.synthetic_wheel_campaigns WHERE key='local-prize-wheel-v1' FOR SHARE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 SELECT coalesce(sum(points),0) INTO spent FROM promotions.synthetic_wheel_draws WHERE campaign_key=c.key;
 IF actor IS NOT NULL THEN
  SELECT * INTO d FROM promotions.synthetic_wheel_draws WHERE campaign_key=c.key AND person_id=actor;
  IF FOUND THEN
   result:=jsonb_build_object('prizeUnits',d.points,'remainingBudgetUnits',d.remaining_points,
    'syntheticOnly',true,'commercialActivationPending',true);
  END IF;
 END IF;
 RETURN jsonb_build_object('budgetPoints',c.budget_points,'awardedPoints',spent,
  'remainingPoints',c.budget_points-spent,'result',result,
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
CREATE FUNCTION promotions.spin_synthetic_wheel(subject uuid, roll integer) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; c promotions.synthetic_wheel_campaigns; d promotions.synthetic_wheel_draws;
 spent bigint; prize integer; balance bigint; draw uuid; credited jsonb; entry bigint;
BEGIN
 IF roll IS NULL OR roll NOT BETWEEN 0 AND 9999 THEN
  RAISE EXCEPTION 'Invalid server draw' USING ERRCODE='22023';
 END IF;
 actor:=promotions.require_loyalty_person(subject,NULL);
 SELECT * INTO c FROM promotions.synthetic_wheel_campaigns WHERE key='local-prize-wheel-v1' FOR UPDATE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 SELECT * INTO d FROM promotions.synthetic_wheel_draws WHERE campaign_key=c.key AND person_id=actor;
 IF FOUND THEN
  RETURN jsonb_build_object('prizeUnits',d.points,'remainingBudgetUnits',d.remaining_points,
   'syntheticOnly',true,'commercialActivationPending',true);
 END IF;
 SELECT coalesce(sum(points),0) INTO spent FROM promotions.synthetic_wheel_draws WHERE campaign_key=c.key;
 IF c.budget_points-spent<c.maximum_points THEN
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
 VALUES(c.key,actor,draw,prize,c.budget_points-spent-prize,entry);
 RETURN jsonb_build_object('prizeUnits',prize,'remainingBudgetUnits',c.budget_points-spent-prize,
  'syntheticOnly',true,'commercialActivationPending',true);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.spin_synthetic_wheel(subject uuid, roll integer) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.spin_synthetic_wheel(subject uuid, roll integer) TO scope_runtime;
