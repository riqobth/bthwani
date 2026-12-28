-- +goose Up
CREATE TABLE support.responsibility_reviews (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY CHECK (id BETWEEN 1 AND 9007199254740991),
 case_id bigint NOT NULL REFERENCES support.cases(id),
 revision bigint NOT NULL CHECK (revision BETWEEN 1 AND 9007199254740991),
 actor_id bigint NOT NULL REFERENCES identity.people(id),
 request_id uuid NOT NULL CHECK (request_id<>'00000000-0000-0000-0000-000000000000'::uuid),
 proposal text NOT NULL CHECK (proposal IN ('unresolved','store','captain','platform')),
 reason text NOT NULL CHECK (char_length(reason) BETWEEN 1 AND 1000 AND reason=btrim(reason) AND reason !~ '[[:cntrl:]]'),
 referred boolean NOT NULL,
 evidence_version text NOT NULL CHECK (evidence_version ~ '^[a-f0-9]{64}$'),
 evidence jsonb NOT NULL CHECK (jsonb_typeof(evidence)='object'),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 UNIQUE(case_id,revision), UNIQUE(actor_id,request_id)
);

-- +goose StatementBegin
CREATE FUNCTION support.responsibility_evidence(target_order bigint, target_item bigint) RETURNS jsonb
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT jsonb_build_object('commerce',commerce.support_review_facts(target_order,target_item),
  'fulfillment',fulfillment.support_review_custody(target_order),'commission',finance.support_review_terms(target_order));
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.responsibility_evidence(target_order bigint, target_item bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION support.responsibility_version(snapshot jsonb) RETURNS text
 LANGUAGE sql IMMUTABLE SET search_path TO 'pg_catalog' AS $$
 SELECT encode(sha256(convert_to(snapshot::text,'UTF8')),'hex');
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.responsibility_version(snapshot jsonb) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION support.responsibility_json(r support.responsibility_reviews) RETURNS jsonb
 LANGUAGE sql STABLE SET search_path TO 'pg_catalog' SET "TimeZone" TO 'UTC' AS $$
 SELECT jsonb_build_object('id',r.id,'caseId',r.case_id,'revision',r.revision,'actorId',r.actor_id,
  'proposal',r.proposal,'reason',r.reason,'referred',r.referred,'evidenceVersion',r.evidence_version,
  'evidence',r.evidence,'createdAt',r.created_at);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.responsibility_json(r support.responsibility_reviews) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION support.read_responsibility(subject uuid, target bigint, before_revision bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' SET "TimeZone" TO 'UTC' AS $$
DECLARE c support.cases%ROWTYPE; snapshot jsonb; result jsonb;
BEGIN
 IF support.actor(subject,true) IS NULL THEN RETURN '403'::jsonb; END IF;
 IF before_revision IS NOT NULL AND before_revision NOT BETWEEN 1 AND 9007199254740991 THEN RETURN '400'::jsonb; END IF;
 SELECT * INTO c FROM support.cases WHERE id=target;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 -- Source writers lock the order before changing the evidence.
 PERFORM 1 FROM commerce.orders WHERE id=c.order_id FOR SHARE;
 PERFORM 1 FROM support.cases WHERE id=target FOR SHARE;
 snapshot:=support.responsibility_evidence(c.order_id,c.warranty_item_id);
 WITH page AS MATERIALIZED (SELECT * FROM support.responsibility_reviews WHERE case_id=target
   AND (before_revision IS NULL OR revision<before_revision) ORDER BY revision DESC LIMIT 11)
 SELECT jsonb_build_object('caseId',c.id,'orderId',c.order_id,'itemId',c.warranty_item_id,
  'evidenceVersion',support.responsibility_version(snapshot),'evidence',snapshot,
  'currentRevision',coalesce((SELECT max(revision) FROM support.responsibility_reviews WHERE case_id=target),0),
  'items',coalesce((SELECT jsonb_agg(support.responsibility_json(p) ORDER BY p.revision DESC)
    FROM (SELECT * FROM page ORDER BY revision DESC LIMIT 10) p),'[]'::jsonb),
  'more',(SELECT count(*)>10 FROM page)) INTO result;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.read_responsibility(subject uuid, target bigint, before_revision bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION support.read_responsibility(subject uuid, target bigint, before_revision bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION support.write_responsibility(subject uuid, target bigint, request_key uuid, expected bigint, version text, proposal text, reason text, referred boolean) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' SET "TimeZone" TO 'UTC' AS $$
DECLARE actor bigint; c support.cases%ROWTYPE; r support.responsibility_reviews%ROWTYPE;
 snapshot jsonb; latest bigint;
BEGIN
 actor:=support.actor(subject,true);
 IF actor IS NULL THEN RETURN '403'::jsonb; END IF;
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid
  OR expected IS NULL OR expected NOT BETWEEN 0 AND 9007199254740990 OR version IS NULL OR version !~ '^[a-f0-9]{64}$'
  OR proposal IS NULL OR proposal NOT IN ('unresolved','store','captain','platform') OR referred IS NULL
  OR reason IS NULL OR char_length(reason) NOT BETWEEN 1 AND 1000 OR reason<>btrim(reason) OR reason ~ '[[:cntrl:]]'
 THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||request_key::text,0));
 SELECT * INTO r FROM support.responsibility_reviews WHERE actor_id=actor AND request_id=request_key;
 IF FOUND THEN
  IF r.case_id<>target OR r.revision<>expected+1 OR r.evidence_version<>version OR r.proposal<>proposal
   OR r.reason<>reason OR r.referred<>referred THEN RETURN '409'::jsonb; END IF;
  RETURN support.responsibility_json(r);
 END IF;
 SELECT * INTO c FROM support.cases WHERE id=target;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 PERFORM 1 FROM commerce.orders WHERE id=c.order_id FOR UPDATE;
 SELECT * INTO STRICT c FROM support.cases WHERE id=target FOR UPDATE;
 SELECT coalesce(max(revision),0) INTO latest FROM support.responsibility_reviews WHERE case_id=target;
 snapshot:=support.responsibility_evidence(c.order_id,c.warranty_item_id);
 IF latest<>expected OR support.responsibility_version(snapshot)<>version THEN RETURN '409'::jsonb; END IF;
 INSERT INTO support.responsibility_reviews(case_id,revision,actor_id,request_id,proposal,reason,referred,evidence_version,evidence)
 VALUES(target,latest+1,actor,request_key,proposal,reason,referred,version,snapshot) RETURNING * INTO r;
 RETURN support.responsibility_json(r);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.write_responsibility(subject uuid, target bigint, request_key uuid, expected bigint, version text, proposal text, reason text, referred boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION support.write_responsibility(subject uuid, target bigint, request_key uuid, expected bigint, version text, proposal text, reason text, referred boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION support.responsibility_queue(subject uuid, before_id bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' SET "TimeZone" TO 'UTC' AS $$
DECLARE result jsonb;
BEGIN
 IF finance.synthetic_refund_approver(subject) IS NULL THEN RETURN '403'::jsonb; END IF;
 IF before_id IS NOT NULL AND before_id NOT BETWEEN 1 AND 9007199254740991 THEN RETURN '400'::jsonb; END IF;
 WITH page AS MATERIALIZED (
  SELECT r.id,r.case_id,c.order_id,r.revision,r.proposal,r.created_at
  FROM support.responsibility_reviews r JOIN support.cases c ON c.id=r.case_id
  WHERE r.referred AND (before_id IS NULL OR r.id<before_id)
   AND NOT EXISTS(SELECT FROM support.responsibility_reviews newer WHERE newer.case_id=r.case_id AND newer.revision>r.revision)
  ORDER BY r.id DESC LIMIT 51
 )
 SELECT jsonb_build_object('items',coalesce((SELECT jsonb_agg(jsonb_build_object('id',p.id,'caseId',p.case_id,
  'orderId',p.order_id,'revision',p.revision,'proposal',p.proposal,'createdAt',p.created_at) ORDER BY p.id DESC)
  FROM (SELECT * FROM page ORDER BY id DESC LIMIT 50) p),'[]'::jsonb),'more',(SELECT count(*)>50 FROM page)) INTO result;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.responsibility_queue(subject uuid, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION support.responsibility_queue(subject uuid, before_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION support.preserve_responsibility_review() RETURNS trigger
 LANGUAGE plpgsql SET search_path TO 'pg_catalog' AS $$
BEGIN
 RAISE EXCEPTION 'Responsibility reviews are immutable' USING ERRCODE='23514';
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.preserve_responsibility_review() FROM PUBLIC;
