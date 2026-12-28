-- +goose Up
ALTER TABLE support.cases ADD COLUMN warranty_item_id bigint,
 ADD COLUMN warranty_policy_revision bigint,
 ADD CONSTRAINT cases_warranty_item_fk FOREIGN KEY(order_id,warranty_item_id)
  REFERENCES commerce.order_items(order_id,item_id),
 ADD CONSTRAINT cases_warranty_revision_check CHECK(warranty_policy_revision IS NULL OR
  (warranty_item_id IS NOT NULL AND warranty_policy_revision BETWEEN 1 AND 9007199254740991));

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION support.case_json(c support.cases) RETURNS jsonb
 LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $$
 SELECT jsonb_build_object('id',c.id,'orderId',c.order_id,'subject',c.subject,'state',c.state,
  'createdAt',c.created_at,'resolution',c.resolution,
  'latestMessageId',(SELECT max(m.id) FROM support.messages m WHERE m.case_id=c.id))
  || CASE WHEN c.warranty_item_id IS NULL THEN '{}'::jsonb ELSE
   jsonb_build_object('warrantyItemId',c.warranty_item_id,'warrantyPolicyRevision',coalesce(c.warranty_policy_revision,0)) END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.case_json(c support.cases) FROM PUBLIC;

DROP FUNCTION support.create_case(subject uuid,target_order bigint,key uuid,title text,message text);

-- +goose StatementBegin
CREATE FUNCTION support.create_case(subject uuid,target_order bigint,key uuid,title text,message text,item bigint) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; c support.cases%ROWTYPE; first_body text; policy_revision bigint;
BEGIN
 actor:=support.actor(subject,false);
 IF actor IS NULL OR NOT EXISTS(SELECT FROM commerce.orders WHERE id=target_order AND customer_person_id=actor)
 THEN RETURN '404'::jsonb; END IF;
 IF key IS NULL OR key='00000000-0000-0000-0000-000000000000'::uuid OR title IS NULL OR message IS NULL OR
  char_length(title) NOT BETWEEN 1 AND 120 OR title<>btrim(title) OR title ~ '[[:cntrl:]]' OR
  char_length(message) NOT BETWEEN 1 AND 1000 OR message<>btrim(message) OR message ~ '[[:cntrl:]]'
 THEN RETURN '400'::jsonb; END IF;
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
  IF c.order_id<>target_order OR c.subject<>title OR first_body IS DISTINCT FROM message OR c.warranty_item_id IS DISTINCT FROM item
  THEN RETURN '409'::jsonb; END IF;
 END IF;
 RETURN support.case_json(c);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.create_case(subject uuid,target_order bigint,key uuid,title text,message text,item bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION support.create_case(subject uuid,target_order bigint,key uuid,title text,message text,item bigint) TO scope_runtime;

-- Only authorized case detail includes the captured warranty text.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION support.read_case(subject uuid,as_operator boolean,target bigint,before_id bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; c support.cases%ROWTYPE; result jsonb; policy jsonb;
BEGIN
 actor:=support.actor(subject,as_operator);
 SELECT * INTO c FROM support.cases WHERE id=target AND (as_operator OR customer_id=actor) AND actor IS NOT NULL FOR SHARE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF c.warranty_item_id IS NOT NULL AND c.warranty_policy_revision IS NOT NULL THEN
  policy:=commerce.order_store_policy(c.order_id,'warranty');
  IF (policy->>'revision')::bigint IS DISTINCT FROM c.warranty_policy_revision THEN policy:=NULL; END IF;
 END IF;
 WITH page AS MATERIALIZED (SELECT * FROM support.messages WHERE case_id=target AND (before_id IS NULL OR id<before_id) ORDER BY id DESC LIMIT 51)
 SELECT jsonb_build_object('case',support.case_json(c),'items',coalesce((SELECT jsonb_agg(jsonb_build_object(
  'id',p.id,'role',p.role,'body',p.body,'createdAt',p.created_at) ORDER BY p.id DESC)
  FROM (SELECT * FROM page ORDER BY id DESC LIMIT 50) p),'[]'::jsonb),'more',(SELECT count(*)>50 FROM page))
 INTO result;
 RETURN result||CASE WHEN policy IS NULL THEN '{}'::jsonb ELSE jsonb_build_object('warrantyPolicy',policy) END;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.read_case(subject uuid,as_operator boolean,target bigint,before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION support.read_case(subject uuid,as_operator boolean,target bigint,before_id bigint) TO scope_runtime;
