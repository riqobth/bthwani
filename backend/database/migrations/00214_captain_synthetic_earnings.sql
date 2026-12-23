-- +goose Up
ALTER TABLE finance.accounts DROP CONSTRAINT accounts_account_kind_check;
ALTER TABLE finance.accounts ADD CONSTRAINT accounts_account_kind_check
  CHECK(account_kind IN ('available','escrow','clearing','revenue','expense','payout_escrow','earned'));
ALTER TABLE finance.journal_entries DROP CONSTRAINT journal_entries_reference_type_check;
ALTER TABLE finance.journal_entries ADD CONSTRAINT journal_entries_reference_type_check
  CHECK(reference_type IN ('topup','order_hold','order_release','order_settle','cod_collect','cod_handover',
    'payout_hold','payout_release','payout_settle','captain_earn'));

-- A Captain's funded and earned balances share one coverage limit. The
-- counter serializes independent credit paths and keeps every public amount
-- representable as a safe JSON integer.
CREATE TABLE finance.captain_coverage_totals (
  captain_id bigint NOT NULL REFERENCES fulfillment.captains(person_id),
  currency text NOT NULL CHECK(currency ~ '^[A-Z]{3}$'),
  balance_minor bigint NOT NULL CHECK(balance_minor BETWEEN 0 AND 9007199254740991),
  PRIMARY KEY(captain_id,currency)
);
INSERT INTO finance.captain_coverage_totals(captain_id,currency,balance_minor)
  SELECT owner_id,currency,sum(balance_minor)::bigint FROM finance.accounts
  WHERE owner_type='captain' AND account_kind IN ('available','earned')
  GROUP BY owner_id,currency;
-- +goose StatementBegin
CREATE FUNCTION finance.track_captain_coverage_total() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; curr text; delta numeric; old_covered boolean; new_covered boolean;
BEGIN
  old_covered:=TG_OP<>'INSERT' AND OLD.owner_type='captain' AND OLD.account_kind IN ('available','earned');
  new_covered:=TG_OP<>'DELETE' AND NEW.owner_type='captain' AND NEW.account_kind IN ('available','earned');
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
REVOKE ALL ON FUNCTION finance.track_captain_coverage_total() FROM PUBLIC,scope_runtime;
REVOKE ALL ON finance.captain_coverage_totals FROM PUBLIC,scope_runtime;
CREATE TRIGGER track_captain_coverage_total AFTER INSERT OR UPDATE OR DELETE ON finance.accounts
  FOR EACH ROW EXECUTE FUNCTION finance.track_captain_coverage_total();

