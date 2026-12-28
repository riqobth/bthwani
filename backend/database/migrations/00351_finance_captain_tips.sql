-- +goose Up
ALTER TABLE finance.journal_entries
 DROP CONSTRAINT journal_entries_reference_type_check,
 ADD CONSTRAINT journal_entries_reference_type_check CHECK (reference_type IN (
  'topup','order_hold','order_release','order_settle','cod_collect','cod_handover',
  'payout_hold','payout_release','payout_settle','captain_earn','order_refund','period_adjustment','captain_tip'
 ));

CREATE TABLE finance.captain_tips (
 entry_id bigint PRIMARY KEY REFERENCES finance.journal_entries(id),
 customer_id bigint NOT NULL REFERENCES identity.people(id),
 captain_id bigint NOT NULL REFERENCES fulfillment.captains(person_id),
 order_id bigint REFERENCES commerce.orders(id),
 ride_id bigint REFERENCES mobility.rides(id),
 request_id uuid NOT NULL,
 amount_minor bigint NOT NULL CHECK (amount_minor BETWEEN 1 AND 9007199254740991),
 currency text NOT NULL CHECK (currency ~ '^[A-Z]{3}$'),
 created_at timestamp with time zone NOT NULL DEFAULT clock_timestamp(),
 CHECK ((order_id IS NULL) <> (ride_id IS NULL)),
 UNIQUE(customer_id,request_id),
 UNIQUE(order_id),
 UNIQUE(ride_id)
);

-- +goose StatementBegin
CREATE FUNCTION finance.captain_tip_target(subject uuid, kind text, target bigint) RETURNS TABLE(customer_id bigint,captain_id bigint,currency text)
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint;
BEGIN
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 IF NOT FOUND OR target IS NULL OR target NOT BETWEEN 1 AND 9007199254740991 THEN RETURN; END IF;
 IF kind='delivery' THEN
  RETURN QUERY SELECT o.customer_person_id,d.captain_id,o.currency FROM commerce.orders o
   JOIN fulfillment.deliveries d ON d.order_id=o.id
   WHERE o.id=target AND o.customer_person_id=actor AND o.status='completed'
     AND d.stage='delivered' AND d.captain_id IS NOT NULL FOR SHARE OF o,d;
 ELSIF kind='ride' THEN
  RETURN QUERY SELECT r.customer_person_id,r.captain_person_id,r.fare_currency FROM mobility.rides r
   WHERE r.id=target AND r.customer_person_id=actor AND r.status='completed'
     AND r.captain_person_id IS NOT NULL AND r.fare_currency IS NOT NULL FOR SHARE OF r;
 END IF;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.captain_tip_target(subject uuid, kind text, target bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.captain_tip_context(subject uuid, kind text, target bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE t record; receipt jsonb;
BEGIN
 SELECT * INTO t FROM finance.captain_tip_target(subject,kind,target);
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT jsonb_build_object('id',entry_id,'amountMinor',amount_minor,'currency',currency,'createdAt',created_at)
 INTO receipt FROM finance.captain_tips
 WHERE customer_id=t.customer_id AND ((kind='delivery' AND order_id=target) OR (kind='ride' AND ride_id=target));
 RETURN jsonb_build_object('currency',t.currency,'tip',receipt);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.captain_tip_context(subject uuid, kind text, target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.captain_tip_context(subject uuid, kind text, target bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.give_captain_tip(subject uuid, kind text, target bigint, key uuid, amount bigint, curr text) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE t record; existing finance.captain_tips%ROWTYPE; src bigint; dst bigint; entry bigint; balance bigint;
BEGIN
 IF key IS NULL OR key='00000000-0000-0000-0000-000000000000'::uuid
  OR amount IS NULL OR amount NOT BETWEEN 1 AND 9007199254740991
  OR curr IS NULL OR curr !~ '^[A-Z]{3}$' THEN RETURN '400'::jsonb; END IF;
 SELECT * INTO t FROM finance.captain_tip_target(subject,kind,target);
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF curr IS DISTINCT FROM t.currency THEN RETURN '409'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('finance.captain_tip_request:'||t.customer_id::text||':'||key::text,0));
 PERFORM pg_advisory_xact_lock(hashtextextended('finance.captain_tip_target:'||kind||':'||target::text,0));
 SELECT * INTO existing FROM finance.captain_tips WHERE customer_id=t.customer_id AND request_id=key;
 IF FOUND THEN
  IF existing.amount_minor<>amount OR existing.currency<>curr OR
   (kind='delivery' AND existing.order_id IS DISTINCT FROM target) OR
   (kind='ride' AND existing.ride_id IS DISTINCT FROM target) THEN RETURN '409'::jsonb; END IF;
  RETURN finance.captain_tip_context(subject,kind,target);
 END IF;
 IF EXISTS (SELECT FROM finance.captain_tips WHERE
  (kind='delivery' AND order_id=target) OR (kind='ride' AND ride_id=target)) THEN RETURN '409'::jsonb; END IF;
 src:=finance.ensure_account('customer',t.customer_id,'available',curr);
 dst:=finance.ensure_account('captain',t.captain_id,'earned',curr);
 PERFORM id FROM finance.accounts WHERE id IN (src,dst) ORDER BY id FOR UPDATE;
 SELECT balance_minor INTO balance FROM finance.accounts WHERE id=src;
 IF balance<amount OR (SELECT balance_minor::numeric+amount FROM finance.accounts WHERE id=dst)>9007199254740991 THEN
  RETURN '409'::jsonb; END IF;
 entry:=finance.next_entry('captain_tip:'||kind||':'||target::text,'captain_tip',target,curr,amount);
 INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(entry,src,-amount),(entry,dst,amount);
 UPDATE finance.accounts SET balance_minor=balance_minor-amount WHERE id=src;
 UPDATE finance.accounts SET balance_minor=balance_minor+amount WHERE id=dst;
 INSERT INTO finance.captain_tips(entry_id,customer_id,captain_id,order_id,ride_id,request_id,amount_minor,currency)
 VALUES(entry,t.customer_id,t.captain_id,CASE WHEN kind='delivery' THEN target END,
  CASE WHEN kind='ride' THEN target END,key,amount,curr);
 RETURN finance.captain_tip_context(subject,kind,target);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.give_captain_tip(subject uuid, kind text, target bigint, key uuid, amount bigint, curr text) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.give_captain_tip(subject uuid, kind text, target bigint, key uuid, amount bigint, curr text) TO scope_runtime;
