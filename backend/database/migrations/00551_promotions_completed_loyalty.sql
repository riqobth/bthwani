-- +goose Up
-- Terms are captured at completion, even when settlement is still pending.
CREATE TABLE promotions.completed_loyalty_terms (
 order_id bigint PRIMARY KEY REFERENCES commerce.orders(id),
 payer_person_id bigint NOT NULL REFERENCES identity.people(id),
 store_id bigint NOT NULL REFERENCES merchants.stores(id),
 currency text NOT NULL CHECK (currency ~ '^[A-Z]{3}$'),
 goods_subtotal_minor bigint NOT NULL CHECK (goods_subtotal_minor>=0),
 discount_minor bigint NOT NULL CHECK (discount_minor BETWEEN 0 AND goods_subtotal_minor),
 total_minor bigint NOT NULL CHECK (total_minor>=0),
 candidate_revision_ids bigint[] NOT NULL,
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE TABLE promotions.completed_loyalty_earnings (
 order_id bigint PRIMARY KEY REFERENCES promotions.completed_loyalty_terms(order_id),
 program_revision_id bigint REFERENCES promotions.loyalty_program_revisions(id),
 outcome text NOT NULL CHECK (outcome IN ('earned','no_program','overlap_review','currency_review','zero','range_review')),
 points bigint NOT NULL CHECK (points BETWEEN 0 AND 9007199254740991),
 entry_id bigint UNIQUE REFERENCES promotions.loyalty_entries(id),
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK ((outcome='earned' AND program_revision_id IS NOT NULL AND points>0 AND entry_id IS NOT NULL)
    OR (outcome<>'earned' AND points=0 AND entry_id IS NULL))
);

-- +goose StatementBegin
CREATE FUNCTION promotions.capture_completed_loyalty(target_order bigint) RETURNS void
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE o commerce.orders%ROWTYPE; econ record; candidates bigint[];
BEGIN
 SELECT * INTO o FROM commerce.orders WHERE id=target_order FOR UPDATE;
 IF NOT FOUND OR o.status<>'completed' THEN
  RAISE EXCEPTION 'completed order required' USING ERRCODE='22023';
 END IF;
 IF NOT EXISTS (SELECT FROM promotions.completed_loyalty_terms WHERE order_id=target_order) THEN
  -- Writers take exclusive locks on the same keys. Readers can proceed together.
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('promotions:loyalty-program:platform:0',0));
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('promotions:loyalty-program:store:'||o.store_id::text,0));
  SELECT subtotal_minor,discount_minor,total_minor,currency INTO STRICT econ
   FROM commerce.effective_order_economics WHERE order_id=target_order;
  IF econ.currency<>o.currency OR econ.subtotal_minor<0 OR econ.discount_minor<0
   OR econ.discount_minor>econ.subtotal_minor THEN
   RAISE EXCEPTION 'invalid completed goods economics' USING ERRCODE='22023';
  END IF;
  SELECT coalesce(array_agg(q.id ORDER BY q.id),ARRAY[]::bigint[]) INTO candidates
  FROM (
   SELECT DISTINCT ON (program_scope,coalesce(store_id,0)) *
   FROM promotions.loyalty_program_revisions
   WHERE (program_scope='platform' AND store_id IS NULL)
      OR (program_scope='store' AND store_id=o.store_id)
   ORDER BY program_scope,coalesce(store_id,0),revision DESC
  ) q WHERE q.active AND o.store_id=ANY(q.eligible_store_ids);
  INSERT INTO promotions.completed_loyalty_terms
   (order_id,payer_person_id,store_id,currency,goods_subtotal_minor,discount_minor,total_minor,candidate_revision_ids)
   VALUES(o.id,o.customer_person_id,o.store_id,o.currency,econ.subtotal_minor,econ.discount_minor,econ.total_minor,candidates);
 END IF;
 PERFORM promotions.award_completed_loyalty(target_order);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.capture_completed_loyalty(target_order bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION promotions.award_completed_loyalty(target_order bigint) RETURNS void
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE t promotions.completed_loyalty_terms%ROWTYPE; p promotions.loyalty_program_revisions%ROWTYPE;
 computed numeric; awarded jsonb; result text; selected_id bigint; entry bigint; pts bigint:=0; account_balance bigint;
BEGIN
 PERFORM id FROM commerce.orders WHERE id=target_order AND status='completed' FOR UPDATE;
 IF NOT FOUND THEN RETURN; END IF;
 SELECT * INTO t FROM promotions.completed_loyalty_terms WHERE order_id=target_order;
 -- Orders completed before installation have no captured terms and are not backfilled.
 IF NOT FOUND OR EXISTS (SELECT FROM promotions.completed_loyalty_earnings WHERE order_id=target_order)
  OR NOT coalesce(finance.has_verified_order_payment(target_order),false) THEN RETURN; END IF;
 IF cardinality(t.candidate_revision_ids)=0 THEN result:='no_program';
 ELSIF cardinality(t.candidate_revision_ids)>1 THEN result:='overlap_review';
 ELSE
  selected_id:=t.candidate_revision_ids[1];
  SELECT * INTO STRICT p FROM promotions.loyalty_program_revisions WHERE id=selected_id;
  IF p.currency<>t.currency THEN result:='currency_review';
  ELSE
   computed:=div((t.goods_subtotal_minor::numeric-t.discount_minor::numeric)*p.points_per_unit::numeric,
                 p.eligible_minor_per_unit::numeric);
   IF computed>9007199254740991 THEN result:='range_review';
   ELSIF computed=0 THEN result:='zero';
   ELSE
    PERFORM pg_advisory_xact_lock(hashtextextended('promotions:loyalty-account:'||
      p.program_scope||':'||coalesce(p.store_id,0)::text||':'||t.payer_person_id::text,0));
    SELECT points_balance INTO account_balance FROM promotions.loyalty_accounts
     WHERE program_scope=p.program_scope AND store_id IS NOT DISTINCT FROM p.store_id
       AND person_id=t.payer_person_id FOR UPDATE;
    IF coalesce(account_balance,0)::numeric+computed>9007199254740991 THEN result:='range_review';
    ELSE
     pts:=computed::bigint;
     awarded:=promotions.earn_loyalty_points(gen_random_uuid(),p.program_scope,p.store_id,
       t.payer_person_id,pts,p.funding_party,target_order);
     entry:=(awarded->'entry'->>'id')::bigint;
     result:='earned';
    END IF;
   END IF;
  END IF;
 END IF;
 INSERT INTO promotions.completed_loyalty_earnings(order_id,program_revision_id,outcome,points,entry_id)
 VALUES(target_order,selected_id,result,pts,entry);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.award_completed_loyalty(target_order bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION promotions.on_order_completed_loyalty() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 PERFORM promotions.capture_completed_loyalty(NEW.id);
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.on_order_completed_loyalty() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION promotions.on_order_settlement_loyalty() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE target_order bigint;
BEGIN
 SELECT reference_id INTO target_order FROM finance.journal_entries WHERE id=NEW.entry_id AND reference_type='order_settle';
 IF FOUND THEN PERFORM promotions.award_completed_loyalty(target_order); END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.on_order_settlement_loyalty() FROM PUBLIC;

-- Arbitrary point mutations cannot be invoked by the application runtime.
-- +goose StatementBegin
DO $$ BEGIN
 EXECUTE 'REVOKE ALL ON FUNCTION promotions.earn_loyalty_points(uuid,text,bigint,bigint,bigint,text,bigint) FROM scope_runtime;';
 EXECUTE 'REVOKE ALL ON FUNCTION promotions.reverse_loyalty_points(uuid,text,bigint,bigint,bigint,text,bigint) FROM scope_runtime;';
 EXECUTE 'REVOKE ALL ON FUNCTION promotions.redeem_loyalty_points(uuid,uuid,text,bigint,bigint,bigint,text,bigint) FROM scope_runtime;';
END $$;
-- +goose StatementEnd

-- A verified refund can consume only points still available. Any shortfall is
-- retained for Support and Finance without creating a negative balance or debt.
CREATE TABLE promotions.loyalty_refund_adjustments (
 refund_entry_id bigint PRIMARY KEY REFERENCES finance.journal_entries(id),
 order_id bigint NOT NULL REFERENCES promotions.completed_loyalty_earnings(order_id),
 refund_minor bigint NOT NULL CHECK (refund_minor>0),
 requested_points bigint NOT NULL CHECK (requested_points>=0),
 deducted_points bigint NOT NULL CHECK (deducted_points BETWEEN 0 AND requested_points),
 shortfall_points bigint NOT NULL CHECK (shortfall_points=requested_points-deducted_points),
 outcome text NOT NULL CHECK (outcome IN ('adjusted','shortfall_review','evidence_review')),
 entry_id bigint UNIQUE REFERENCES promotions.loyalty_entries(id),
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE INDEX loyalty_refund_adjustments_order_idx ON promotions.loyalty_refund_adjustments(order_id);

-- +goose StatementBegin
CREATE FUNCTION promotions.adjust_refunded_loyalty(target_refund bigint) RETURNS void
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE r finance.inspected_wallet_refunds%ROWTYPE; t promotions.completed_loyalty_terms%ROWTYPE;
 e promotions.completed_loyalty_earnings%ROWTYPE; p promotions.loyalty_program_revisions%ROWTYPE;
 a promotions.loyalty_accounts%ROWTYPE; prior numeric; remaining numeric; requested bigint:=0;
 deducted bigint:=0; adjustment_entry bigint; result text; reversal jsonb;
BEGIN
 SELECT * INTO r FROM finance.inspected_wallet_refunds WHERE refund_entry_id=target_refund;
 IF NOT FOUND THEN RETURN; END IF;
 PERFORM id FROM commerce.orders WHERE id=r.order_id FOR UPDATE;
 IF EXISTS (SELECT FROM promotions.loyalty_refund_adjustments WHERE refund_entry_id=target_refund) THEN RETURN; END IF;
 SELECT * INTO e FROM promotions.completed_loyalty_earnings WHERE order_id=r.order_id AND outcome='earned';
 IF NOT FOUND THEN RETURN; END IF;
 SELECT * INTO STRICT t FROM promotions.completed_loyalty_terms WHERE order_id=r.order_id;
 SELECT * INTO STRICT p FROM promotions.loyalty_program_revisions WHERE id=e.program_revision_id;
 SELECT coalesce(sum(refund_minor::numeric),0) INTO prior FROM promotions.loyalty_refund_adjustments WHERE order_id=r.order_id;
 remaining:=t.goods_subtotal_minor::numeric-t.discount_minor::numeric-prior;
 IF r.currency<>t.currency OR EXISTS(SELECT FROM promotions.loyalty_refund_adjustments
    WHERE order_id=r.order_id AND outcome='evidence_review')
  OR (r.reason='full_return_verified' AND (prior<>0 OR r.amount_minor<>t.total_minor))
  OR (r.reason<>'full_return_verified' AND
      (t.total_minor::numeric<>t.goods_subtotal_minor::numeric-t.discount_minor::numeric OR r.amount_minor>remaining))
 THEN
  result:='evidence_review';
 ELSE
  IF r.reason='full_return_verified' THEN
   -- A verified whole-order refund also returns any delivery or tip fees.
   -- Reverse the original goods-only award in full.
   requested:=e.points;
  ELSE
   -- Partial refunds currently require goods-only totals in Finance's verified
   -- candidate. Difference of cumulative entitlements preserves rounding.
   requested:=(div(remaining*p.points_per_unit::numeric,p.eligible_minor_per_unit::numeric)
       -div((remaining-r.amount_minor::numeric)*p.points_per_unit::numeric,p.eligible_minor_per_unit::numeric))::bigint;
  END IF;
  SELECT la.* INTO STRICT a FROM promotions.loyalty_accounts la
   JOIN promotions.loyalty_entries le ON le.account_id=la.id WHERE le.id=e.entry_id FOR UPDATE OF la;
  deducted:=least(requested,a.points_balance);
  IF deducted>0 THEN
   reversal:=promotions.reverse_loyalty_points(gen_random_uuid(),p.program_scope,p.store_id,
     t.payer_person_id,-deducted,p.funding_party,r.order_id);
   adjustment_entry:=(reversal->'entry'->>'id')::bigint;
  END IF;
  result:=CASE WHEN deducted<requested THEN 'shortfall_review' ELSE 'adjusted' END;
 END IF;
 INSERT INTO promotions.loyalty_refund_adjustments
  (refund_entry_id,order_id,refund_minor,requested_points,deducted_points,shortfall_points,outcome,entry_id)
 VALUES(r.refund_entry_id,r.order_id,r.amount_minor,requested,deducted,requested-deducted,result,adjustment_entry);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.adjust_refunded_loyalty(target_refund bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION promotions.on_inspected_loyalty_refund() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 PERFORM promotions.adjust_refunded_loyalty(NEW.refund_entry_id);
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.on_inspected_loyalty_refund() FROM PUBLIC;

-- Internal read model for an authorized Support/Finance review queue.
-- No runtime table or view access is granted. A scoped owner-authorized reader
-- must enforce access before exposing these records.
CREATE VIEW promotions.loyalty_review_queue AS
 SELECT t.order_id,t.store_id,t.payer_person_id,t.currency,t.goods_subtotal_minor,t.discount_minor,
  t.candidate_revision_ids,e.program_revision_id,e.outcome AS reason,
  NULL::bigint AS refund_entry_id,NULL::bigint AS refund_minor,
  NULL::bigint AS requested_points,NULL::bigint AS deducted_points,NULL::bigint AS shortfall_points,
  e.recorded_at
 FROM promotions.completed_loyalty_earnings e
 JOIN promotions.completed_loyalty_terms t USING(order_id)
 WHERE e.outcome IN ('overlap_review','currency_review','range_review')
 UNION ALL
 SELECT t.order_id,t.store_id,t.payer_person_id,t.currency,t.goods_subtotal_minor,t.discount_minor,
  t.candidate_revision_ids,e.program_revision_id,a.outcome,a.refund_entry_id,a.refund_minor,
  a.requested_points,a.deducted_points,a.shortfall_points,a.recorded_at
 FROM promotions.loyalty_refund_adjustments a
 JOIN promotions.completed_loyalty_earnings e USING(order_id)
 JOIN promotions.completed_loyalty_terms t USING(order_id)
 WHERE a.outcome IN ('shortfall_review','evidence_review');
REVOKE ALL ON TABLE promotions.loyalty_review_queue FROM PUBLIC;