CREATE TABLE finance.synthetic_captain_pay_approvers (
  person_id bigint PRIMARY KEY REFERENCES identity.people(id), enabled boolean NOT NULL DEFAULT true
);
CREATE TABLE finance.synthetic_captain_pay_policies (
  version bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY CHECK(version BETWEEN 1 AND 9007199254740991),
  request_id uuid NOT NULL UNIQUE CHECK(request_id<>'00000000-0000-0000-0000-000000000000'),
  currency text NOT NULL CHECK(currency ~ '^[A-Z]{3}$'),
  amount_minor bigint NOT NULL CHECK(amount_minor BETWEEN 1 AND 9007199254740991),
  funding text NOT NULL CHECK(funding='platform'),
  approved_by bigint NOT NULL REFERENCES identity.people(id),
  approved_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE INDEX ON finance.synthetic_captain_pay_policies(currency,version DESC);
CREATE TABLE finance.synthetic_captain_pay_assignments (
  order_id bigint NOT NULL,
  assignment_revision bigint NOT NULL,
  captain_id bigint NOT NULL REFERENCES fulfillment.captains(person_id),
  policy_version bigint NOT NULL REFERENCES finance.synthetic_captain_pay_policies(version),
  PRIMARY KEY(order_id,assignment_revision),
  FOREIGN KEY(order_id,assignment_revision) REFERENCES fulfillment.events(order_id,revision),
  UNIQUE(order_id,assignment_revision,captain_id)
);
CREATE TABLE finance.synthetic_captain_earnings (
  order_id bigint PRIMARY KEY,
  assignment_revision bigint NOT NULL,
  captain_id bigint NOT NULL,
  entry_id bigint NOT NULL UNIQUE REFERENCES finance.journal_entries(id),
  confirmed_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  FOREIGN KEY(order_id,assignment_revision,captain_id)
    REFERENCES finance.synthetic_captain_pay_assignments(order_id,assignment_revision,captain_id)
);
-- Old reservations are funded entirely by the original available account.
CREATE TABLE finance.cod_source_allocations (
  order_id bigint NOT NULL,
  assignment_revision bigint NOT NULL,
  funded_minor bigint NOT NULL CHECK(funded_minor>=0),
  earned_minor bigint NOT NULL CHECK(earned_minor>=0),
  CHECK(funded_minor::numeric+earned_minor BETWEEN 1 AND 9007199254740991),
  PRIMARY KEY(order_id,assignment_revision),
  FOREIGN KEY(order_id,assignment_revision) REFERENCES finance.cod_reservations(order_id,assignment_revision)
);
CREATE TRIGGER preserve_captain_pay_policy BEFORE UPDATE OR DELETE ON finance.synthetic_captain_pay_policies
  FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();
CREATE TRIGGER preserve_captain_pay_assignment BEFORE UPDATE OR DELETE ON finance.synthetic_captain_pay_assignments
  FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();
CREATE TRIGGER preserve_captain_earnings BEFORE UPDATE OR DELETE ON finance.synthetic_captain_earnings
  FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();
CREATE TRIGGER preserve_cod_source_allocation BEFORE UPDATE OR DELETE ON finance.cod_source_allocations
  FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();
REVOKE ALL ON finance.synthetic_captain_pay_approvers,finance.synthetic_captain_pay_policies,
  finance.synthetic_captain_pay_assignments,finance.synthetic_captain_earnings,finance.cod_source_allocations
  FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.captain_pay_approver(subject uuid) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
REVOKE ALL ON FUNCTION finance.captain_pay_approver(uuid) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.captain_pay_policy_json(p finance.synthetic_captain_pay_policies) RETURNS jsonb
LANGUAGE sql STABLE SET search_path=pg_catalog AS $$
  SELECT jsonb_build_object('requestId',p.request_id,'version',p.version,'currency',p.currency,
    'amountMinor',p.amount_minor,'funding',p.funding,'approvedAt',p.approved_at);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.captain_pay_policy_json(finance.synthetic_captain_pay_policies) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.approve_captain_pay_policy(subject uuid,request_id uuid,currency text,amount_minor bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.approve_captain_pay_policy(uuid,uuid,text,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.approve_captain_pay_policy(uuid,uuid,text,bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.list_operator_captain_pay_policies(subject uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
  PERFORM finance.captain_pay_approver(subject);
  RETURN (SELECT coalesce(jsonb_agg(finance.captain_pay_policy_json(p) ORDER BY p.version DESC),'[]'::jsonb)
    FROM finance.synthetic_captain_pay_policies p);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.list_operator_captain_pay_policies(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.list_operator_captain_pay_policies(uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.confirm_captain_earnings(target bigint) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
REVOKE ALL ON FUNCTION finance.confirm_captain_earnings(bigint) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.capture_captain_pay_event() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
REVOKE ALL ON FUNCTION finance.capture_captain_pay_event() FROM PUBLIC,scope_runtime;
CREATE TRIGGER capture_captain_pay_event AFTER INSERT ON fulfillment.events
  FOR EACH ROW EXECUTE FUNCTION finance.capture_captain_pay_event();

-- +goose StatementBegin
CREATE FUNCTION finance.confirm_captain_pay_custody() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
  IF finance.platform_cash_selected(NEW.order_id) THEN
    PERFORM finance.confirm_captain_earnings(NEW.order_id);
  END IF;
  RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.confirm_captain_pay_custody() FROM PUBLIC,scope_runtime;
CREATE TRIGGER confirm_captain_pay_custody AFTER INSERT ON finance.cod_custody
  FOR EACH ROW EXECUTE FUNCTION finance.confirm_captain_pay_custody();

-- +goose StatementBegin
CREATE FUNCTION finance.cod_reserved_minor(account bigint) RETURNS numeric
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT coalesce(sum(CASE WHEN a.account_kind='earned' THEN coalesce(s.earned_minor,0)
    ELSE coalesce(s.funded_minor,r.amount_minor) END),0)
 FROM finance.accounts a
 JOIN finance.cod_reservations r ON r.captain_person_id=a.owner_id AND r.currency=a.currency AND r.state='reserved'
 LEFT JOIN finance.cod_source_allocations s ON s.order_id=r.order_id AND s.assignment_revision=r.assignment_revision
 WHERE a.id=account AND a.owner_type='captain' AND a.account_kind IN ('available','earned');
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.cod_reserved_minor(bigint) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.reserve_platform_cod(target_order bigint,captain bigint,revision bigint)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE ord commerce.orders%ROWTYPE; funded bigint; earned bigint; fbal bigint; ebal bigint;
  favail numeric; eavail numeric; fpart bigint; epart bigint;
BEGIN
  IF NOT finance.platform_cash_selected(target_order) THEN RETURN false; END IF;
  SELECT * INTO STRICT ord FROM commerce.orders WHERE id=target_order;
  funded:=finance.ensure_account('captain',captain,'available',ord.currency);
  earned:=finance.ensure_account('captain',captain,'earned',ord.currency);
  PERFORM id FROM finance.accounts WHERE id IN (funded,earned) ORDER BY id FOR UPDATE;
  SELECT balance_minor INTO fbal FROM finance.accounts WHERE id=funded;
  SELECT balance_minor INTO ebal FROM finance.accounts WHERE id=earned;
  favail:=fbal-finance.cod_reserved_minor(funded);
  eavail:=ebal-finance.cod_reserved_minor(earned);
  IF favail<0 OR eavail<0 OR favail+eavail<ord.total_minor THEN RETURN false; END IF;
  fpart:=least(favail,ord.total_minor)::bigint;
  epart:=ord.total_minor-fpart;
  INSERT INTO finance.cod_reservations VALUES(target_order,revision,captain,funded,ord.currency,ord.total_minor,'reserved');
  INSERT INTO finance.cod_source_allocations VALUES(target_order,revision,fpart,epart);
  RETURN true;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.collect_platform_cod(captain bigint,target_order bigint,request_key uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE ord commerce.orders%ROWTYPE; res finance.cod_reservations%ROWTYPE;
  rec finance.cod_custody%ROWTYPE; clearing bigint; earned bigint; expense bigint; entry bigint;
  fpart bigint; epart bigint; fbal bigint; ebal bigint; cbal bigint;
BEGIN
  IF NOT finance.platform_cash_selected(target_order) THEN RETURN '409'::jsonb; END IF;
  SELECT * INTO STRICT ord FROM commerce.orders WHERE id=target_order;
  SELECT * INTO res FROM finance.cod_reservations WHERE order_id=target_order
    AND captain_person_id=captain AND state='reserved' FOR UPDATE;
  IF NOT FOUND OR res.currency<>ord.currency OR res.amount_minor<>ord.total_minor THEN RETURN '409'::jsonb; END IF;
  IF NOT EXISTS (SELECT FROM fulfillment.deliveries WHERE order_id=target_order AND captain_id=captain AND stage='delivered')
     OR EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key='order_hold:'||target_order::text)
     OR EXISTS (SELECT FROM finance.cod_custody WHERE order_id=target_order) THEN RETURN '409'::jsonb; END IF;
  SELECT funded_minor,earned_minor INTO fpart,epart FROM finance.cod_source_allocations
    WHERE order_id=target_order AND assignment_revision=res.assignment_revision;
  IF NOT FOUND THEN fpart:=res.amount_minor; epart:=0; END IF;
  IF fpart::numeric+epart<>res.amount_minor THEN RAISE EXCEPTION 'Invalid COD allocation' USING ERRCODE='23514'; END IF;
  earned:=finance.ensure_account('captain',captain,'earned',ord.currency);
  clearing:=finance.ensure_account('platform',0,'clearing',ord.currency);
  -- The custody trigger may accrue pay. Lock its expense account in the
  -- same ordered set to avoid a cycle with a concurrent wallet completion.
  IF EXISTS (SELECT FROM finance.synthetic_captain_pay_assignments a
             WHERE a.order_id=target_order AND a.captain_id=captain) THEN
    expense:=finance.ensure_account('platform',0,'expense',ord.currency);
  END IF;
  PERFORM id FROM finance.accounts WHERE id IN (res.account_id,earned,clearing,expense) ORDER BY id FOR UPDATE;
  SELECT balance_minor INTO fbal FROM finance.accounts WHERE id=res.account_id;
  SELECT balance_minor INTO ebal FROM finance.accounts WHERE id=earned;
  SELECT balance_minor INTO cbal FROM finance.accounts WHERE id=clearing;
  IF fbal<finance.cod_reserved_minor(res.account_id) OR ebal<finance.cod_reserved_minor(earned)
     OR cbal::numeric+ord.total_minor>9007199254740991 THEN RETURN '409'::jsonb; END IF;
  entry:=finance.next_entry('cod_collect:'||request_key::text,'cod_collect',target_order,ord.currency,ord.total_minor);
  INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(entry,clearing,ord.total_minor);
  IF fpart>0 THEN
    INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(entry,res.account_id,-fpart);
    UPDATE finance.accounts SET balance_minor=balance_minor-fpart WHERE id=res.account_id;
  END IF;
  IF epart>0 THEN
    INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(entry,earned,-epart);
    UPDATE finance.accounts SET balance_minor=balance_minor-epart WHERE id=earned;
  END IF;
  UPDATE finance.accounts SET balance_minor=balance_minor+ord.total_minor WHERE id=clearing;
  UPDATE finance.cod_reservations SET state='collected' WHERE order_id=target_order AND assignment_revision=res.assignment_revision;
  INSERT INTO finance.cod_custody(order_id,captain_person_id,store_id,currency,amount_minor,status,collect_request_id,collect_entry_id)
  VALUES(target_order,captain,ord.store_id,ord.currency,ord.total_minor,'collected',request_key,entry) RETURNING * INTO rec;
  RETURN finance.cod_custody_json(rec);
EXCEPTION WHEN unique_violation THEN RETURN '409'::jsonb;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.captain_earning_json(e finance.synthetic_captain_earnings) RETURNS jsonb
LANGUAGE sql STABLE SET search_path=pg_catalog AS $$
  SELECT jsonb_build_object('orderId',e.order_id,'assignmentRevision',e.assignment_revision,
    'currency',p.currency,'amountMinor',p.amount_minor,'policyVersion',p.version,
    'entryId',e.entry_id,'confirmedAt',e.confirmed_at)
  FROM finance.synthetic_captain_pay_assignments a
  JOIN finance.synthetic_captain_pay_policies p ON p.version=a.policy_version
  WHERE a.order_id=e.order_id AND a.assignment_revision=e.assignment_revision;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.captain_earning_json(finance.synthetic_captain_earnings) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.list_captain_earnings(subject uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
REVOKE ALL ON FUNCTION finance.list_captain_earnings(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.list_captain_earnings(uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.list_operator_captain_earnings(subject uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
  PERFORM finance.captain_pay_approver(subject);
  RETURN (SELECT coalesce(jsonb_agg(finance.captain_earning_json(q)||jsonb_build_object('captainId',q.captain_id)
    ORDER BY q.confirmed_at DESC,q.order_id DESC),'[]'::jsonb)
    FROM (SELECT * FROM finance.synthetic_captain_earnings ORDER BY confirmed_at DESC,order_id DESC LIMIT 100) q);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.list_operator_captain_earnings(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.list_operator_captain_earnings(uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.list_captain_cod_custody(subject uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    actor bigint;
    balances_json jsonb;
    coverage_json jsonb;
    pending_json jsonb;
    records_json jsonb;
BEGIN
    SELECT c.person_id INTO actor
    FROM identity.identity_links l
    JOIN fulfillment.captains c ON c.person_id = l.person_id
    WHERE l.provider_subject = subject AND c.active = true
    FOR SHARE OF l, c;
    IF NOT FOUND THEN
        RETURN '404'::jsonb;
    END IF;

    SELECT coalesce(jsonb_agg(
        jsonb_build_object(
            'currency', a.currency,
            'balanceMinor', a.balance_minor
        ) ORDER BY a.currency
    ), '[]'::jsonb)
    INTO balances_json
    FROM finance.accounts a
    WHERE a.owner_type = 'captain'
      AND a.owner_id = actor
      AND a.account_kind = 'escrow'
      AND a.balance_minor > 0;

    SELECT coalesce(jsonb_agg(jsonb_build_object(
        'currency', q.currency, 'availableMinor', q.balance - q.reserved,
        'reservedMinor', q.reserved
    ) ORDER BY q.currency), '[]'::jsonb) INTO coverage_json
    FROM (
        SELECT a.currency, sum(a.balance_minor) AS balance, sum(finance.cod_reserved_minor(a.id)) AS reserved
        FROM finance.accounts a WHERE a.owner_type='captain' AND a.owner_id=actor
          AND a.account_kind IN ('available','earned') GROUP BY a.currency
    ) q;

    SELECT coalesce(jsonb_agg(
        jsonb_build_object(
            'orderId', p.id,
            'storeId', p.store_id,
            'currency', p.currency,
            'totalMinor', p.total_minor
        ) ORDER BY p.id DESC
    ), '[]'::jsonb)
    INTO pending_json
    FROM (
        SELECT o.id, o.store_id, o.currency, o.total_minor
        FROM fulfillment.deliveries d
        JOIN commerce.orders o ON o.id = d.order_id
        WHERE d.captain_id = actor
          AND d.stage = 'delivered'
          AND (o.delivery_source IS DISTINCT FROM 'bthwani' OR
               (finance.platform_cash_selected(o.id) AND EXISTS (
                 SELECT FROM finance.cod_reservations r WHERE r.order_id=o.id
                 AND r.captain_person_id=actor AND r.state='reserved')))
          AND o.total_minor > 0
          AND NOT EXISTS (
              SELECT 1 FROM finance.journal_entries je
              WHERE je.reference_type = 'order_hold' AND je.reference_id = o.id
          )
          AND NOT EXISTS (
              SELECT 1 FROM finance.cod_custody cc
              WHERE cc.order_id = o.id
          )
        ORDER BY o.id DESC
        LIMIT 100
    ) p;

    SELECT coalesce(jsonb_agg(
        finance.cod_custody_json(r) ORDER BY r.collected_at DESC, r.order_id DESC
    ), '[]'::jsonb)
    INTO records_json
    FROM (
        SELECT * FROM finance.cod_custody
        WHERE captain_person_id = actor
        ORDER BY collected_at DESC, order_id DESC
        LIMIT 100
    ) r;

    RETURN jsonb_build_object(
        'balances', balances_json,
        'coverage', coverage_json,
        'pendingOrders', pending_json,
        'records', records_json
    );
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION fulfillment.transition(subject uuid, target_order bigint, expected bigint,
                                       action text, target_store bigint)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    ord commerce.orders%ROWTYPE;
    task fulfillment.deliveries%ROWTYPE;
    actor bigint;
    owner_person bigint;
    next_revision bigint;
    offer_window constant interval := interval '5 minutes';
BEGIN
    IF expected IS NULL OR expected < 1 OR action IS NULL THEN RETURN -1; END IF;
    SELECT person_id INTO actor FROM identity.identity_links
    WHERE provider_subject = subject FOR SHARE;
    IF NOT FOUND THEN RETURN 0; END IF;

    SELECT * INTO ord FROM commerce.orders WHERE id = target_order FOR UPDATE;
    IF NOT FOUND THEN RETURN 0; END IF;
    SELECT * INTO task FROM fulfillment.deliveries WHERE order_id = target_order;
    SELECT m.person_id INTO owner_person FROM merchants.store_owners so
    JOIN merchants.merchants m ON m.id = so.merchant_id
    WHERE so.store_id = ord.store_id AND m.state = 'active' FOR SHARE OF so,m;
    IF NOT FOUND AND action NOT IN ('receive','pickup') THEN RETURN 0; END IF;

    IF action IN ('authorize','reoffer') THEN
        IF target_store IS DISTINCT FROM ord.store_id OR actor IS DISTINCT FROM owner_person THEN RETURN 0; END IF;
        PERFORM 1 FROM identity.store_access_grants WHERE store_id = target_store
            AND person_id = actor AND revoked_at IS NULL FOR SHARE;
        IF NOT FOUND THEN RETURN 0; END IF;
    ELSIF action IN ('request','withdraw','receive') THEN
        IF actor <> ord.customer_person_id OR target_store IS NOT NULL THEN RETURN 0; END IF;
    ELSIF action IN ('claim','pickup','decline') THEN
        IF target_store IS NOT NULL OR actor = ord.customer_person_id OR actor = owner_person OR
           (task.captain_id IS DISTINCT FROM actor AND
             NOT (action = 'claim' AND task.stage IS NOT DISTINCT FROM 'offered'
                  AND (task.target_captain_id IS NULL OR task.target_captain_id = actor)) AND
             NOT (action = 'decline' AND task.stage IS NOT DISTINCT FROM 'offered'
                  AND task.target_captain_id IS NOT NULL AND task.target_captain_id = actor) AND
             NOT (action = 'decline' AND ord.revision - 1 = expected AND EXISTS(
                 SELECT FROM fulfillment.events e WHERE e.order_id=target_order AND e.revision=ord.revision
                 AND e.actor_id=actor AND e.action='decline'
             ))) THEN RETURN 0; END IF;
        PERFORM 1 FROM fulfillment.captains c
        WHERE c.person_id=actor AND c.active
          AND (ord.delivery_source='bthwani' OR EXISTS (
              SELECT FROM fulfillment.memberships ms
              WHERE ms.person_id=c.person_id AND ms.store_id=ord.store_id AND ms.active
              FOR SHARE OF ms))
          AND (task.captain_id=actor OR action='decline' OR c.available_until > clock_timestamp())
        FOR SHARE OF c;
        IF NOT FOUND THEN RETURN 0; END IF;
        IF action = 'claim' THEN
            PERFORM 1 FROM fulfillment.captain_vehicles v
            WHERE v.captain_person_id = actor FOR SHARE;
            IF EXISTS (
                SELECT 1 FROM fulfillment.vehicle_safety_holds h
                WHERE h.captain_person_id = actor AND h.released_at IS NULL
            ) THEN RETURN 0; END IF;
        END IF;
    ELSE
        RETURN -1;
    END IF;

    IF ord.revision <> expected THEN
        IF ord.revision - 1 = expected AND EXISTS (
            SELECT FROM fulfillment.events e WHERE e.order_id = target_order AND e.revision = ord.revision
            AND e.actor_id = actor AND e.action = $4
        ) THEN RETURN ord.revision; END IF;
        RETURN -1;
    END IF;

    IF ord.status <> 'ready' THEN RETURN -1; END IF;

    IF action = 'request' AND (task.order_id IS NULL OR task.stage = 'withdrawn' OR
       (task.stage = 'offered' AND task.offer_expires_at <= clock_timestamp())) THEN
        IF ord.handover_method IS DISTINCT FROM 'delivery' THEN RETURN -1; END IF;
        IF NOT EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key = 'order_hold:' || target_order::text)
           AND NOT finance.platform_cash_selected(target_order) THEN RETURN -1; END IF;
        IF NOT EXISTS (SELECT FROM fulfillment.captains c
               LEFT JOIN fulfillment.memberships ms ON ms.person_id=c.person_id
                   AND ms.store_id=ord.store_id AND ms.active
               WHERE c.active AND c.person_id NOT IN (actor,owner_person)
                 AND c.available_until > clock_timestamp()
                 AND (ord.delivery_source='bthwani' OR ms.person_id IS NOT NULL)
                 AND NOT EXISTS (
                     SELECT 1 FROM fulfillment.vehicle_safety_holds h
                     WHERE h.captain_person_id = c.person_id AND h.released_at IS NULL
                 ))
        THEN RETURN -1; END IF;
        INSERT INTO fulfillment.deliveries(order_id,stage,target_captain_id,offer_expires_at)
        VALUES (target_order,'offered',NULL,clock_timestamp() + offer_window)
        ON CONFLICT (order_id) DO UPDATE
        SET stage = 'offered', target_captain_id = NULL, offer_expires_at = excluded.offer_expires_at;
    ELSIF action = 'withdraw' AND task.stage = 'offered' THEN
        UPDATE fulfillment.deliveries SET stage = 'withdrawn', target_captain_id = NULL, offer_expires_at = NULL WHERE order_id = target_order;
    ELSIF action = 'claim' AND task.stage = 'offered' THEN
        IF ord.handover_method IS DISTINCT FROM 'delivery' OR task.offer_expires_at <= clock_timestamp() THEN RETURN -1; END IF;
        IF task.target_captain_id IS NOT NULL AND task.target_captain_id <> actor THEN RETURN 0; END IF;
        -- A synthetic platform order requires approved pay terms before claim.
        -- Legacy and Store-affiliated deliveries retain their existing behavior.
        IF ord.delivery_source='bthwani' AND EXISTS (
            SELECT FROM finance.order_commission_terms t
            JOIN finance.store_agreement_versions v ON v.id=t.agreement_version_id
            WHERE t.order_id=target_order AND v.scope='synthetic_preview'
        ) AND NOT EXISTS (
            SELECT FROM finance.synthetic_captain_pay_policies p WHERE p.currency=ord.currency
        ) THEN RETURN -2; END IF;
        IF finance.platform_cash_selected(target_order) AND
           NOT finance.reserve_platform_cod(target_order, actor, ord.revision + 1) THEN RETURN -1; END IF;
        UPDATE fulfillment.deliveries SET stage = 'assigned', captain_id = actor, target_captain_id = NULL, offer_expires_at = NULL
        WHERE order_id = target_order AND offer_expires_at > clock_timestamp();
        IF NOT FOUND THEN
            PERFORM finance.release_platform_cod(target_order);
            RETURN -1;
        END IF;
    ELSIF action = 'decline' AND (task.stage = 'assigned' OR (task.stage = 'offered' AND task.target_captain_id IS NOT NULL AND task.target_captain_id = actor)) THEN
        PERFORM finance.release_platform_cod(target_order);
        UPDATE fulfillment.deliveries SET stage='withdrawn', captain_id=NULL, target_captain_id=NULL, offer_expires_at=NULL
        WHERE order_id=target_order;
    ELSIF action = 'reoffer' AND task.stage IN ('assigned','authorized') THEN
        PERFORM finance.release_platform_cod(target_order);
        IF ord.handover_method = 'delivery' THEN
            UPDATE fulfillment.deliveries SET stage = 'offered', captain_id = NULL, target_captain_id = NULL,
                offer_expires_at = clock_timestamp() + offer_window WHERE order_id = target_order;
        ELSE
            UPDATE fulfillment.deliveries SET stage = 'withdrawn', captain_id = NULL, target_captain_id = NULL,
                offer_expires_at = NULL WHERE order_id = target_order;
        END IF;
    ELSIF action = 'authorize' AND task.stage = 'assigned' THEN
        PERFORM 1 FROM fulfillment.captains c
        WHERE c.person_id=task.captain_id AND c.active
          AND (ord.delivery_source='bthwani' OR EXISTS (
              SELECT FROM fulfillment.memberships ms
              WHERE ms.person_id=c.person_id AND ms.store_id=ord.store_id AND ms.active
              FOR SHARE OF ms))
        FOR SHARE OF c;
        IF NOT FOUND THEN RETURN -1; END IF;
        PERFORM 1 FROM fulfillment.captain_vehicles v
        WHERE v.captain_person_id = task.captain_id FOR SHARE;
        IF EXISTS (
            SELECT 1 FROM fulfillment.vehicle_safety_holds h
            WHERE h.captain_person_id = task.captain_id AND h.released_at IS NULL
        ) THEN RETURN -1; END IF;
        UPDATE fulfillment.deliveries SET stage = 'authorized' WHERE order_id = target_order;
    ELSIF action = 'pickup' AND task.stage = 'authorized' THEN
        UPDATE fulfillment.deliveries SET stage = 'picked_up' WHERE order_id = target_order;
    ELSIF action = 'receive' AND task.stage = 'picked_up' THEN
        UPDATE fulfillment.deliveries SET stage = 'delivered' WHERE order_id = target_order;
    ELSE
        RETURN -1;
    END IF;
    next_revision := commerce.advance_delivery(target_order, action = 'receive');
    INSERT INTO fulfillment.events(order_id,revision,actor_id,action)
    VALUES (target_order,next_revision,actor,action);
    RETURN next_revision;
END;
$$;
-- +goose StatementEnd

-- Legacy assignments have no captured compensation. The cutover establishes
-- which assignments require explicit Finance review before any accrual.
CREATE TABLE finance.captain_pay_cutover (
  singleton boolean PRIMARY KEY DEFAULT true CHECK(singleton),
  installed_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
INSERT INTO finance.captain_pay_cutover DEFAULT VALUES;
CREATE TABLE finance.legacy_captain_pay_resolutions (
  request_id uuid PRIMARY KEY CHECK(request_id<>'00000000-0000-0000-0000-000000000000'),
  order_id bigint NOT NULL,
  assignment_revision bigint NOT NULL,
  captain_id bigint NOT NULL,
  policy_version bigint NOT NULL REFERENCES finance.synthetic_captain_pay_policies(version),
  reviewer_id bigint NOT NULL REFERENCES identity.people(id),
  reason text NOT NULL CHECK(char_length(reason) BETWEEN 1 AND 500 AND reason=btrim(reason)
    AND reason !~ '[[:cntrl:]]'),
  resolved_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  UNIQUE(order_id,assignment_revision),
  FOREIGN KEY(order_id,assignment_revision,captain_id)
    REFERENCES finance.synthetic_captain_pay_assignments(order_id,assignment_revision,captain_id)
);
CREATE TRIGGER preserve_captain_pay_cutover BEFORE UPDATE OR DELETE ON finance.captain_pay_cutover
  FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();
CREATE TRIGGER preserve_legacy_captain_pay_resolution BEFORE UPDATE OR DELETE ON finance.legacy_captain_pay_resolutions
  FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();
REVOKE ALL ON finance.captain_pay_cutover,finance.legacy_captain_pay_resolutions FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.legacy_captain_pay_candidates(target_order bigint DEFAULT NULL)
RETURNS TABLE(order_id bigint,assignment_revision bigint,captain_id bigint,currency text,stage text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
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
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.legacy_captain_pay_candidates(bigint) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.list_operator_legacy_captain_pay(subject uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
REVOKE ALL ON FUNCTION finance.list_operator_legacy_captain_pay(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.list_operator_legacy_captain_pay(uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.legacy_captain_pay_resolution_json(r finance.legacy_captain_pay_resolutions)
RETURNS jsonb LANGUAGE sql STABLE SET search_path=pg_catalog AS $$
  SELECT jsonb_build_object('requestId',r.request_id,'orderId',r.order_id,
    'assignmentRevision',r.assignment_revision,'captainId',r.captain_id,
    'policyVersion',r.policy_version,'reason',r.reason,'resolvedAt',r.resolved_at);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.legacy_captain_pay_resolution_json(finance.legacy_captain_pay_resolutions)
  FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.resolve_legacy_captain_pay(subject uuid,request_id uuid,target_order bigint,
  assignment_revision bigint,policy_version bigint,reason text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.resolve_legacy_captain_pay(uuid,uuid,bigint,bigint,bigint,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.resolve_legacy_captain_pay(uuid,uuid,bigint,bigint,bigint,text) TO scope_runtime;

-- Exact-order readback remains available after the most recent list page.
-- These lookups use the same authority and receipt shapes as the lists.
-- +goose StatementBegin
CREATE FUNCTION finance.captain_earning(subject uuid,target_order bigint) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
REVOKE ALL ON FUNCTION finance.captain_earning(uuid,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.captain_earning(uuid,bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.operator_captain_earning(subject uuid,target_order bigint) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
  PERFORM finance.captain_pay_approver(subject);
  RETURN (SELECT finance.captain_earning_json(e)||jsonb_build_object('captainId',e.captain_id)
    FROM finance.synthetic_captain_earnings e WHERE e.order_id=target_order);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.operator_captain_earning(uuid,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.operator_captain_earning(uuid,bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.operator_legacy_captain_pay(subject uuid,target_order bigint) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
REVOKE ALL ON FUNCTION finance.operator_legacy_captain_pay(uuid,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.operator_legacy_captain_pay(uuid,bigint) TO scope_runtime;

-- +goose Down
-- Forward recovery preserves financial history.
