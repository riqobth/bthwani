-- +goose Up
CREATE TABLE promotions.synthetic_delivery_plan_versions (
 plan_key text NOT NULL CHECK (plan_key ~ '^[a-z][a-z0-9-]{0,31}$'),
 revision integer NOT NULL CHECK (revision BETWEEN 1 AND 2147483647),
 label text NOT NULL CHECK (char_length(label) BETWEEN 2 AND 120),
 price integer NOT NULL CHECK (price BETWEEN 0 AND 1000000),
 deliveries integer NOT NULL CHECK (deliveries BETWEEN 1 AND 1000),
 days integer NOT NULL CHECK (days BETWEEN 1 AND 365),
 minimum integer NOT NULL CHECK (minimum BETWEEN 0 AND 1000000),
 fee integer NOT NULL CHECK (fee BETWEEN 0 AND 1000000),
 cost integer NOT NULL CHECK (cost BETWEEN 0 AND 1000000),
 published boolean NOT NULL,
 actor_person_id bigint REFERENCES identity.people(id),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(plan_key,revision)
);
CREATE TABLE promotions.synthetic_delivery_plan_stores (
 plan_key text NOT NULL, revision integer NOT NULL,
 store_id bigint NOT NULL REFERENCES merchants.stores(id),
 PRIMARY KEY(plan_key,revision,store_id),
 FOREIGN KEY(plan_key,revision) REFERENCES promotions.synthetic_delivery_plan_versions(plan_key,revision)
);
CREATE TABLE promotions.synthetic_delivery_subscriptions (
 id uuid PRIMARY KEY CHECK(id<>'00000000-0000-0000-0000-000000000000'),
 person_id bigint NOT NULL REFERENCES identity.people(id),
 plan_key text NOT NULL, plan_revision integer NOT NULL,
 started_at timestamptz NOT NULL, ends_at timestamptz NOT NULL CHECK(ends_at>started_at),
 FOREIGN KEY(plan_key,plan_revision) REFERENCES promotions.synthetic_delivery_plan_versions(plan_key,revision)
);
CREATE INDEX synthetic_delivery_subscription_person ON promotions.synthetic_delivery_subscriptions(person_id,ends_at DESC);
CREATE TABLE promotions.synthetic_delivery_cancellations (
 subscription_id uuid PRIMARY KEY REFERENCES promotions.synthetic_delivery_subscriptions(id),
 cancelled_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE TABLE promotions.synthetic_delivery_commands (
 request_id uuid PRIMARY KEY CHECK(request_id<>'00000000-0000-0000-0000-000000000000'),
 actor_person_id bigint NOT NULL REFERENCES identity.people(id),
 kind text NOT NULL CHECK(kind IN ('plan','subscribe','cancel')),
 payload jsonb NOT NULL CHECK(jsonb_typeof(payload)='object'),
 receipt jsonb NOT NULL CHECK(jsonb_typeof(receipt)='object'),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
-- +goose StatementBegin
CREATE FUNCTION promotions.keep_synthetic_delivery_evidence() RETURNS trigger
 LANGUAGE plpgsql SET search_path TO 'pg_catalog' AS $$
BEGIN RAISE EXCEPTION 'Synthetic delivery evidence is immutable' USING ERRCODE='55000'; END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.keep_synthetic_delivery_evidence() FROM PUBLIC;
-- +goose StatementBegin
CREATE FUNCTION promotions.synthetic_delivery_plan(k text, rev integer, operator_view boolean) RETURNS jsonb
 LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $$
 SELECT jsonb_build_object('id',p.plan_key,'name',p.label,'price',p.price,'deliveries',p.deliveries,
 'days',p.days,'minimum',p.minimum,'published',p.published,'revision',p.revision,
 'storeIds',coalesce((SELECT jsonb_agg(s.store_id::text ORDER BY s.store_id)
 FROM promotions.synthetic_delivery_plan_stores s WHERE s.plan_key=p.plan_key AND s.revision=p.revision),'[]'::jsonb))
 || CASE WHEN operator_view THEN jsonb_build_object('fee',p.fee,'cost',p.cost) ELSE '{}'::jsonb END
 FROM promotions.synthetic_delivery_plan_versions p WHERE p.plan_key=k
 AND p.revision=coalesce(rev,(SELECT max(x.revision) FROM promotions.synthetic_delivery_plan_versions x WHERE x.plan_key=k));
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.synthetic_delivery_plan(k text, rev integer, operator_view boolean) FROM PUBLIC;
-- +goose StatementBegin
CREATE FUNCTION promotions.synthetic_delivery_receipt(sub uuid) RETURNS jsonb
 LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $$
 SELECT jsonb_build_object('id',s.id,'plan',promotions.synthetic_delivery_plan(s.plan_key,s.plan_revision,false),
 'started',s.started_at,'ends',s.ends_at,'cancelled',c.subscription_id IS NOT NULL)
 FROM promotions.synthetic_delivery_subscriptions s LEFT JOIN promotions.synthetic_delivery_cancellations c
 ON c.subscription_id=s.id WHERE s.id=sub;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.synthetic_delivery_receipt(sub uuid) FROM PUBLIC;
-- +goose StatementBegin
CREATE FUNCTION promotions.read_synthetic_delivery_plans(subject uuid, operator_view boolean) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE result jsonb;
BEGIN
 IF operator_view THEN PERFORM promotions.loyalty_program_actor(subject,'platform',NULL);
 ELSE PERFORM promotions.require_loyalty_person(subject,NULL); END IF;
 SELECT coalesce(jsonb_agg(promotions.synthetic_delivery_plan(p.plan_key,p.revision,operator_view) ORDER BY p.plan_key),'[]'::jsonb)
 INTO result FROM promotions.synthetic_delivery_plan_versions p
 WHERE p.revision=(SELECT max(x.revision) FROM promotions.synthetic_delivery_plan_versions x WHERE x.plan_key=p.plan_key)
 AND (operator_view OR p.published);
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.read_synthetic_delivery_plans(subject uuid, operator_view boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.read_synthetic_delivery_plans(subject uuid, operator_view boolean) TO scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION promotions.read_synthetic_delivery_subscription(subject uuid) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; sub uuid;
BEGIN
 actor:=promotions.require_loyalty_person(subject,NULL);
 SELECT id INTO sub FROM promotions.synthetic_delivery_subscriptions WHERE person_id=actor
 AND ends_at>clock_timestamp() ORDER BY started_at DESC LIMIT 1;
 RETURN promotions.synthetic_delivery_receipt(sub);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.read_synthetic_delivery_subscription(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.read_synthetic_delivery_subscription(subject uuid) TO scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION promotions.write_synthetic_delivery(subject uuid,req uuid,kind text,payload jsonb) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; old promotions.synthetic_delivery_commands; p promotions.synthetic_delivery_plan_versions;
 result jsonb; key text; rev integer; sub uuid; now_at timestamptz; ids bigint[]; n integer;
BEGIN
 IF current_setting('transaction_isolation')<>'read committed' THEN
  RAISE EXCEPTION 'Synthetic delivery writes require read committed' USING ERRCODE='0A000'; END IF;
 IF kind='plan' THEN actor:=promotions.loyalty_program_actor(subject,'platform',NULL);
 ELSE actor:=promotions.require_loyalty_person(subject,NULL); END IF;
 IF req IS NULL OR req='00000000-0000-0000-0000-000000000000' OR kind IS NULL OR kind NOT IN ('plan','subscribe','cancel')
 OR jsonb_typeof(payload) IS DISTINCT FROM 'object' THEN
  RAISE EXCEPTION 'Invalid synthetic delivery request' USING ERRCODE='22023'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('promotions:synthetic-delivery-request:'||req::text,0));
 SELECT * INTO old FROM promotions.synthetic_delivery_commands WHERE request_id=req;
 IF FOUND THEN
  IF old.actor_person_id<>actor OR old.kind<>kind OR old.payload<>payload THEN
   RAISE EXCEPTION 'Changed synthetic delivery request' USING ERRCODE='BT014'; END IF;
  RETURN old.receipt;
 END IF;
 IF kind='plan' THEN
  IF NOT payload ?& ARRAY['planId','revision','price','deliveries','days','minimum','fee','cost','storeIds','published']
   OR (SELECT count(*) FROM jsonb_object_keys(payload))<>10
   OR jsonb_typeof(payload->'storeIds') IS DISTINCT FROM 'array'
  THEN RAISE EXCEPTION 'Invalid synthetic plan' USING ERRCODE='22023'; END IF;
  key:=payload->>'planId'; rev:=(payload->>'revision')::integer;
  IF key IS NULL OR key !~ '^[a-z][a-z0-9-]{0,31}$' OR rev IS NULL OR rev NOT BETWEEN 1 AND 2147483646
  THEN RAISE EXCEPTION 'Invalid synthetic plan revision' USING ERRCODE='22023'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('promotions:synthetic-delivery-plan:'||key,0));
  SELECT * INTO p FROM promotions.synthetic_delivery_plan_versions WHERE plan_key=key ORDER BY revision DESC LIMIT 1;
  IF NOT FOUND OR p.revision<>rev THEN RAISE EXCEPTION 'Synthetic plan changed' USING ERRCODE='BT014'; END IF;
  IF jsonb_array_length(payload->'storeIds') NOT BETWEEN 1 AND 30 OR EXISTS(
   SELECT FROM jsonb_array_elements(payload->'storeIds') x WHERE jsonb_typeof(x)<>'string' OR (x#>>'{}') !~ '^[1-9][0-9]{0,15}$')
  THEN RAISE EXCEPTION 'Invalid synthetic stores' USING ERRCODE='22023'; END IF;
  SELECT array_agg((x#>>'{}')::bigint ORDER BY (x#>>'{}')::bigint),count(DISTINCT x)::integer
   INTO ids,n FROM jsonb_array_elements(payload->'storeIds') x;
  IF n<>cardinality(ids) OR EXISTS(SELECT FROM unnest(ids) x LEFT JOIN merchants.store_drafts s ON s.store_id=x AND s.stage='published' AND s.marketplace_consent IS TRUE WHERE s.store_id IS NULL)
  THEN RAISE EXCEPTION 'Unknown synthetic stores' USING ERRCODE='22023'; END IF;
  INSERT INTO promotions.synthetic_delivery_plan_versions(plan_key,revision,label,price,deliveries,days,minimum,fee,cost,published,actor_person_id)
   VALUES(key,rev+1,p.label,(payload->>'price')::integer,(payload->>'deliveries')::integer,(payload->>'days')::integer,
    (payload->>'minimum')::integer,(payload->>'fee')::integer,(payload->>'cost')::integer,(payload->>'published')::boolean,actor);
  INSERT INTO promotions.synthetic_delivery_plan_stores SELECT key,rev+1,x FROM unnest(ids) x;
  result:=promotions.synthetic_delivery_plan(key,rev+1,true);
 ELSE
  PERFORM pg_advisory_xact_lock(hashtextextended('promotions:synthetic-delivery-person:'||actor::text,0));
  IF kind='subscribe' THEN
   IF NOT payload ?& ARRAY['planId','revision','consent'] OR (SELECT count(*) FROM jsonb_object_keys(payload))<>3
    OR payload->'consent' IS DISTINCT FROM 'true'::jsonb
   THEN RAISE EXCEPTION 'Consent required' USING ERRCODE='22023'; END IF;
   key:=payload->>'planId'; rev:=(payload->>'revision')::integer;
   IF key IS NULL OR key !~ '^[a-z][a-z0-9-]{0,31}$' OR rev IS NULL OR rev<1
   THEN RAISE EXCEPTION 'Invalid synthetic plan' USING ERRCODE='22023'; END IF;
   PERFORM pg_advisory_xact_lock(hashtextextended('promotions:synthetic-delivery-plan:'||key,0));
   SELECT * INTO p FROM promotions.synthetic_delivery_plan_versions WHERE plan_key=key ORDER BY revision DESC LIMIT 1;
   IF NOT FOUND OR NOT p.published OR p.revision<>rev THEN RAISE EXCEPTION 'Synthetic plan changed' USING ERRCODE='BT014'; END IF;
   now_at:=clock_timestamp();
   IF EXISTS(SELECT FROM promotions.synthetic_delivery_subscriptions WHERE person_id=actor AND ends_at>now_at)
   THEN RAISE EXCEPTION 'Synthetic subscription active' USING ERRCODE='BT014'; END IF;
   sub:=gen_random_uuid();
   INSERT INTO promotions.synthetic_delivery_subscriptions VALUES(sub,actor,key,rev,now_at,now_at+make_interval(days=>p.days));
  ELSE
   IF NOT payload ? 'subscriptionId' OR (SELECT count(*) FROM jsonb_object_keys(payload))<>1
   THEN RAISE EXCEPTION 'Invalid synthetic cancellation' USING ERRCODE='22023'; END IF;
   sub:=(payload->>'subscriptionId')::uuid;
   IF NOT EXISTS(SELECT FROM promotions.synthetic_delivery_subscriptions WHERE id=sub AND person_id=actor AND ends_at>clock_timestamp())
   THEN RAISE EXCEPTION 'Synthetic subscription unavailable' USING ERRCODE='BT014'; END IF;
   INSERT INTO promotions.synthetic_delivery_cancellations(subscription_id) VALUES(sub) ON CONFLICT DO NOTHING;
  END IF;
  result:=promotions.synthetic_delivery_receipt(sub);
 END IF;
 INSERT INTO promotions.synthetic_delivery_commands(request_id,actor_person_id,kind,payload,receipt)
 VALUES(req,actor,kind,payload,result);
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.write_synthetic_delivery(subject uuid,req uuid,kind text,payload jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.write_synthetic_delivery(subject uuid,req uuid,kind text,payload jsonb) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION promotions.read_synthetic_delivery_stores(subject uuid) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE result jsonb;
BEGIN
 PERFORM promotions.require_loyalty_person(subject,NULL);
 SELECT coalesce(jsonb_agg(jsonb_build_object('id',s.id::text,'name',s.name) ORDER BY s.id),'[]'::jsonb)
 INTO result FROM (SELECT m.id,m.name FROM merchants.stores m JOIN merchants.store_drafts d ON d.store_id=m.id
 WHERE d.stage='published' AND d.marketplace_consent IS TRUE ORDER BY m.id LIMIT 30) s;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.read_synthetic_delivery_stores(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.read_synthetic_delivery_stores(subject uuid) TO scope_runtime;
