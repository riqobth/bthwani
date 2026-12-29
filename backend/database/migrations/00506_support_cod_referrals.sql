-- +goose Up
-- Referrals carry no ledger authority. Preserve the original evidence and hold.
CREATE TABLE support.cod_referral_reviews (
 order_id bigint NOT NULL REFERENCES finance.cod_discrepancies(order_id),
 revision integer NOT NULL CHECK (revision IN (1,2)),
 actor_id bigint NOT NULL REFERENCES identity.people(id),
 request_id uuid NOT NULL CHECK (request_id<>'00000000-0000-0000-0000-000000000000'::uuid),
 action text NOT NULL CHECK ((revision=1 AND action='refer_to_finance') OR
                             (revision=2 AND action='finance_acknowledge')),
 reason text NOT NULL CHECK (char_length(reason) BETWEEN 1 AND 1000 AND reason=btrim(reason) AND reason !~ '[[:cntrl:]]'),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(order_id,revision), UNIQUE(actor_id,request_id)
);

-- +goose StatementBegin
CREATE FUNCTION support.cod_referral_json(r support.cod_referral_reviews) RETURNS jsonb
 LANGUAGE sql STABLE SET search_path TO 'pg_catalog' SET "TimeZone" TO 'UTC' AS $$
 SELECT jsonb_build_object('orderId',r.order_id,'revision',r.revision,'actorId',r.actor_id,
 'requestId',r.request_id,'action',r.action,'reason',r.reason,'createdAt',r.created_at);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.cod_referral_json(r support.cod_referral_reviews) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION support.read_cod_referral(subject uuid,target bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF support.actor(subject,true) IS NULL THEN RETURN '403'::jsonb; END IF;
 IF NOT EXISTS(SELECT FROM finance.cod_discrepancies WHERE order_id=target) THEN RETURN '404'::jsonb; END IF;
 RETURN coalesce((SELECT jsonb_agg(support.cod_referral_json(r) ORDER BY r.revision DESC)
 FROM support.cod_referral_reviews r WHERE r.order_id=target),'[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.read_cod_referral(subject uuid,target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION support.read_cod_referral(subject uuid,target bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION support.write_cod_referral(subject uuid,target bigint,request_key uuid,expected integer,action text,reason text) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; r support.cod_referral_reviews%ROWTYPE; latest integer;
BEGIN
 actor:=support.actor(subject,true);
 IF actor IS NULL THEN RETURN '403'::jsonb; END IF;
 IF target IS NULL OR target NOT BETWEEN 1 AND 9007199254740991 OR request_key IS NULL
 OR request_key='00000000-0000-0000-0000-000000000000'::uuid OR expected IS NULL OR expected NOT IN (0,1)
 OR action IS NULL OR action NOT IN ('refer_to_finance','finance_acknowledge') OR reason IS NULL
 OR char_length(reason) NOT BETWEEN 1 AND 1000 OR reason<>btrim(reason) OR reason ~ '[[:cntrl:]]'
 THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('support:cod-referral:'||actor::text||':'||request_key::text,0));
 SELECT * INTO r FROM support.cod_referral_reviews x WHERE x.actor_id=actor AND x.request_id=request_key;
 IF FOUND THEN
  IF r.order_id<>target OR r.revision<>expected+1 OR r.action<>action OR r.reason<>reason THEN RETURN '409'::jsonb; END IF;
  RETURN support.cod_referral_json(r);
 END IF;
 PERFORM 1 FROM finance.cod_discrepancies WHERE order_id=target FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT coalesce(max(revision),0) INTO latest FROM support.cod_referral_reviews WHERE order_id=target;
 IF latest<>expected OR (expected=0 AND action<>'refer_to_finance')
 OR (expected=1 AND action<>'finance_acknowledge') THEN RETURN '409'::jsonb; END IF;
 INSERT INTO support.cod_referral_reviews(order_id,revision,actor_id,request_id,action,reason)
 VALUES(target,expected+1,actor,request_key,action,reason) RETURNING * INTO r;
 RETURN support.cod_referral_json(r);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.write_cod_referral(subject uuid,target bigint,request_key uuid,expected integer,action text,reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION support.write_cod_referral(subject uuid,target bigint,request_key uuid,expected integer,action text,reason text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION support.preserve_cod_referral() RETURNS trigger LANGUAGE plpgsql SET search_path TO 'pg_catalog' AS $$
BEGIN RAISE EXCEPTION 'cash referral history is immutable' USING ERRCODE='55000'; END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.preserve_cod_referral() FROM PUBLIC;
