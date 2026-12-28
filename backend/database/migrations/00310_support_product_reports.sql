-- +goose Up
ALTER TABLE support.cases
 ALTER COLUMN order_id DROP NOT NULL,
 ADD COLUMN reported_offer_id bigint,
 ADD COLUMN report_snapshot jsonb,
 ADD CONSTRAINT cases_subject_reference_check CHECK (
  (order_id IS NOT NULL AND reported_offer_id IS NULL AND report_snapshot IS NULL) OR
  (order_id IS NULL AND reported_offer_id IS NOT NULL AND reported_offer_id BETWEEN 1 AND 9007199254740991 AND
   report_snapshot IS NOT NULL AND jsonb_typeof(report_snapshot)='object' AND
   (report_snapshot->>'offerId')::bigint=reported_offer_id AND warranty_item_id IS NULL AND warranty_policy_revision IS NULL)
 );

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION support.case_json(c support.cases) RETURNS jsonb
 LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $$
 SELECT jsonb_build_object('id',c.id,'orderId',c.order_id,'subject',c.subject,'state',c.state,
  'createdAt',c.created_at,'resolution',c.resolution,
  'latestMessageId',(SELECT max(m.id) FROM support.messages m WHERE m.case_id=c.id))
  || CASE WHEN c.warranty_item_id IS NULL THEN '{}'::jsonb ELSE
   jsonb_build_object('warrantyItemId',c.warranty_item_id,'warrantyPolicyRevision',coalesce(c.warranty_policy_revision,0)) END
  || CASE WHEN c.report_snapshot IS NULL THEN '{}'::jsonb ELSE jsonb_build_object('productReport',c.report_snapshot) END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.case_json(c support.cases) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION support.create_case(subject uuid,target_order bigint,key uuid,title text,message text,item bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; c support.cases%ROWTYPE; first_body text; policy_revision bigint;
BEGIN
 actor:=support.actor(subject,false);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF target_order IS NULL OR target_order NOT BETWEEN 1 AND 9007199254740991 THEN RETURN '400'::jsonb; END IF;
 IF key IS NULL OR key='00000000-0000-0000-0000-000000000000'::uuid OR title IS NULL OR message IS NULL OR
  char_length(title) NOT BETWEEN 1 AND 120 OR title<>btrim(title) OR title ~ '[[:cntrl:]]' OR
  char_length(message) NOT BETWEEN 1 AND 1000 OR message<>btrim(message) OR message ~ '[[:cntrl:]]'
 THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('bthwani.support-case:'||actor::text||':'||key::text,0));
 SELECT * INTO c FROM support.cases WHERE customer_id=actor AND request_id=key;
 IF FOUND THEN
  SELECT body INTO first_body FROM support.messages WHERE case_id=c.id AND actor_id=actor AND role='customer' AND request_id=key;
  IF c.order_id IS DISTINCT FROM target_order OR c.subject<>title OR first_body IS DISTINCT FROM message
   OR c.warranty_item_id IS DISTINCT FROM item THEN RETURN '409'::jsonb; END IF;
  RETURN support.case_json(c);
 END IF;
 IF NOT EXISTS(SELECT FROM commerce.orders WHERE id=target_order AND customer_person_id=actor)
 THEN RETURN '404'::jsonb; END IF;
 IF item IS NOT NULL THEN
  IF NOT EXISTS(SELECT FROM commerce.orders o JOIN commerce.order_items i ON i.order_id=o.id
   WHERE o.id=target_order AND o.status='completed' AND i.item_id=item)
  THEN RETURN '404'::jsonb; END IF;
  policy_revision:=(commerce.order_store_policy(target_order,'warranty')->>'revision')::bigint;
 END IF;
 INSERT INTO support.cases(order_id,customer_id,request_id,subject,warranty_item_id,warranty_policy_revision)
 VALUES(target_order,actor,key,title,item,policy_revision)
 ON CONFLICT(customer_id,request_id) DO NOTHING RETURNING * INTO c;
 IF FOUND THEN
  INSERT INTO support.messages(case_id,actor_id,role,request_id,body) VALUES(c.id,actor,'customer',key,message);
 ELSE
  SELECT * INTO c FROM support.cases WHERE customer_id=actor AND request_id=key;
  SELECT body INTO first_body FROM support.messages WHERE case_id=c.id AND actor_id=actor AND role='customer' AND request_id=key;
  IF c.order_id IS DISTINCT FROM target_order OR c.subject<>title OR first_body IS DISTINCT FROM message
   OR c.warranty_item_id IS DISTINCT FROM item THEN RETURN '409'::jsonb; END IF;
 END IF;
 RETURN support.case_json(c);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.create_case(subject uuid,target_order bigint,key uuid,title text,message text,item bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION support.create_case(subject uuid,target_order bigint,key uuid,title text,message text,item bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION support.prepare_product_report(subject uuid,target_offer bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE snapshot jsonb;
BEGIN
 IF support.actor(subject,false) IS NULL THEN RETURN '404'::jsonb; END IF;
 IF target_offer IS NULL OR target_offer NOT BETWEEN 1 AND 9007199254740991 THEN RETURN '400'::jsonb; END IF;
 snapshot:=catalog.offer_report_snapshot(target_offer,true);
 IF snapshot IS NULL THEN RETURN '404'::jsonb; END IF;
 RETURN jsonb_build_object('report',snapshot,'version',catalog.offer_report_version(snapshot));
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.prepare_product_report(subject uuid,target_offer bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION support.prepare_product_report(subject uuid,target_offer bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION support.create_product_report(subject uuid,target_offer bigint,key uuid,version text,message text) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; c support.cases%ROWTYPE; snapshot jsonb; first_body text;
BEGIN
 actor:=support.actor(subject,false);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF target_offer IS NULL OR target_offer NOT BETWEEN 1 AND 9007199254740991 OR key IS NULL
  OR key='00000000-0000-0000-0000-000000000000'::uuid OR version IS NULL OR version !~ '^[a-f0-9]{64}$' OR message IS NULL
  OR char_length(message) NOT BETWEEN 1 AND 1000 OR message<>btrim(message) OR message ~ '[[:cntrl:]]'
 THEN RETURN '400'::jsonb; END IF;
 -- Serialize the request identity before checking current publication so a lost
 -- response can be replayed after the offer is withdrawn.
 PERFORM pg_advisory_xact_lock(hashtextextended('bthwani.support-case:'||actor::text||':'||key::text,0));
 SELECT * INTO c FROM support.cases WHERE customer_id=actor AND request_id=key;
 IF FOUND THEN
  SELECT body INTO first_body FROM support.messages WHERE case_id=c.id AND actor_id=actor AND role='customer' AND request_id=key;
  IF c.reported_offer_id IS DISTINCT FROM target_offer OR first_body IS DISTINCT FROM message
   OR catalog.offer_report_version(c.report_snapshot) IS DISTINCT FROM version
  THEN RETURN '409'::jsonb; END IF;
  RETURN support.case_json(c);
 END IF;
 snapshot:=catalog.offer_report_snapshot(target_offer,true);
 IF snapshot IS NULL THEN RETURN '404'::jsonb; END IF;
 IF NOT catalog.lock_reportable_offer(target_offer) THEN RETURN '409'::jsonb; END IF;
 snapshot:=catalog.offer_report_snapshot(target_offer,true);
 IF snapshot IS NULL THEN RETURN '404'::jsonb; END IF;
 IF catalog.offer_report_version(snapshot)<>version THEN RETURN '409'::jsonb; END IF;
 INSERT INTO support.cases(customer_id,request_id,subject,reported_offer_id,report_snapshot)
 VALUES(actor,key,'بلاغ عن بيانات المنتج',target_offer,snapshot)
 ON CONFLICT(customer_id,request_id) DO NOTHING RETURNING * INTO c;
 IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
 INSERT INTO support.messages(case_id,actor_id,role,request_id,body) VALUES(c.id,actor,'customer',key,message);
 RETURN support.case_json(c);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.create_product_report(subject uuid,target_offer bigint,key uuid,version text,message text) FROM PUBLIC;
GRANT ALL ON FUNCTION support.create_product_report(subject uuid,target_offer bigint,key uuid,version text,message text) TO scope_runtime;

-- Catalogue receives only the original report and its captured public identity.
-- +goose StatementBegin
CREATE FUNCTION support.catalogue_reports(before_id bigint, target bigint) RETURNS TABLE(case_id bigint,snapshot jsonb,body text,created_at timestamptz)
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT c.id,c.report_snapshot,m.body,c.created_at FROM support.cases c
 JOIN support.messages m ON m.case_id=c.id AND m.request_id=c.request_id AND m.role='customer' AND m.actor_id=c.customer_id
 WHERE c.reported_offer_id IS NOT NULL AND (before_id IS NULL OR c.id<before_id) AND (target IS NULL OR c.id=target)
 ORDER BY c.id DESC LIMIT 51;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.catalogue_reports(before_id bigint, target bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION support.read_responsibility(subject uuid, target bigint, before_revision bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' SET "TimeZone" TO 'UTC' AS $$
DECLARE c support.cases%ROWTYPE; snapshot jsonb; result jsonb;
BEGIN
 IF support.actor(subject,true) IS NULL THEN RETURN '403'::jsonb; END IF;
 IF before_revision IS NOT NULL AND before_revision NOT BETWEEN 1 AND 9007199254740991 THEN RETURN '400'::jsonb; END IF;
 SELECT * INTO c FROM support.cases WHERE id=target;
 IF NOT FOUND OR c.order_id IS NULL THEN RETURN '404'::jsonb; END IF;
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
CREATE OR REPLACE FUNCTION support.write_responsibility(subject uuid, target bigint, request_key uuid, expected bigint, version text, proposal text, reason text, referred boolean) RETURNS jsonb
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
 IF NOT FOUND OR c.order_id IS NULL THEN RETURN '404'::jsonb; END IF;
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
CREATE FUNCTION support.preserve_case_reference() RETURNS trigger
 LANGUAGE plpgsql SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF (NEW.order_id,NEW.customer_id,NEW.request_id,NEW.subject,NEW.warranty_item_id,NEW.warranty_policy_revision,
  NEW.reported_offer_id,NEW.report_snapshot) IS DISTINCT FROM
  (OLD.order_id,OLD.customer_id,OLD.request_id,OLD.subject,OLD.warranty_item_id,OLD.warranty_policy_revision,
  OLD.reported_offer_id,OLD.report_snapshot) THEN
  RAISE EXCEPTION 'case reference is immutable' USING ERRCODE='23514';
 END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.preserve_case_reference() FROM PUBLIC;
