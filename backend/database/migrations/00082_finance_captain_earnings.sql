-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION finance.captain_earning(subject uuid, target_order bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint;
BEGIN
  SELECT c.person_id INTO actor FROM identity.identity_links l
    JOIN fulfillment.captains c ON c.person_id=l.person_id AND c.active
    WHERE l.provider_subject=subject FOR SHARE OF l,c;
  IF NOT FOUND THEN RETURN NULL; END IF;
  RETURN (SELECT finance.captain_earning_json(e) FROM finance.synthetic_captain_earnings e
    WHERE e.order_id=target_order AND e.captain_id=actor);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.captain_earning(subject uuid, target_order bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.captain_earning(subject uuid, target_order bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.captain_earning_json(e finance.synthetic_captain_earnings) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
  SELECT jsonb_build_object('orderId',e.order_id,'assignmentRevision',e.assignment_revision,
    'currency',p.currency,'amountMinor',p.amount_minor,'policyVersion',p.version,
    'entryId',e.entry_id,'confirmedAt',e.confirmed_at)
  FROM finance.synthetic_captain_pay_assignments a
  JOIN finance.synthetic_captain_pay_policies p ON p.version=a.policy_version
  WHERE a.order_id=e.order_id AND a.assignment_revision=e.assignment_revision;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.captain_earning_json(e finance.synthetic_captain_earnings) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.capture_captain_pay_event() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE policy bigint;
BEGIN
  IF NEW.action='claim' THEN
    SELECT p.version INTO policy FROM commerce.orders o
      JOIN finance.order_commission_terms t ON t.order_id=o.id
      JOIN finance.store_agreement_versions v ON v.id=t.agreement_version_id AND v.scope='synthetic_preview'
      JOIN fulfillment.deliveries d ON d.order_id=o.id AND d.captain_id=NEW.actor_id AND d.stage='assigned'
      JOIN finance.synthetic_captain_pay_policies p ON p.currency=o.currency
      WHERE o.id=NEW.order_id AND o.delivery_source='bthwani'
      ORDER BY p.version DESC LIMIT 1;
    IF FOUND THEN
      INSERT INTO finance.synthetic_captain_pay_assignments(order_id,assignment_revision,captain_id,policy_version)
        VALUES(NEW.order_id,NEW.revision,NEW.actor_id,policy);
    END IF;
  ELSIF NEW.action='receive' THEN
    PERFORM finance.confirm_captain_earnings(NEW.order_id);
  END IF;
  RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.capture_captain_pay_event() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.confirm_captain_earnings(target bigint) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE a finance.synthetic_captain_pay_assignments%ROWTYPE; p finance.synthetic_captain_pay_policies%ROWTYPE;
  src bigint; dst bigint; entry bigint; src_balance bigint; dst_balance bigint; ord commerce.orders%ROWTYPE;
BEGIN
  SELECT * INTO ord FROM commerce.orders WHERE id=target FOR UPDATE;
  IF NOT FOUND OR ord.status<>'completed' OR ord.delivery_source IS DISTINCT FROM 'bthwani'
    OR NOT EXISTS(SELECT FROM fulfillment.deliveries d WHERE d.order_id=target AND d.stage='delivered')
    OR finance.order_payment_source(target) IS NULL
    OR EXISTS(SELECT FROM finance.synthetic_captain_earnings WHERE order_id=target)
  THEN RETURN; END IF;
  SELECT x.* INTO a FROM finance.synthetic_captain_pay_assignments x
    JOIN fulfillment.deliveries d ON d.order_id=x.order_id AND d.captain_id=x.captain_id
    WHERE x.order_id=target ORDER BY x.assignment_revision DESC LIMIT 1;
  IF NOT FOUND THEN RETURN; END IF;
  SELECT * INTO STRICT p FROM finance.synthetic_captain_pay_policies WHERE version=a.policy_version;
  IF p.currency<>ord.currency THEN RAISE EXCEPTION 'captain pay currency mismatch' USING ERRCODE='23514'; END IF;
  src:=finance.ensure_account('platform',0,'expense',p.currency);
  dst:=finance.ensure_account('captain',a.captain_id,'earned',p.currency);
  PERFORM id FROM finance.accounts WHERE id IN (src,dst) ORDER BY id FOR UPDATE;
  SELECT balance_minor INTO src_balance FROM finance.accounts WHERE id=src;
  SELECT balance_minor INTO dst_balance FROM finance.accounts WHERE id=dst;
  IF src_balance::numeric-p.amount_minor < -9007199254740991 OR dst_balance::numeric+p.amount_minor > 9007199254740991
  THEN RAISE EXCEPTION 'captain pay exceeds supported range' USING ERRCODE='22003'; END IF;
  entry:=finance.next_entry('captain_earn:'||target::text,'captain_earn',target,p.currency,p.amount_minor);
  INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES
    (entry,src,-p.amount_minor),(entry,dst,p.amount_minor);
  UPDATE finance.accounts SET balance_minor=balance_minor-p.amount_minor WHERE id=src;
  UPDATE finance.accounts SET balance_minor=balance_minor+p.amount_minor WHERE id=dst;
  INSERT INTO finance.synthetic_captain_earnings(order_id,assignment_revision,captain_id,entry_id)
    VALUES(target,a.assignment_revision,a.captain_id,entry);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.confirm_captain_earnings(target bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.list_captain_earnings(subject uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; balances jsonb; receipts jsonb; pending jsonb;
BEGIN
  SELECT c.person_id INTO actor FROM identity.identity_links l
    JOIN fulfillment.captains c ON c.person_id=l.person_id AND c.active
    WHERE l.provider_subject=subject FOR SHARE OF l,c;
  IF NOT FOUND THEN RETURN NULL; END IF;
  SELECT coalesce(jsonb_agg(jsonb_build_object('currency',q.currency,'confirmedMinor',q.balance_minor,
    'codReservedMinor',finance.cod_reserved_minor(q.id),'availableMinor',q.balance_minor-finance.cod_reserved_minor(q.id))
    ORDER BY q.currency),'[]'::jsonb) INTO balances
    FROM finance.accounts q WHERE q.owner_type='captain' AND q.owner_id=actor AND q.account_kind='earned';
  SELECT coalesce(jsonb_agg(finance.captain_earning_json(q) ORDER BY q.confirmed_at DESC,q.order_id DESC),'[]'::jsonb)
    INTO receipts FROM (SELECT * FROM finance.synthetic_captain_earnings WHERE captain_id=actor
      ORDER BY confirmed_at DESC,order_id DESC LIMIT 100) q;
  SELECT coalesce(jsonb_agg(jsonb_build_object('orderId',q.order_id,'assignmentRevision',q.assignment_revision,
    'currency',p.currency,'amountMinor',p.amount_minor,'policyVersion',p.version) ORDER BY q.order_id DESC),'[]'::jsonb)
    INTO pending FROM (
      SELECT a.* FROM finance.synthetic_captain_pay_assignments a
      JOIN fulfillment.deliveries d ON d.order_id=a.order_id AND d.captain_id=a.captain_id
      JOIN commerce.orders o ON o.id=a.order_id AND o.status IN ('ready','completed')
      WHERE a.captain_id=actor AND NOT EXISTS(SELECT FROM finance.synthetic_captain_earnings e WHERE e.order_id=a.order_id)
      AND d.stage IN ('assigned','authorized','picked_up','delivered')
      AND a.assignment_revision=(SELECT max(b.assignment_revision) FROM finance.synthetic_captain_pay_assignments b WHERE b.order_id=a.order_id)
      ORDER BY a.order_id DESC LIMIT 100
    ) q JOIN finance.synthetic_captain_pay_policies p ON p.version=q.policy_version;
  RETURN jsonb_build_object('balances',balances,'receipts',receipts,'pending',pending);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.list_captain_earnings(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.list_captain_earnings(subject uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.list_operator_captain_earnings(subject uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
  PERFORM finance.captain_pay_approver(subject);
  RETURN (SELECT coalesce(jsonb_agg(finance.captain_earning_json(q)||jsonb_build_object('captainId',q.captain_id)
    ORDER BY q.confirmed_at DESC,q.order_id DESC),'[]'::jsonb)
    FROM (SELECT * FROM finance.synthetic_captain_earnings ORDER BY confirmed_at DESC,order_id DESC LIMIT 100) q);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.list_operator_captain_earnings(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.list_operator_captain_earnings(subject uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.operator_captain_earning(subject uuid, target_order bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
  PERFORM finance.captain_pay_approver(subject);
  RETURN (SELECT finance.captain_earning_json(e)||jsonb_build_object('captainId',e.captain_id)
    FROM finance.synthetic_captain_earnings e WHERE e.order_id=target_order);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.operator_captain_earning(subject uuid, target_order bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.operator_captain_earning(subject uuid, target_order bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.track_captain_coverage_total() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; curr text; delta numeric; old_covered boolean; new_covered boolean;
BEGIN
  old_covered:=TG_OP<>'INSERT' AND OLD.owner_type='captain' AND OLD.account_kind IN ('available','earned','payout_escrow');
  new_covered:=TG_OP<>'DELETE' AND NEW.owner_type='captain' AND NEW.account_kind IN ('available','earned','payout_escrow');
  IF TG_OP='UPDATE' AND (old_covered OR new_covered) AND
     (OLD.owner_type,OLD.owner_id,OLD.account_kind,OLD.currency)
       IS DISTINCT FROM (NEW.owner_type,NEW.owner_id,NEW.account_kind,NEW.currency) THEN
    RAISE EXCEPTION 'Captain coverage account identity is immutable' USING ERRCODE='23514';
  END IF;
  IF NOT old_covered AND NOT new_covered THEN RETURN NULL; END IF;
  IF TG_OP='DELETE' AND OLD.balance_minor<>0 THEN
    RAISE EXCEPTION 'Cannot delete funded Captain coverage' USING ERRCODE='23514';
  END IF;
  IF new_covered THEN actor:=NEW.owner_id; curr:=NEW.currency; ELSE actor:=OLD.owner_id; curr:=OLD.currency; END IF;
  delta:=(CASE WHEN new_covered THEN NEW.balance_minor::numeric ELSE 0 END)
       -(CASE WHEN old_covered THEN OLD.balance_minor::numeric ELSE 0 END);
  IF delta=0 THEN RETURN NULL; END IF;
  INSERT INTO finance.captain_coverage_totals(captain_id,currency,balance_minor)
    VALUES(actor,curr,0) ON CONFLICT DO NOTHING;
  UPDATE finance.captain_coverage_totals SET balance_minor=(balance_minor::numeric+delta)::bigint
    WHERE captain_id=actor AND currency=curr AND balance_minor::numeric+delta BETWEEN 0 AND 9007199254740991;
  IF NOT FOUND THEN RAISE EXCEPTION 'Combined Captain coverage exceeds supported range' USING ERRCODE='22003'; END IF;
  RETURN NULL;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.track_captain_coverage_total() FROM PUBLIC;
