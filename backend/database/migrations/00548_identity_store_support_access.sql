-- +goose Up
-- Case-bound Store access is a distinct authority from historical generic grants.
ALTER TABLE identity.support_temporary_grants
 ADD COLUMN support_case_id bigint REFERENCES support.cases(id),
 ADD COLUMN store_generation bigint,
 ADD COLUMN ttl_seconds integer,
 ADD CONSTRAINT support_store_case_binding CHECK (
  (support_case_id IS NULL AND store_generation IS NULL AND ttl_seconds IS NULL)
  OR (scope_kind='store' AND support_case_id IS NOT NULL AND store_generation IS NOT NULL
      AND store_generation>=0 AND ttl_seconds BETWEEN 60 AND 14400)
 );
CREATE INDEX support_store_case_access_idx ON identity.support_temporary_grants
 (support_case_id,support_person_id,scope_id) WHERE support_case_id IS NOT NULL AND revoked_at IS NULL;

CREATE TABLE identity.support_store_access_reads (
 id bigserial PRIMARY KEY,
 grant_id bigint NOT NULL REFERENCES identity.support_temporary_grants(id),
 case_id bigint NOT NULL REFERENCES support.cases(id),
 store_id bigint NOT NULL REFERENCES merchants.stores(id),
 actor_person_id bigint NOT NULL REFERENCES identity.people(id),
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

REVOKE ALL ON TABLE identity.support_store_access_reads FROM PUBLIC;

-- Only a Customer order case bound to this Store is visible.
-- Warranty cases also require the captured published policy and purchased item.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION identity.store_support_case_eligible(target_case bigint,target_store bigint) RETURNS boolean
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT EXISTS (
  SELECT FROM support.cases c JOIN commerce.orders o ON o.id=c.order_id
  JOIN finance.order_beneficiaries b ON b.order_id=o.id
  JOIN merchants.store_owners so ON so.store_id=o.store_id AND so.merchant_id=b.merchant_id
  CROSS JOIN LATERAL (SELECT commerce.order_store_policy(o.id,'warranty') AS policy) p
  WHERE c.id=target_case AND o.store_id=target_store AND c.customer_id=o.customer_person_id
   AND c.ride_id IS NULL AND c.reported_offer_id IS NULL AND c.report_snapshot IS NULL
   AND ((c.warranty_item_id IS NULL AND c.warranty_policy_revision IS NULL)
    OR (c.warranty_item_id IS NOT NULL AND c.warranty_policy_revision IS NOT NULL
     AND EXISTS(SELECT FROM commerce.order_items i WHERE i.order_id=o.id AND i.item_id=c.warranty_item_id)
     AND p.policy->>'revision'=c.warranty_policy_revision::text
     AND p.policy->>'status'='published' AND p.policy->>'storeId'=o.store_id::text))
 );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION identity.store_support_case_eligible(target_case bigint,target_store bigint) FROM PUBLIC;


-- Lock ownership before checking the access grant, matching ownership transfer's lock order.
-- +goose StatementBegin
CREATE FUNCTION identity.lock_store_support_owner(target_store bigint) RETURNS bigint
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE owner_merchant bigint; owner_person bigint;
BEGIN
 SELECT so.merchant_id INTO owner_merchant FROM merchants.store_owners so
  WHERE so.store_id=target_store FOR SHARE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 SELECT m.person_id INTO owner_person FROM merchants.merchants m
  WHERE m.id=owner_merchant AND m.state='active' FOR SHARE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 PERFORM l.person_id FROM identity.identity_links l WHERE l.person_id=owner_person FOR SHARE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 PERFORM g.person_id FROM identity.store_access_grants g
  WHERE g.person_id=owner_person AND g.store_id=target_store AND g.revoked_at IS NULL FOR SHARE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 RETURN owner_person;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION identity.lock_store_support_owner(target_store bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION identity.store_support_owner(subject uuid,target_store bigint) RETURNS bigint
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE owner_person bigint;
BEGIN
 owner_person:=identity.lock_store_support_owner(target_store);
 IF owner_person IS NULL OR NOT EXISTS (SELECT FROM identity.identity_links l
  WHERE l.provider_subject=subject AND l.person_id=owner_person) THEN RETURN NULL; END IF;
 RETURN owner_person;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION identity.store_support_owner(subject uuid,target_store bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION identity.store_support_grant_json(g identity.support_temporary_grants) RETURNS jsonb
 LANGUAGE sql SET search_path TO 'pg_catalog' AS $$
 SELECT jsonb_build_object('id',g.id,'caseId',g.support_case_id,'supportPersonId',g.support_person_id,
  'ttlSeconds',g.ttl_seconds,'reason',g.reason,'expiresAt',g.expires_at,'revokedAt',g.revoked_at,
  'revision',g.revision,'createdAt',g.created_at,'state',CASE
   WHEN g.revoked_at IS NOT NULL THEN 'revoked'
   WHEN g.expires_at<=clock_timestamp() THEN 'expired' ELSE 'active' END);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION identity.store_support_grant_json(g identity.support_temporary_grants) FROM PUBLIC;

CREATE TABLE identity.store_support_access_requests (
 id bigserial PRIMARY KEY,
 case_id bigint NOT NULL REFERENCES support.cases(id),
 store_id bigint NOT NULL REFERENCES merchants.stores(id),
 support_person_id bigint NOT NULL REFERENCES identity.people(id),
 store_generation bigint NOT NULL CHECK (store_generation>=0),
 requested_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 UNIQUE (case_id,support_person_id,store_generation)
);
CREATE INDEX store_support_access_requests_owner_page
 ON identity.store_support_access_requests(store_id,store_generation,id DESC);
REVOKE ALL ON TABLE identity.store_support_access_requests FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION identity.request_store_support_access(subject uuid,target_case bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; v_order_id bigint; v_store_id bigint; owner_person bigint; v_state text;
 generation bigint; r identity.store_support_access_requests%ROWTYPE;
BEGIN
 IF target_case IS NULL OR target_case NOT BETWEEN 1 AND 9007199254740991 THEN RETURN '400'::jsonb; END IF;
 actor:=support.actor(subject,true);
 IF actor IS NULL THEN RETURN '403'::jsonb; END IF;
 SELECT c.order_id INTO v_order_id FROM support.cases c WHERE c.id=target_case;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT o.store_id INTO v_store_id FROM commerce.orders o WHERE o.id=v_order_id;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 -- Same ownership, order, case lock order as the grant path.
 owner_person:=identity.lock_store_support_owner(v_store_id);
 IF owner_person IS NULL THEN RETURN '404'::jsonb; END IF;
 PERFORM o.id FROM commerce.orders o WHERE o.id=v_order_id AND o.store_id=v_store_id FOR SHARE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT c.state INTO v_state FROM support.cases c WHERE c.id=target_case AND c.order_id=v_order_id FOR SHARE;
 IF NOT FOUND OR v_state<>'open' OR NOT identity.store_support_case_eligible(target_case,v_store_id)
 THEN RETURN '404'::jsonb; END IF;
 generation:=finance.store_ownership_generation(v_store_id);
 INSERT INTO identity.store_support_access_requests(case_id,store_id,support_person_id,store_generation)
 VALUES(target_case,v_store_id,actor,generation)
 ON CONFLICT (case_id,support_person_id,store_generation) DO NOTHING;
 SELECT * INTO STRICT r FROM identity.store_support_access_requests q
 WHERE q.case_id=target_case AND q.support_person_id=actor AND q.store_generation=generation;
 RETURN jsonb_build_object('caseId',r.case_id,'storeId',r.store_id,
  'supportPersonId',r.support_person_id,'requestedAt',r.requested_at);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION identity.request_store_support_access(subject uuid,target_case bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION identity.request_store_support_access(subject uuid,target_case bigint) TO scope_runtime;

-- Replace the original store_support_cases definition in 00548 with this one.
-- before_request and nextRequestId refer to request row IDs, never case IDs.
-- +goose StatementBegin
CREATE FUNCTION identity.store_support_cases(subject uuid,target_store bigint,before_request bigint,before_grant bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE owner_person bigint; generation bigint; result jsonb;
BEGIN
 IF target_store IS NULL OR target_store NOT BETWEEN 1 AND 9007199254740991
  OR (before_request IS NOT NULL AND before_request NOT BETWEEN 1 AND 9007199254740991)
  OR (before_grant IS NOT NULL AND before_grant NOT BETWEEN 1 AND 9007199254740991) THEN RETURN '400'::jsonb; END IF;
 owner_person:=identity.store_support_owner(subject,target_store);
 IF owner_person IS NULL THEN RETURN '404'::jsonb; END IF;
 generation:=finance.store_ownership_generation(target_store);
 WITH requests_page AS MATERIALIZED (
  SELECT r.id,r.case_id,o.id AS order_id,r.support_person_id,r.requested_at
  FROM identity.store_support_access_requests r
  JOIN support.cases c ON c.id=r.case_id AND c.state='open'
  JOIN commerce.orders o ON o.id=c.order_id AND o.store_id=target_store
  WHERE r.store_id=target_store AND r.store_generation=generation
   AND (before_request IS NULL OR r.id<before_request)
   AND identity.store_support_case_eligible(c.id,target_store)
   AND EXISTS (SELECT FROM operators.operators op WHERE op.person_id=r.support_person_id AND op.state='active')
   AND EXISTS (SELECT FROM identity.identity_links l WHERE l.person_id=r.support_person_id)
  ORDER BY r.id DESC LIMIT 101
 ), requests_visible AS (SELECT * FROM requests_page ORDER BY id DESC LIMIT 100),
 grants_page AS MATERIALIZED (
  SELECT g FROM identity.support_temporary_grants g WHERE g.scope_kind='store' AND g.scope_id=target_store
   AND g.support_case_id IS NOT NULL AND g.target_person_id=owner_person AND g.store_generation=generation
   AND (before_grant IS NULL OR g.id<before_grant) ORDER BY g.id DESC LIMIT 101
 ), grants_visible AS (SELECT g FROM grants_page ORDER BY (g).id DESC LIMIT 100)
 SELECT jsonb_build_object(
  'requests',coalesce((SELECT jsonb_agg(jsonb_build_object('requestId',id,'caseId',case_id,'orderId',order_id,
   'supportPersonId',support_person_id,'requestedAt',requested_at) ORDER BY id DESC) FROM requests_visible),'[]'::jsonb),
  'grants',coalesce((SELECT jsonb_agg(identity.store_support_grant_json(g) ORDER BY (g).id DESC) FROM grants_visible),'[]'::jsonb),
  'nextRequestId',CASE WHEN (SELECT count(*) FROM requests_page)>100 THEN (SELECT min(id) FROM requests_visible) END,
  'nextGrantId',CASE WHEN (SELECT count(*) FROM grants_page)>100 THEN (SELECT min((g).id) FROM grants_visible) END
 ) INTO result;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION identity.store_support_cases(subject uuid,target_store bigint,before_request bigint,before_grant bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION identity.store_support_cases(subject uuid,target_store bigint,before_request bigint,before_grant bigint) TO scope_runtime;


-- +goose StatementBegin
CREATE FUNCTION identity.grant_store_support_access(subject uuid,target_store bigint,target_case bigint, support_person bigint,request_key uuid,ttl_seconds integer,reason text) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE owner_person bigint; g identity.support_temporary_grants%ROWTYPE; case_state text;
 order_store bigint; case_order bigint; now_ts timestamptz; generation bigint;
BEGIN
 IF target_store IS NULL OR target_store NOT BETWEEN 1 AND 9007199254740991
  OR target_case IS NULL OR target_case NOT BETWEEN 1 AND 9007199254740991
  OR support_person IS NULL OR support_person NOT BETWEEN 1 AND 9007199254740991
  OR request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid
  OR ttl_seconds IS NULL OR ttl_seconds NOT BETWEEN 60 AND 14400
  OR reason IS NULL OR char_length(reason) NOT BETWEEN 1 AND 240 OR reason<>btrim(reason)
  OR reason ~ '[[:cntrl:]]' THEN RETURN '400'::jsonb; END IF;
 owner_person:=identity.store_support_owner(subject,target_store);
 IF owner_person IS NULL THEN RETURN '404'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('identity:support-temp-grant:'||request_key::text,0));
 SELECT c.order_id INTO case_order FROM support.cases c WHERE c.id=target_case;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT o.store_id INTO order_store FROM commerce.orders o WHERE o.id=case_order FOR SHARE;
 IF NOT FOUND OR order_store<>target_store THEN RETURN '404'::jsonb; END IF;
 SELECT c.state INTO case_state FROM support.cases c WHERE c.id=target_case AND c.order_id=case_order FOR SHARE;
 IF NOT FOUND OR NOT identity.store_support_case_eligible(target_case,target_store) THEN RETURN '404'::jsonb; END IF;
 generation:=finance.store_ownership_generation(target_store);
 SELECT * INTO g FROM identity.support_temporary_grants WHERE request_id=request_key FOR UPDATE;
 IF FOUND THEN
  IF (g.scope_kind,g.scope_id,g.support_case_id,g.support_person_id,g.target_person_id,
   g.granted_by_person_id,g.ttl_seconds,g.reason,g.store_generation)
   IS DISTINCT FROM ('store'::text,target_store,target_case,support_person,owner_person,
    owner_person,ttl_seconds,reason,generation) THEN RETURN '409'::jsonb; END IF;
  RETURN identity.store_support_grant_json(g);
 END IF;
 IF EXISTS (SELECT FROM identity.support_temporary_grant_events ev WHERE ev.request_id=request_key) THEN RETURN '409'::jsonb; END IF;
 IF case_state<>'open' THEN RETURN '409'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('identity:store-support-recipient:'||target_case::text||':'||support_person::text,0));
 IF EXISTS (SELECT FROM identity.support_temporary_grants t WHERE t.support_case_id=target_case
  AND t.scope_kind='store' AND t.scope_id=target_store AND t.support_person_id=support_person
  AND t.store_generation=generation AND t.revoked_at IS NULL AND t.expires_at>clock_timestamp())
 THEN RETURN '409'::jsonb; END IF;
 PERFORM o.person_id FROM operators.operators o WHERE o.person_id=support_person AND o.state='active' FOR SHARE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 now_ts:=clock_timestamp();
 INSERT INTO identity.support_temporary_grants(request_id,support_person_id,target_person_id,granted_by_person_id,
  scope_kind,scope_id,read_only,reason,expires_at,created_at,support_case_id,store_generation,ttl_seconds)
 VALUES(request_key,support_person,owner_person,owner_person,'store',target_store,true,reason,
  now_ts+make_interval(secs=>ttl_seconds),now_ts,target_case,generation,ttl_seconds)
 RETURNING * INTO g;
 INSERT INTO identity.support_temporary_grant_events(grant_id,request_id,actor_person_id,event_kind,reason)
 VALUES(g.id,request_key,owner_person,'granted',reason);
 RETURN identity.store_support_grant_json(g);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION identity.grant_store_support_access(subject uuid,target_store bigint,target_case bigint, support_person bigint,request_key uuid,ttl_seconds integer,reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION identity.grant_store_support_access(subject uuid,target_store bigint,target_case bigint, support_person bigint,request_key uuid,ttl_seconds integer,reason text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION identity.revoke_store_support_access(subject uuid,target_store bigint,grant_id bigint, expected bigint,request_key uuid,reason text) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE owner_person bigint; g identity.support_temporary_grants%ROWTYPE;
 e identity.support_temporary_grant_events%ROWTYPE;
BEGIN
 IF target_store IS NULL OR target_store NOT BETWEEN 1 AND 9007199254740991
  OR grant_id IS NULL OR grant_id NOT BETWEEN 1 AND 9007199254740991
  OR expected IS NULL OR expected<1 OR request_key IS NULL
  OR request_key='00000000-0000-0000-0000-000000000000'::uuid
  OR reason IS NULL OR char_length(reason) NOT BETWEEN 1 AND 240 OR reason<>btrim(reason)
  OR reason ~ '[[:cntrl:]]' THEN RETURN '400'::jsonb; END IF;
 owner_person:=identity.store_support_owner(subject,target_store);
 IF owner_person IS NULL THEN RETURN '404'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('identity:support-temp-revoke:'||request_key::text,0));
 SELECT * INTO g FROM identity.support_temporary_grants t WHERE t.id=grant_id FOR UPDATE;
 IF NOT FOUND OR g.scope_kind<>'store' OR g.scope_id<>target_store OR g.support_case_id IS NULL
  OR g.target_person_id<>owner_person OR g.store_generation<>finance.store_ownership_generation(target_store)
  THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO e FROM identity.support_temporary_grant_events ev WHERE ev.request_id=request_key;
 IF FOUND THEN
  IF (e.grant_id,e.actor_person_id,e.event_kind,e.reason,g.revision)
   IS DISTINCT FROM (grant_id,owner_person,'revoked'::text,reason,expected+1)
   THEN RETURN '409'::jsonb; END IF;
  RETURN identity.store_support_grant_json(g);
 END IF;
 IF g.revoked_at IS NOT NULL OR g.revision<>expected THEN RETURN '409'::jsonb; END IF;
 UPDATE identity.support_temporary_grants t SET revoked_at=clock_timestamp(),revoked_by_person_id=owner_person,
  revision=t.revision+1 WHERE t.id=grant_id RETURNING * INTO g;
 INSERT INTO identity.support_temporary_grant_events(grant_id,request_id,actor_person_id,event_kind,reason)
 VALUES(g.id,request_key,owner_person,'revoked',reason);
 RETURN identity.store_support_grant_json(g);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION identity.revoke_store_support_access(subject uuid,target_store bigint,grant_id bigint, expected bigint,request_key uuid,reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION identity.revoke_store_support_access(subject uuid,target_store bigint,grant_id bigint, expected bigint,request_key uuid,reason text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION identity.read_store_support_access(subject uuid,target_case bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; owner_person bigint; v_store_id bigint; v_order_id bigint; case_state text;
 order_status text; g identity.support_temporary_grants%ROWTYPE; items jsonb;
BEGIN
 IF target_case IS NULL OR target_case NOT BETWEEN 1 AND 9007199254740991 THEN RETURN '400'::jsonb; END IF;
 actor:=support.actor(subject,true);
 IF actor IS NULL THEN RETURN '403'::jsonb; END IF;
 SELECT o.store_id INTO v_store_id FROM support.cases c JOIN commerce.orders o ON o.id=c.order_id WHERE c.id=target_case;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 owner_person:=identity.lock_store_support_owner(v_store_id);
 IF owner_person IS NULL THEN RETURN '403'::jsonb; END IF;
 SELECT o.id,o.status INTO v_order_id,order_status FROM commerce.orders o
  JOIN support.cases c ON c.order_id=o.id WHERE c.id=target_case AND o.store_id=v_store_id FOR SHARE OF o;
 IF NOT FOUND THEN RETURN '403'::jsonb; END IF;
 SELECT c.state INTO case_state FROM support.cases c WHERE c.id=target_case AND c.order_id=v_order_id FOR SHARE;
 IF NOT FOUND OR case_state<>'open' OR NOT identity.store_support_case_eligible(target_case,v_store_id)
 THEN RETURN '403'::jsonb; END IF;
 SELECT * INTO g FROM identity.support_temporary_grants t WHERE t.support_case_id=target_case
  AND t.scope_kind='store' AND t.scope_id=v_store_id AND t.support_person_id=actor
  AND t.target_person_id=owner_person AND t.store_generation=finance.store_ownership_generation(v_store_id)
  AND t.revoked_at IS NULL AND t.expires_at>clock_timestamp()
  ORDER BY t.expires_at DESC,t.id DESC LIMIT 1 FOR SHARE;
 IF NOT FOUND OR g.revoked_at IS NOT NULL OR g.expires_at<=clock_timestamp() THEN RETURN '403'::jsonb; END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('id',i.item_id,'name',i.title,
  'quantity',coalesce(m.requested_base,i.quantity),
  'unit',CASE WHEN m.item_id IS NULL THEN i.unit ELSE inventory.measured_base_unit(m.kind) END)
  ORDER BY i.item_id),'[]'::jsonb)
  INTO items FROM commerce.effective_order_items i JOIN support.cases c ON c.id=target_case
  LEFT JOIN commerce.order_measured_quantities m ON m.order_id=i.order_id AND m.item_id=i.item_id
  WHERE i.order_id=v_order_id AND (c.warranty_item_id IS NULL OR i.item_id=c.warranty_item_id);
 INSERT INTO identity.support_store_access_reads(grant_id,case_id,store_id,actor_person_id)
 VALUES(g.id,target_case,v_store_id,actor);
 RETURN jsonb_build_object('caseId',target_case,'orderId',v_order_id,'storeId',v_store_id,'status',order_status,'items',items,'expiresAt',g.expires_at);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION identity.read_store_support_access(subject uuid,target_case bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION identity.read_store_support_access(subject uuid,target_case bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION identity.grant_support_temporary_access(subject uuid, request_key uuid, target_support_person bigint, target_person bigint, target_scope_kind text, target_scope_id bigint, ttl_seconds integer, grant_reason text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE
    actor bigint;
    g identity.support_temporary_grants%ROWTYPE;
    now_ts timestamptz := clock_timestamp();
BEGIN
    IF request_key IS NULL OR request_key = '00000000-0000-0000-0000-000000000000'::uuid
       OR target_support_person IS NULL OR target_support_person < 1
       OR target_person IS NULL OR target_person < 1
       OR target_scope_kind IS NULL OR target_scope_kind NOT IN ('account', 'order', 'store')
       OR target_scope_id IS NULL OR target_scope_id NOT BETWEEN 1 AND 9007199254740991
       OR ttl_seconds IS NULL OR ttl_seconds NOT BETWEEN 60 AND 14400
       OR grant_reason IS NULL OR char_length(grant_reason) NOT BETWEEN 1 AND 240
       OR grant_reason <> btrim(grant_reason) OR grant_reason ~ '[[:cntrl:]]' THEN
        RETURN '400'::jsonb;
    END IF;
    IF target_scope_kind='store' THEN RETURN '403'::jsonb; END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended('identity:support-temp-grant:' || request_key::text, 0));
    actor := identity.support_temp_operator_person(subject);
    IF actor IS NULL THEN
        SELECT l.person_id INTO actor
        FROM identity.identity_links l
        WHERE l.provider_subject = subject AND l.person_id = target_person
        LIMIT 1;
        IF actor IS NULL THEN
            RETURN '403'::jsonb;
        END IF;
    END IF;
    SELECT * INTO g FROM identity.support_temporary_grants WHERE request_id = request_key;
    IF FOUND THEN
        IF (g.support_person_id, g.target_person_id, g.scope_kind, g.scope_id, g.granted_by_person_id, g.reason)
           IS DISTINCT FROM (target_support_person, target_person, target_scope_kind, target_scope_id, actor, grant_reason) THEN
            RETURN '409'::jsonb;
        END IF;
        RETURN identity.support_temp_grant_json(g);
    END IF;
    IF NOT EXISTS (SELECT 1 FROM identity.people WHERE id = target_support_person)
       OR NOT EXISTS (SELECT 1 FROM identity.people WHERE id = target_person) THEN
        RETURN '404'::jsonb;
    END IF;
    INSERT INTO identity.support_temporary_grants(
        request_id, support_person_id, target_person_id, granted_by_person_id,
        scope_kind, scope_id, read_only, reason, expires_at, created_at
    ) VALUES (
        request_key, target_support_person, target_person, actor,
        target_scope_kind, target_scope_id, true, grant_reason,
        now_ts + make_interval(secs => ttl_seconds), now_ts
    ) RETURNING * INTO g;
    INSERT INTO identity.support_temporary_grant_events(grant_id, request_id, actor_person_id, event_kind, reason)
    VALUES (g.id, request_key, actor, 'granted', grant_reason);
    RETURN identity.support_temp_grant_json(g);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION identity.grant_support_temporary_access(subject uuid, request_key uuid, target_support_person bigint, target_person bigint, target_scope_kind text, target_scope_id bigint, ttl_seconds integer, grant_reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION identity.grant_support_temporary_access(subject uuid, request_key uuid, target_support_person bigint, target_person bigint, target_scope_kind text, target_scope_id bigint, ttl_seconds integer, grant_reason text) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION identity.verify_support_temporary_access(subject uuid, target_scope_kind text, target_scope_id bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE
    support_person bigint;
    g identity.support_temporary_grants%ROWTYPE;
BEGIN
    IF target_scope_kind IS NULL OR target_scope_kind NOT IN ('account', 'order', 'store')
       OR target_scope_id IS NULL OR target_scope_id NOT BETWEEN 1 AND 9007199254740991 THEN
        RETURN '400'::jsonb;
    END IF;
    IF target_scope_kind='store' THEN RETURN '403'::jsonb; END IF;
    SELECT l.person_id INTO support_person FROM identity.identity_links l WHERE l.provider_subject = subject LIMIT 1;
    IF support_person IS NULL THEN
        RETURN '403'::jsonb;
    END IF;
    SELECT * INTO g
    FROM identity.support_temporary_grants
    WHERE support_person_id = support_person
      AND scope_kind = target_scope_kind
      AND scope_id = target_scope_id
      AND revoked_at IS NULL
      AND expires_at > clock_timestamp()
    ORDER BY expires_at DESC, id DESC
    LIMIT 1;
    IF NOT FOUND THEN
        RETURN '403'::jsonb;
    END IF;
    RETURN identity.support_temp_grant_json(g);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION identity.verify_support_temporary_access(subject uuid, target_scope_kind text, target_scope_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION identity.verify_support_temporary_access(subject uuid, target_scope_kind text, target_scope_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION identity.revoke_support_temporary_access(subject uuid, grant_id bigint, expected_revision bigint, request_key uuid, revoke_reason text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE
    actor bigint;
    g identity.support_temporary_grants%ROWTYPE;
BEGIN
    IF grant_id IS NULL OR grant_id < 1
       OR expected_revision IS NULL OR expected_revision < 1
       OR request_key IS NULL OR request_key = '00000000-0000-0000-0000-000000000000'::uuid
       OR revoke_reason IS NULL OR char_length(revoke_reason) NOT BETWEEN 1 AND 240
       OR revoke_reason <> btrim(revoke_reason) OR revoke_reason ~ '[[:cntrl:]]' THEN
        RETURN '400'::jsonb;
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended('identity:support-temp-revoke:' || request_key::text, 0));
    SELECT * INTO g FROM identity.support_temporary_grants WHERE id = grant_id FOR UPDATE;
    IF NOT FOUND THEN
        RETURN '404'::jsonb;
    END IF;
    IF g.support_case_id IS NOT NULL THEN RETURN '403'::jsonb; END IF;
    actor := identity.support_temp_operator_person(subject);
    IF actor IS NULL THEN
        SELECT l.person_id INTO actor
        FROM identity.identity_links l
        WHERE l.provider_subject = subject AND l.person_id IN (g.target_person_id, g.granted_by_person_id)
        LIMIT 1;
        IF actor IS NULL THEN
            RETURN '403'::jsonb;
        END IF;
    END IF;
    IF EXISTS (
        SELECT 1
        FROM identity.support_temporary_grant_events e
        WHERE e.request_id = request_key
          AND e.grant_id = g.id
          AND e.event_kind = 'revoked'
    ) THEN
        RETURN identity.support_temp_grant_json(g);
    END IF;
    IF g.revoked_at IS NOT NULL OR g.revision <> expected_revision THEN
        RETURN '409'::jsonb;
    END IF;
    UPDATE identity.support_temporary_grants
       SET revoked_at = clock_timestamp(),
           revoked_by_person_id = actor,
           revision = g.revision + 1
     WHERE id = g.id
     RETURNING * INTO g;
    INSERT INTO identity.support_temporary_grant_events(grant_id, request_id, actor_person_id, event_kind, reason)
    VALUES (g.id, request_key, actor, 'revoked', revoke_reason);
    RETURN identity.support_temp_grant_json(g);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION identity.revoke_support_temporary_access(subject uuid, grant_id bigint, expected_revision bigint, request_key uuid, revoke_reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION identity.revoke_support_temporary_access(subject uuid, grant_id bigint, expected_revision bigint, request_key uuid, revoke_reason text) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION identity.list_support_temporary_access(subject uuid) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE
    op_person bigint;
    self_person bigint;
BEGIN
    op_person := identity.support_temp_operator_person(subject);
    IF op_person IS NOT NULL THEN
        RETURN COALESCE((
            SELECT jsonb_agg(identity.support_temp_grant_json(g) ORDER BY g.id DESC)
            FROM (SELECT * FROM identity.support_temporary_grants WHERE support_case_id IS NULL ORDER BY id DESC LIMIT 100) g
        ), '[]'::jsonb);
    END IF;
    SELECT l.person_id INTO self_person FROM identity.identity_links l WHERE l.provider_subject = subject LIMIT 1;
    IF self_person IS NULL THEN
        RETURN '403'::jsonb;
    END IF;
    RETURN COALESCE((
        SELECT jsonb_agg(identity.support_temp_grant_json(g) ORDER BY g.id DESC)
        FROM (
            SELECT * FROM identity.support_temporary_grants
            WHERE support_case_id IS NULL AND (target_person_id = self_person OR support_person_id = self_person OR granted_by_person_id = self_person)
            ORDER BY id DESC LIMIT 100
        ) g
    ), '[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION identity.list_support_temporary_access(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION identity.list_support_temporary_access(subject uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION identity.store_support_read_history(subject uuid,target_store bigint,grant_id bigint,before_id bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE owner_person bigint; result jsonb;
BEGIN
 IF target_store IS NULL OR target_store NOT BETWEEN 1 AND 9007199254740991
  OR grant_id IS NULL OR grant_id NOT BETWEEN 1 AND 9007199254740991
  OR (before_id IS NOT NULL AND before_id NOT BETWEEN 1 AND 9007199254740991)
 THEN RETURN '400'::jsonb; END IF;
 owner_person:=identity.store_support_owner(subject,target_store);
 IF owner_person IS NULL THEN RETURN '404'::jsonb; END IF;
 -- Retain the ownership lock through the audit read, including after grant revocation.
 PERFORM g.id FROM identity.support_temporary_grants g
 WHERE g.id=grant_id AND g.scope_kind='store' AND g.scope_id=target_store
  AND g.support_case_id IS NOT NULL AND g.target_person_id=owner_person
  AND g.store_generation=finance.store_ownership_generation(target_store) FOR SHARE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 WITH page AS MATERIALIZED (
  SELECT r.id,r.case_id,r.actor_person_id,r.recorded_at
  FROM identity.support_store_access_reads r
  JOIN identity.support_temporary_grants g ON g.id=r.grant_id
   AND g.support_case_id=r.case_id AND g.scope_id=r.store_id AND g.support_person_id=r.actor_person_id
  WHERE r.grant_id=store_support_read_history.grant_id AND r.store_id=target_store
   AND (before_id IS NULL OR r.id<before_id)
  ORDER BY r.id DESC LIMIT 101
 ), visible AS (SELECT * FROM page ORDER BY id DESC LIMIT 100)
 SELECT jsonb_build_object(
  'reads',coalesce((SELECT jsonb_agg(jsonb_build_object('id',id,'caseId',case_id,
   'supportPersonId',actor_person_id,'recordedAt',recorded_at) ORDER BY id DESC) FROM visible),'[]'::jsonb),
  'nextId',CASE WHEN (SELECT count(*) FROM page)>100 THEN (SELECT min(id) FROM visible) END
 ) INTO result;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION identity.store_support_read_history(subject uuid,target_store bigint,grant_id bigint,before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION identity.store_support_read_history(subject uuid,target_store bigint,grant_id bigint,before_id bigint) TO scope_runtime;
CREATE INDEX support_store_access_reads_grant_page_idx ON identity.support_store_access_reads(grant_id,id DESC);
