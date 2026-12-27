-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION finance.approve_captain_pay_policy(subject uuid, request_id uuid, currency text, amount_minor bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE actor bigint; p finance.synthetic_captain_pay_policies%ROWTYPE;
BEGIN
  actor:=finance.captain_pay_approver(subject);
  IF request_id IS NULL OR request_id='00000000-0000-0000-0000-000000000000' OR currency IS NULL
     OR currency !~ '^[A-Z]{3}$' OR amount_minor IS NULL OR amount_minor NOT BETWEEN 1 AND 9007199254740991
  THEN RAISE EXCEPTION 'invalid synthetic pay policy' USING ERRCODE='22023'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('captain-pay-request:'||request_id::text,0));
  SELECT * INTO p FROM finance.synthetic_captain_pay_policies x WHERE x.request_id=$2;
  IF FOUND THEN
    IF p.currency<>$3 OR p.amount_minor<>$4 OR p.approved_by<>actor THEN
      RAISE EXCEPTION 'conflicting synthetic pay policy' USING ERRCODE='23505'; END IF;
    RETURN finance.captain_pay_policy_json(p);
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('captain-pay-currency:'||currency,0));
  INSERT INTO finance.synthetic_captain_pay_policies(request_id,currency,amount_minor,funding,approved_by)
    VALUES($2,$3,$4,'platform',actor) RETURNING * INTO p;
  RETURN finance.captain_pay_policy_json(p);
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.approve_captain_pay_policy(subject uuid, request_id uuid, currency text, amount_minor bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.approve_captain_pay_policy(subject uuid, request_id uuid, currency text, amount_minor bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.captain_pay_approver(subject uuid) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint;
BEGIN
  SELECT o.person_id INTO actor FROM identity.identity_links l
  JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active'
  JOIN finance.synthetic_captain_pay_approvers g ON g.person_id=o.person_id AND g.enabled
  WHERE l.provider_subject=subject FOR SHARE OF l,o,g;
  IF NOT FOUND THEN RAISE EXCEPTION 'Captain pay approval authority required' USING ERRCODE='42501'; END IF;
  RETURN actor;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.captain_pay_approver(subject uuid) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.captain_pay_policy_json(p finance.synthetic_captain_pay_policies) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
  SELECT jsonb_build_object('requestId',p.request_id,'version',p.version,'currency',p.currency,
    'amountMinor',p.amount_minor,'funding',p.funding,'approvedAt',p.approved_at);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.captain_pay_policy_json(p finance.synthetic_captain_pay_policies) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.list_operator_captain_pay_policies(subject uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
  PERFORM finance.captain_pay_approver(subject);
  RETURN (SELECT coalesce(jsonb_agg(finance.captain_pay_policy_json(p) ORDER BY p.version DESC),'[]'::jsonb)
    FROM finance.synthetic_captain_pay_policies p);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.list_operator_captain_pay_policies(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.list_operator_captain_pay_policies(subject uuid) TO scope_runtime;
