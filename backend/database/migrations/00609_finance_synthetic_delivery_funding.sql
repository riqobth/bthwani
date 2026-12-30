-- +goose Up
-- This budget exists only when the local synthetic market is seeded.
CREATE TABLE finance.synthetic_delivery_budgets (
 scope text PRIMARY KEY CHECK(scope='local-delivery-subscription-v1'),
 currency text NOT NULL CHECK(currency='YER')
);
CREATE TABLE finance.synthetic_delivery_budget_revisions (
 scope text NOT NULL REFERENCES finance.synthetic_delivery_budgets(scope),
 revision integer NOT NULL CHECK(revision BETWEEN 1 AND 2147483647),
 cap_minor bigint NOT NULL CHECK(cap_minor BETWEEN 1 AND 9007199254740991),
 request_id uuid UNIQUE CHECK(request_id<>'00000000-0000-0000-0000-000000000000'),
 actor_person_id bigint REFERENCES identity.people(id),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(scope,revision),
 CHECK((revision=1 AND request_id IS NULL AND actor_person_id IS NULL)
 OR (revision>1 AND request_id IS NOT NULL AND actor_person_id IS NOT NULL))
);
CREATE TABLE finance.synthetic_delivery_sponsorships (
 order_id bigint PRIMARY KEY REFERENCES commerce.orders(id),
 scope text NOT NULL,
 budget_revision integer NOT NULL,
 amount_minor bigint NOT NULL CHECK(amount_minor BETWEEN 1 AND 9007199254740991),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 FOREIGN KEY(scope,budget_revision) REFERENCES finance.synthetic_delivery_budget_revisions(scope,revision)
);
CREATE TABLE finance.synthetic_delivery_sponsorship_releases (
 order_id bigint PRIMARY KEY REFERENCES finance.synthetic_delivery_sponsorships(order_id),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

-- +goose StatementBegin
CREATE FUNCTION finance.keep_synthetic_delivery_funding() RETURNS trigger
 LANGUAGE plpgsql SET search_path TO 'pg_catalog' AS $$
BEGIN
 RAISE EXCEPTION 'Synthetic delivery funding evidence is immutable' USING ERRCODE='55000';
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.keep_synthetic_delivery_funding() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.lock_synthetic_delivery_budget(curr text) RETURNS boolean
 LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF current_setting('transaction_isolation')<>'read committed' THEN
  RAISE EXCEPTION 'Synthetic delivery funding requires read committed' USING ERRCODE='0A000';
 END IF;
 PERFORM 1 FROM finance.synthetic_delivery_budgets WHERE scope='local-delivery-subscription-v1' AND currency=curr FOR UPDATE;
 RETURN FOUND;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.lock_synthetic_delivery_budget(curr text) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.synthetic_delivery_budget_state(curr text) RETURNS jsonb
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT jsonb_build_object('currency',b.currency,'revision',r.revision,'capMinor',r.cap_minor,
 'reservedMinor',coalesce((SELECT sum(s.amount_minor) FROM finance.synthetic_delivery_sponsorships s
 WHERE s.scope=b.scope AND NOT EXISTS(SELECT FROM finance.synthetic_delivery_sponsorship_releases x WHERE x.order_id=s.order_id)),0))
 FROM finance.synthetic_delivery_budgets b
 JOIN LATERAL(SELECT v.* FROM finance.synthetic_delivery_budget_revisions v WHERE v.scope=b.scope
 ORDER BY v.revision DESC LIMIT 1) r ON true
 WHERE b.scope='local-delivery-subscription-v1' AND b.currency=curr;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.synthetic_delivery_budget_state(curr text) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.operator_synthetic_delivery_budget(subject uuid) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF finance.delivery_funding_operator(subject) IS NULL THEN RETURN '404'::jsonb; END IF;
 RETURN coalesce(finance.synthetic_delivery_budget_state('YER'),'null'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.operator_synthetic_delivery_budget(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.operator_synthetic_delivery_budget(subject uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.set_synthetic_delivery_budget(subject uuid,req uuid,expected integer,cap bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; state jsonb; old finance.synthetic_delivery_budget_revisions;
BEGIN
 actor:=finance.delivery_funding_operator(subject);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF req IS NULL OR req='00000000-0000-0000-0000-000000000000'::uuid OR expected IS NULL
 OR expected NOT BETWEEN 1 AND 2147483646 OR cap IS NULL OR cap NOT BETWEEN 1 AND 9007199254740991
 THEN RAISE EXCEPTION 'Invalid synthetic delivery budget' USING ERRCODE='22023'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('finance:synthetic-delivery-budget:'||req::text,0));
 IF NOT finance.lock_synthetic_delivery_budget('YER') THEN RETURN 'null'::jsonb; END IF;
 SELECT * INTO old FROM finance.synthetic_delivery_budget_revisions WHERE request_id=req;
 IF FOUND THEN
  IF (old.actor_person_id,old.revision,old.cap_minor) IS DISTINCT FROM (actor,expected+1,cap)
  THEN RAISE EXCEPTION 'Changed synthetic delivery budget request' USING ERRCODE='BT013'; END IF;
  RETURN finance.synthetic_delivery_budget_state('YER');
 END IF;
 state:=finance.synthetic_delivery_budget_state('YER');
 IF state IS NULL OR (state->>'revision')::integer<>expected OR (state->>'capMinor')::bigint=cap
 OR (state->>'reservedMinor')::numeric>cap THEN
  RAISE EXCEPTION 'Synthetic delivery budget conflict' USING ERRCODE='BT013'; END IF;
 INSERT INTO finance.synthetic_delivery_budget_revisions(scope,revision,cap_minor,request_id,actor_person_id)
 VALUES('local-delivery-subscription-v1',expected+1,cap,req,actor);
 RETURN finance.synthetic_delivery_budget_state('YER');
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.set_synthetic_delivery_budget(subject uuid,req uuid,expected integer,cap bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.set_synthetic_delivery_budget(subject uuid,req uuid,expected integer,cap bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.reserve_synthetic_delivery_funding(target_order bigint,curr text,rev integer,amount bigint) RETURNS void
 LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE state jsonb; existing finance.synthetic_delivery_sponsorships;
BEGIN
 IF amount IS NULL OR amount<1 OR amount>9007199254740991 OR NOT finance.lock_synthetic_delivery_budget(curr)
 THEN RAISE EXCEPTION 'Synthetic delivery funding unavailable' USING ERRCODE='BT015'; END IF;
 SELECT * INTO existing FROM finance.synthetic_delivery_sponsorships WHERE order_id=target_order;
 IF FOUND THEN
  IF (existing.budget_revision,existing.amount_minor) IS DISTINCT FROM (rev,amount)
   OR EXISTS(SELECT FROM finance.synthetic_delivery_sponsorship_releases WHERE order_id=target_order)
  THEN RAISE EXCEPTION 'Changed synthetic delivery funding' USING ERRCODE='BT015'; END IF;
  RETURN;
 END IF;
 state:=finance.synthetic_delivery_budget_state(curr);
 IF state IS NULL OR (state->>'revision')::integer IS DISTINCT FROM rev OR
 (state->>'reservedMinor')::numeric+amount>(state->>'capMinor')::numeric OR
 NOT EXISTS(SELECT FROM commerce.orders WHERE id=target_order AND currency=curr AND handover_method='delivery')
 THEN RAISE EXCEPTION 'Synthetic delivery funding unavailable' USING ERRCODE='BT015'; END IF;
 INSERT INTO finance.synthetic_delivery_sponsorships(order_id,scope,budget_revision,amount_minor)
 VALUES(target_order,'local-delivery-subscription-v1',rev,amount);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.reserve_synthetic_delivery_funding(target_order bigint,curr text,rev integer,amount bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.release_synthetic_delivery_funding(target_order bigint) RETURNS void
 LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF NOT EXISTS(SELECT FROM finance.synthetic_delivery_sponsorships WHERE order_id=target_order) THEN RETURN; END IF;
 IF NOT finance.lock_synthetic_delivery_budget('YER') THEN
  RAISE EXCEPTION 'Synthetic delivery funding unavailable' USING ERRCODE='BT015'; END IF;
 INSERT INTO finance.synthetic_delivery_sponsorship_releases(order_id) VALUES(target_order) ON CONFLICT DO NOTHING;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.release_synthetic_delivery_funding(target_order bigint) FROM PUBLIC;
