-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION finance.legacy_captain_pay_candidates(target_order bigint DEFAULT NULL::bigint) RETURNS TABLE(order_id bigint, assignment_revision bigint, captain_id bigint, currency text, stage text)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
  SELECT o.id,e.revision,d.captain_id,o.currency,d.stage
  FROM commerce.orders o JOIN fulfillment.deliveries d ON d.order_id=o.id
  JOIN LATERAL (
    SELECT f.revision,f.recorded_at FROM fulfillment.events f
    WHERE f.order_id=o.id AND f.actor_id=d.captain_id AND f.action='claim'
    ORDER BY f.revision DESC LIMIT 1
  ) e ON true
  JOIN finance.order_commission_terms t ON t.order_id=o.id
  JOIN finance.store_agreement_versions v ON v.id=t.agreement_version_id AND v.scope='synthetic_preview'
  CROSS JOIN finance.captain_pay_cutover c
  WHERE ($1 IS NULL OR o.id=$1) AND o.delivery_source='bthwani' AND o.status IN ('ready','completed')
    AND d.stage IN ('assigned','authorized','picked_up','delivered') AND e.recorded_at<c.installed_at
    AND NOT EXISTS(SELECT FROM finance.synthetic_captain_pay_assignments a
                   WHERE a.order_id=o.id AND a.assignment_revision=e.revision);
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.legacy_captain_pay_candidates(target_order bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.legacy_captain_pay_resolution_json(r finance.legacy_captain_pay_resolutions) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
  SELECT jsonb_build_object('requestId',r.request_id,'orderId',r.order_id,
    'assignmentRevision',r.assignment_revision,'captainId',r.captain_id,
    'policyVersion',r.policy_version,'reason',r.reason,'resolvedAt',r.resolved_at);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.legacy_captain_pay_resolution_json(r finance.legacy_captain_pay_resolutions) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.list_operator_legacy_captain_pay(subject uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
  PERFORM finance.captain_pay_approver(subject);
  RETURN (SELECT coalesce(jsonb_agg(jsonb_build_object('orderId',q.order_id,
    'assignmentRevision',q.assignment_revision,'captainId',q.captain_id,
    'currency',q.currency,'stage',q.stage) ORDER BY q.order_id DESC),'[]'::jsonb)
    FROM (SELECT * FROM finance.legacy_captain_pay_candidates()
          WHERE captain_id<>finance.captain_pay_approver(subject) ORDER BY order_id DESC LIMIT 100) q);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.list_operator_legacy_captain_pay(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.list_operator_legacy_captain_pay(subject uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.operator_legacy_captain_pay(subject uuid, target_order bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint;
BEGIN
  actor:=finance.captain_pay_approver(subject);
  IF target_order IS NULL OR target_order NOT BETWEEN 1 AND 9007199254740991 THEN RETURN NULL; END IF;
  RETURN (SELECT jsonb_build_object('orderId',q.order_id,'assignmentRevision',q.assignment_revision,
    'captainId',q.captain_id,'currency',q.currency,'stage',q.stage)
    FROM finance.legacy_captain_pay_candidates(target_order) q WHERE q.captain_id<>actor);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.operator_legacy_captain_pay(subject uuid, target_order bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.operator_legacy_captain_pay(subject uuid, target_order bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.resolve_legacy_captain_pay(subject uuid, request_id uuid, target_order bigint, assignment_revision bigint, policy_version bigint, reason text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE actor bigint; r finance.legacy_captain_pay_resolutions%ROWTYPE;
  candidate record; p finance.synthetic_captain_pay_policies%ROWTYPE;
BEGIN
  actor:=finance.captain_pay_approver(subject);
  IF request_id IS NULL OR request_id='00000000-0000-0000-0000-000000000000'
     OR target_order IS NULL OR target_order NOT BETWEEN 1 AND 9007199254740991
     OR assignment_revision IS NULL OR assignment_revision NOT BETWEEN 1 AND 9007199254740991
     OR policy_version IS NULL OR policy_version NOT BETWEEN 1 AND 9007199254740991
     OR reason IS NULL OR char_length(reason) NOT BETWEEN 1 AND 500 OR reason<>btrim(reason)
     OR reason ~ '[[:cntrl:]]' THEN
    RAISE EXCEPTION 'Invalid legacy Captain pay resolution' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('legacy-captain-pay:'||request_id::text,0));
  SELECT * INTO r FROM finance.legacy_captain_pay_resolutions x WHERE x.request_id=$2;
  IF FOUND THEN
    IF r.order_id<>$3 OR r.assignment_revision<>$4 OR r.policy_version<>$5
       OR r.reason<>$6 OR r.reviewer_id<>actor THEN
      RAISE EXCEPTION 'Conflicting legacy Captain pay resolution' USING ERRCODE='23505';
    END IF;
    RETURN finance.legacy_captain_pay_resolution_json(r);
  END IF;
  -- The fulfillment owner serializes assignment changes on the order.
  PERFORM id FROM commerce.orders WHERE id=target_order FOR UPDATE;
  SELECT * INTO candidate FROM finance.legacy_captain_pay_candidates($3) c
    WHERE c.assignment_revision=$4;
  IF NOT FOUND THEN RAISE EXCEPTION 'Legacy assignment is no longer unresolved' USING ERRCODE='23505'; END IF;
  IF candidate.captain_id=actor THEN
    RAISE EXCEPTION 'A Captain cannot resolve their own compensation' USING ERRCODE='42501';
  END IF;
  SELECT * INTO p FROM finance.synthetic_captain_pay_policies x
    WHERE x.version=$5 AND x.currency=candidate.currency;
  IF NOT FOUND THEN RAISE EXCEPTION 'Approved matching pay policy required' USING ERRCODE='22023'; END IF;
  INSERT INTO finance.synthetic_captain_pay_assignments(order_id,assignment_revision,captain_id,policy_version)
    VALUES($3,$4,candidate.captain_id,$5);
  INSERT INTO finance.legacy_captain_pay_resolutions(request_id,order_id,assignment_revision,captain_id,
    policy_version,reviewer_id,reason)
    VALUES($2,$3,$4,candidate.captain_id,$5,actor,$6) RETURNING * INTO r;
  -- This verifies the same payment and delivery evidence as a new assignment.
  PERFORM finance.confirm_captain_earnings(target_order);
  RETURN finance.legacy_captain_pay_resolution_json(r);
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.resolve_legacy_captain_pay(subject uuid, request_id uuid, target_order bigint, assignment_revision bigint, policy_version bigint, reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.resolve_legacy_captain_pay(subject uuid, request_id uuid, target_order bigint, assignment_revision bigint, policy_version bigint, reason text) TO scope_runtime;
