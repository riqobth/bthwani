-- +goose Up
-- A policy authorizes only the named actor and phase. Custody, financial and
-- stock eligibility are evaluated independently when a cancellation is requested.
CREATE TABLE commerce.order_cancellation_policies (
 version bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY CHECK(version BETWEEN 1 AND 9007199254740991),
 request_id uuid NOT NULL UNIQUE CHECK(request_id<>'00000000-0000-0000-0000-000000000000'::uuid),
 previous_version bigint NOT NULL CHECK(previous_version>=0),
 published_by bigint NOT NULL REFERENCES identity.people(id),
 published_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 customer_pending boolean NOT NULL,
 customer_accepted boolean NOT NULL,
 customer_ready boolean NOT NULL,
 merchant_reject_pending boolean NOT NULL
);
CREATE TABLE commerce.order_cancellation_policy_head (
 singleton boolean PRIMARY KEY DEFAULT true CHECK(singleton),
 version bigint REFERENCES commerce.order_cancellation_policies(version)
);
INSERT INTO commerce.order_cancellation_policy_head(singleton) VALUES(true);

-- +goose StatementBegin
CREATE FUNCTION commerce.keep_order_cancellation_evidence() RETURNS trigger
 LANGUAGE plpgsql SET search_path TO 'pg_catalog' AS $$
BEGIN
 RAISE EXCEPTION 'order cancellation policy evidence is immutable' USING ERRCODE='55000';
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.keep_order_cancellation_evidence() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION commerce.order_cancellation_policy_json(p commerce.order_cancellation_policies) RETURNS jsonb
 LANGUAGE sql STABLE STRICT SET search_path TO 'pg_catalog' AS $$
 SELECT jsonb_build_object('version',p.version,'customerPending',p.customer_pending,
  'customerAccepted',p.customer_accepted,'customerReady',p.customer_ready,
  'merchantRejectPending',p.merchant_reject_pending,'publishedAt',p.published_at);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.order_cancellation_policy_json(p commerce.order_cancellation_policies) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION commerce.order_cancellation_policy_actor(subject uuid) RETURNS bigint
 LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE person bigint; actor bigint;
BEGIN
 -- Checkout locks the Person before the policy head. Match that order when
 -- publication records its publisher through a foreign key.
 SELECT p.id INTO person FROM identity.people p JOIN identity.identity_links l ON l.person_id=p.id
  WHERE l.provider_subject=subject FOR KEY SHARE OF p;
 IF NOT FOUND THEN RETURN NULL; END IF;
 SELECT op.person_id INTO actor FROM identity.identity_links l JOIN operators.operators op
  ON op.person_id=l.person_id AND op.state='active'
  WHERE l.provider_subject=subject AND l.person_id=person FOR SHARE OF l,op;
 RETURN actor;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.order_cancellation_policy_actor(subject uuid) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION commerce.operator_cancellation_policy(subject uuid) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE p commerce.order_cancellation_policies%ROWTYPE;
BEGIN
 IF commerce.order_cancellation_policy_actor(subject) IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT v.* INTO p FROM commerce.order_cancellation_policy_head h
  JOIN commerce.order_cancellation_policies v ON v.version=h.version WHERE h.singleton;
 IF NOT FOUND THEN RETURN 'null'::jsonb; END IF;
 RETURN commerce.order_cancellation_policy_json(p);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.operator_cancellation_policy(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.operator_cancellation_policy(subject uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.publish_cancellation_policy(subject uuid,request_key uuid,expected_version bigint,customer_pending boolean,customer_accepted boolean,customer_ready boolean,merchant_reject_pending boolean) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; current_version bigint; p commerce.order_cancellation_policies%ROWTYPE;
BEGIN
 actor:=commerce.order_cancellation_policy_actor(subject);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid
  OR expected_version IS NULL OR expected_version NOT BETWEEN 0 AND 9007199254740991
  OR customer_pending IS NULL OR customer_accepted IS NULL OR customer_ready IS NULL
  OR merchant_reject_pending IS NULL THEN RETURN '400'::jsonb; END IF;
 SELECT coalesce(h.version,0) INTO current_version FROM commerce.order_cancellation_policy_head h
  WHERE h.singleton FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'order cancellation policy head missing'; END IF;
 SELECT * INTO p FROM commerce.order_cancellation_policies WHERE request_id=request_key;
 IF FOUND THEN
  IF (p.previous_version,p.published_by,p.customer_pending,p.customer_accepted,p.customer_ready,p.merchant_reject_pending)
   IS DISTINCT FROM (expected_version,actor,customer_pending,customer_accepted,customer_ready,merchant_reject_pending)
  THEN RETURN '409'::jsonb; END IF;
  RETURN commerce.order_cancellation_policy_json(p);
 END IF;
 IF current_version<>expected_version THEN RETURN '409'::jsonb; END IF;
 INSERT INTO commerce.order_cancellation_policies(request_id,previous_version,published_by,
  customer_pending,customer_accepted,customer_ready,merchant_reject_pending)
 VALUES(request_key,expected_version,actor,customer_pending,customer_accepted,customer_ready,merchant_reject_pending)
 RETURNING * INTO p;
 UPDATE commerce.order_cancellation_policy_head SET version=p.version WHERE singleton;
 RETURN commerce.order_cancellation_policy_json(p);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.publish_cancellation_policy(subject uuid,request_key uuid,expected_version bigint,customer_pending boolean,customer_accepted boolean,customer_ready boolean,merchant_reject_pending boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.publish_cancellation_policy(subject uuid,request_key uuid,expected_version bigint,customer_pending boolean,customer_accepted boolean,customer_ready boolean,merchant_reject_pending boolean) TO scope_runtime;

-- A NULL version records that checkout occurred before any policy was published.
-- Older orders have no row and receive no inferred permission.
CREATE TABLE commerce.order_cancellation_snapshots (
 order_id bigint PRIMARY KEY REFERENCES commerce.orders(id),
 policy_version bigint REFERENCES commerce.order_cancellation_policies(version)
);
-- +goose StatementBegin
CREATE FUNCTION commerce.capture_order_cancellation_policy() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE policy bigint;
BEGIN
 SELECT h.version INTO policy FROM commerce.order_cancellation_policy_head h WHERE h.singleton FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'order cancellation policy head missing'; END IF;
 INSERT INTO commerce.order_cancellation_snapshots(order_id,policy_version) VALUES(NEW.id,policy);
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.capture_order_cancellation_policy() FROM PUBLIC;
