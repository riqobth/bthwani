-- +goose Up
CREATE TABLE finance.shopping_payment_policies (
 revision bigint PRIMARY KEY CHECK (revision>0),
 initial_bps integer NOT NULL CHECK (initial_bps BETWEEN 1 AND 10000),
 published_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 published_by bigint REFERENCES identity.people(id)
);
INSERT INTO finance.shopping_payment_policies(revision,initial_bps) VALUES (1,8000);
CREATE TABLE finance.shopping_quote_terms (
 quote_id bigint PRIMARY KEY REFERENCES shopping.quotes(id),
 policy_revision bigint NOT NULL REFERENCES finance.shopping_payment_policies(revision),
 total_minor bigint NOT NULL CHECK (total_minor>0),
 initial_minor bigint NOT NULL CHECK (initial_minor>0 AND initial_minor<=total_minor)
);
CREATE TABLE finance.shopping_payments (
 request_id bigint NOT NULL REFERENCES shopping.requests(id),
 quote_id bigint NOT NULL REFERENCES finance.shopping_quote_terms(quote_id),
 stage text NOT NULL CHECK (stage IN ('initial','balance','refund','settlement')),
 amount_minor bigint NOT NULL CHECK (amount_minor>0),
 currency text NOT NULL,
 entry_id bigint NOT NULL UNIQUE REFERENCES finance.journal_entries(id),
 actor_id bigint NOT NULL REFERENCES identity.people(id),
 from_revision bigint NOT NULL,
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(request_id,quote_id,stage)
);
-- +goose StatementBegin
CREATE FUNCTION finance.capture_shopping_quote_terms() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog AS $$
DECLARE p finance.shopping_payment_policies; total bigint; first bigint;
BEGIN
 LOCK TABLE finance.shopping_payment_policies IN SHARE MODE;
 SELECT * INTO STRICT p FROM finance.shopping_payment_policies ORDER BY revision DESC LIMIT 1;
 total:=NEW.product_minor+NEW.international_ship_minor+NEW.duties_fees_minor+NEW.local_delivery_minor;
 first:=greatest(ceil(total::numeric*p.initial_bps/10000)::bigint,
   NEW.product_minor+NEW.international_ship_minor+NEW.duties_fees_minor);
 INSERT INTO finance.shopping_quote_terms VALUES(NEW.id,p.revision,total,first);
 RETURN NEW;
END $$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.capture_shopping_quote_terms() FROM PUBLIC;
CREATE TRIGGER capture_shopping_quote_terms AFTER INSERT ON shopping.quotes
 FOR EACH ROW EXECUTE FUNCTION finance.capture_shopping_quote_terms();
-- Existing quotes have no installment consent. Require full payment for them.
INSERT INTO finance.shopping_quote_terms
 SELECT id,1,product_minor+international_ship_minor+duties_fees_minor+local_delivery_minor,
 product_minor+international_ship_minor+duties_fees_minor+local_delivery_minor FROM shopping.quotes;

-- +goose StatementBegin
CREATE FUNCTION finance.shopping_post_payment(req bigint, quote bigint, stage_name text,
 amount bigint, curr text, actor bigint, revision bigint) RETURNS bigint
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog AS $$
DECLARE customer bigint; escrow bigint; balance bigint; target_balance bigint; entry bigint;
BEGIN
 SELECT customer_person_id INTO STRICT customer FROM shopping.requests WHERE id=req;
 customer:=finance.ensure_account('customer',customer,'available',curr);
 escrow:=finance.ensure_account('platform',0,'escrow',curr);
 PERFORM 1 FROM finance.accounts WHERE id IN (customer,escrow) ORDER BY id FOR UPDATE;
 SELECT balance_minor INTO balance FROM finance.accounts WHERE id=customer;
 SELECT balance_minor INTO target_balance FROM finance.accounts WHERE id=escrow;
 IF amount<1 OR balance<amount THEN RAISE EXCEPTION 'Insufficient wallet balance' USING ERRCODE='PT402'; END IF;
 IF target_balance::numeric+amount>9007199254740991 THEN RAISE EXCEPTION 'Escrow limit' USING ERRCODE='PT409'; END IF;
 entry:=finance.next_entry('shopping:'||req||':'||quote||':'||stage_name,'shopping_payment',req,curr,amount);
 INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(entry,customer,-amount),(entry,escrow,amount);
 UPDATE finance.accounts SET balance_minor=balance_minor-amount WHERE id=customer;
 UPDATE finance.accounts SET balance_minor=balance_minor+amount WHERE id=escrow;
 INSERT INTO finance.shopping_payments(request_id,quote_id,stage,amount_minor,currency,entry_id,actor_id,from_revision)
 VALUES(req,quote,stage_name,amount,curr,entry,actor,revision);
 RETURN entry;
END $$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.shopping_post_payment(bigint,bigint,text,bigint,text,bigint,bigint) FROM PUBLIC;

ALTER TABLE finance.journal_entries DROP CONSTRAINT journal_entries_reference_type_check;
ALTER TABLE finance.journal_entries ADD CONSTRAINT journal_entries_reference_type_check CHECK
 (reference_type IN ('topup','order_hold','order_release','order_settle','cod_collect','cod_handover',
 'payout_hold','payout_release','payout_settle','captain_earn','order_refund','period_adjustment','captain_tip','order_item_release',
 'gift_credit_issue','gift_credit_redeem','gift_credit_refund','platform_offer_settle','platform_offer_refund','shopping_payment','shopping_refund','shopping_settle'));

-- +goose StatementBegin
CREATE FUNCTION finance.accept_shopping_quote(subject uuid, req bigint, rev bigint, quote_rev bigint,
 mode text, amount bigint) RETURNS bigint
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog AS $$
DECLARE r shopping.requests; q shopping.quotes; t finance.shopping_quote_terms; p finance.shopping_payments;
 actor bigint; expected bigint; next_rev bigint;
BEGIN
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 IF actor IS NULL THEN RAISE EXCEPTION 'Customer required' USING ERRCODE='42501'; END IF;
 SELECT * INTO r FROM shopping.requests WHERE id=req AND customer_person_id=actor FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Request unavailable' USING ERRCODE='PT409'; END IF;
 SELECT * INTO q FROM shopping.quotes WHERE request_id=req AND revision=quote_rev;
 IF NOT FOUND THEN RAISE EXCEPTION 'Quote unavailable' USING ERRCODE='PT409'; END IF;
 SELECT * INTO STRICT t FROM finance.shopping_quote_terms WHERE quote_id=q.id;
 IF mode IS NULL OR mode NOT IN ('split','full') THEN RAISE EXCEPTION 'Invalid payment mode' USING ERRCODE='22023'; END IF;
 expected:=CASE WHEN mode='full' THEN t.total_minor ELSE t.initial_minor END;
 IF amount IS DISTINCT FROM expected THEN RAISE EXCEPTION 'Payment terms changed' USING ERRCODE='PT409'; END IF;
 SELECT * INTO p FROM finance.shopping_payments WHERE request_id=req AND quote_id=q.id AND stage='initial';
 IF FOUND THEN
  IF p.actor_id=actor AND p.from_revision=rev AND p.amount_minor=amount THEN RETURN rev+1; END IF;
  RAISE EXCEPTION 'Payment already recorded' USING ERRCODE='PT409';
 END IF;
 next_rev:=shopping.accept_quote(subject,req,rev,quote_rev);
 PERFORM finance.shopping_post_payment(req,q.id,'initial',expected,q.currency,actor,rev);
 RETURN next_rev;
END $$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.accept_shopping_quote(uuid,bigint,bigint,bigint,text,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.accept_shopping_quote(uuid,bigint,bigint,bigint,text,bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.pay_shopping_balance(subject uuid, req bigint, rev bigint, amount bigint) RETURNS bigint
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog AS $$
DECLARE r shopping.requests; q shopping.quotes; t finance.shopping_quote_terms; p finance.shopping_payments;
 actor bigint; paid bigint; remaining bigint;
BEGIN
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 IF actor IS NULL THEN RAISE EXCEPTION 'Customer required' USING ERRCODE='42501'; END IF;
 SELECT * INTO r FROM shopping.requests WHERE id=req AND customer_person_id=actor FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Request unavailable' USING ERRCODE='PT409'; END IF;
 SELECT * INTO q FROM shopping.quotes WHERE request_id=req AND revision=r.accepted_quote_revision;
 IF NOT FOUND THEN RAISE EXCEPTION 'Accepted quote required' USING ERRCODE='PT409'; END IF;
 SELECT * INTO STRICT t FROM finance.shopping_quote_terms WHERE quote_id=q.id;
 SELECT * INTO p FROM finance.shopping_payments WHERE request_id=req AND quote_id=q.id AND stage='balance';
 IF FOUND THEN
  IF p.actor_id=actor AND p.from_revision=rev AND p.amount_minor=amount THEN RETURN rev+1; END IF;
  RAISE EXCEPTION 'Balance already paid' USING ERRCODE='PT409';
 END IF;
 SELECT amount_minor INTO paid FROM finance.shopping_payments WHERE request_id=req AND quote_id=q.id AND stage='initial';
 remaining:=t.total_minor-coalesce(paid,0);
 IF r.state<>'received_hub' OR r.revision<>rev OR paid IS NULL OR remaining<=0 OR amount IS DISTINCT FROM remaining THEN
  RAISE EXCEPTION 'Balance not payable' USING ERRCODE='PT409'; END IF;
 PERFORM finance.shopping_post_payment(req,q.id,'balance',remaining,q.currency,actor,rev);
 UPDATE shopping.requests SET revision=revision+1,updated_at=clock_timestamp() WHERE id=req;
 RETURN rev+1;
END $$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.pay_shopping_balance(uuid,bigint,bigint,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.pay_shopping_balance(uuid,bigint,bigint,bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.shopping_paid(req bigint, quote_rev bigint) RETURNS bigint
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO pg_catalog AS $$
 SELECT coalesce(sum(p.amount_minor) FILTER(WHERE p.stage IN ('initial','balance')),0)::bigint
 FROM finance.shopping_payments p JOIN shopping.quotes q ON q.id=p.quote_id
 WHERE p.request_id=req AND q.revision=quote_rev
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.shopping_paid(bigint,bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.guard_shopping_payment() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog AS $$
DECLARE t finance.shopping_quote_terms; paid bigint;
BEGIN
 IF NEW.state IS NOT DISTINCT FROM OLD.state OR NEW.state NOT IN ('purchasing','grouped_assigned') THEN RETURN NEW; END IF;
 SELECT ft.* INTO t FROM finance.shopping_quote_terms ft JOIN shopping.quotes q ON q.id=ft.quote_id
 WHERE q.request_id=NEW.id AND q.revision=NEW.accepted_quote_revision;
 IF NOT FOUND THEN RAISE EXCEPTION 'Payment terms required' USING ERRCODE='PT409'; END IF;
 paid:=finance.shopping_paid(NEW.id,NEW.accepted_quote_revision);
 IF paid < (CASE WHEN NEW.state='purchasing' THEN t.initial_minor ELSE t.total_minor END) THEN
  RAISE EXCEPTION 'Required shopping payment missing' USING ERRCODE='PT409'; END IF;
 RETURN NEW;
END $$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.guard_shopping_payment() FROM PUBLIC;
CREATE TRIGGER guard_shopping_payment BEFORE UPDATE OF state ON shopping.requests
 FOR EACH ROW EXECUTE FUNCTION finance.guard_shopping_payment();

-- +goose StatementBegin
CREATE FUNCTION finance.refund_cancelled_shopping() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog AS $$
DECLARE p finance.shopping_payments; customer bigint; escrow bigint; entry bigint; balance bigint;
BEGIN
 IF NEW.state<>'cancelled' OR OLD.state='cancelled' THEN RETURN NEW; END IF;
 IF EXISTS(SELECT FROM shopping.purchase_attempts WHERE request_id=NEW.id AND status IN ('pending','unknown','confirmed'))
 THEN RAISE EXCEPTION 'Purchase must be resolved before refund' USING ERRCODE='PT409'; END IF;
 FOR p IN SELECT * FROM finance.shopping_payments WHERE request_id=NEW.id AND stage IN ('initial','balance') LOOP
  customer:=finance.ensure_account('customer',NEW.customer_person_id,'available',p.currency);
  escrow:=finance.ensure_account('platform',0,'escrow',p.currency);
  PERFORM 1 FROM finance.accounts WHERE id IN (customer,escrow) ORDER BY id FOR UPDATE;
  SELECT balance_minor INTO balance FROM finance.accounts WHERE id=escrow;
  IF balance<p.amount_minor THEN RAISE EXCEPTION 'Escrow unavailable' USING ERRCODE='PT409'; END IF;
  entry:=finance.next_entry('shopping:'||NEW.id||':'||p.quote_id||':refund:'||p.stage,'shopping_refund',NEW.id,p.currency,p.amount_minor);
  INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(entry,escrow,-p.amount_minor),(entry,customer,p.amount_minor);
  UPDATE finance.accounts SET balance_minor=balance_minor-p.amount_minor WHERE id=escrow;
  UPDATE finance.accounts SET balance_minor=balance_minor+p.amount_minor WHERE id=customer;
 END LOOP;
 RETURN NEW;
END $$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.refund_cancelled_shopping() FROM PUBLIC;
CREATE TRIGGER refund_cancelled_shopping AFTER UPDATE OF state ON shopping.requests
 FOR EACH ROW EXECUTE FUNCTION finance.refund_cancelled_shopping();

-- +goose StatementBegin
CREATE FUNCTION finance.guard_paid_shopping_quote() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog AS $$
BEGIN
 IF EXISTS(SELECT FROM finance.shopping_payments WHERE request_id=NEW.request_id AND stage IN ('initial','balance'))
 THEN RAISE EXCEPTION 'Paid quote cannot be replaced' USING ERRCODE='PT409'; END IF;
 RETURN NEW;
END $$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.guard_paid_shopping_quote() FROM PUBLIC;
CREATE TRIGGER guard_paid_shopping_quote BEFORE INSERT ON shopping.quotes
 FOR EACH ROW EXECUTE FUNCTION finance.guard_paid_shopping_quote();

CREATE OR REPLACE VIEW shopping.request_projection AS
 SELECT id,
    product_url,
    options_text,
    quantity,
    state,
    accepted_quote_revision,
    revision,
    created_at,
    updated_at,
    ( SELECT jsonb_build_object('revision', q.revision, 'currency', q.currency, 'productMinor', q.product_minor, 'internationalShipMinor', q.international_ship_minor, 'dutiesFeesMinor', q.duties_fees_minor, 'localDeliveryMinor', q.local_delivery_minor, 'expiresAt', q.expires_at, 'estimatedDeliveryAt', q.estimated_delivery_at, 'initialMinor', t.initial_minor, 'paidMinor', finance.shopping_paid(r.id,q.revision)) AS jsonb_build_object
           FROM shopping.quotes q JOIN finance.shopping_quote_terms t ON t.quote_id=q.id
          WHERE (q.request_id = r.id)
          ORDER BY q.revision DESC
         LIMIT 1) AS quote,
    ( SELECT jsonb_build_object('serviceAreaId', d.service_area_id, 'serviceAreaName', d.service_area_name, 'cityId', d.city_id, 'cityName', d.city_name) AS jsonb_build_object
           FROM shopping.delivery_destinations d
          WHERE (d.request_id = r.id)) AS destination
   FROM shopping.requests r;


CREATE TABLE finance.shopping_policy_publishers (
 person_id bigint PRIMARY KEY REFERENCES identity.people(id), enabled boolean NOT NULL DEFAULT false
);
ALTER TABLE finance.shopping_payment_policies ADD COLUMN request_id uuid UNIQUE;
-- +goose StatementBegin
CREATE FUNCTION finance.shopping_policy(subject uuid) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog AS $$
DECLARE actor bigint; allowed boolean; p finance.shopping_payment_policies;
BEGIN
 SELECT o.person_id INTO actor FROM identity.identity_links l JOIN operators.operators o
 ON o.person_id=l.person_id AND o.state='active' WHERE l.provider_subject=subject;
 IF NOT FOUND THEN RAISE EXCEPTION 'Operator required' USING ERRCODE='42501'; END IF;
 SELECT * INTO STRICT p FROM finance.shopping_payment_policies ORDER BY revision DESC LIMIT 1;
 SELECT EXISTS(SELECT FROM finance.shopping_policy_publishers WHERE person_id=actor AND enabled) INTO allowed;
 RETURN jsonb_build_object('revision',p.revision,'initialBps',p.initial_bps,'canPublish',allowed);
END $$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.shopping_policy(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.shopping_policy(uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.publish_shopping_policy(subject uuid, expected bigint, bps integer, key uuid)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog AS $$
DECLARE actor bigint; p finance.shopping_payment_policies;
BEGIN
 SELECT o.person_id INTO actor FROM identity.identity_links l JOIN operators.operators o
 ON o.person_id=l.person_id AND o.state='active' JOIN finance.shopping_policy_publishers g
 ON g.person_id=o.person_id AND g.enabled WHERE l.provider_subject=subject FOR SHARE OF l,o,g;
 IF NOT FOUND THEN RAISE EXCEPTION 'Policy publication denied' USING ERRCODE='42501'; END IF;
 IF bps IS NULL OR bps NOT BETWEEN 1 AND 10000 OR key IS NULL OR key='00000000-0000-0000-0000-000000000000'
 THEN RAISE EXCEPTION 'Invalid policy' USING ERRCODE='22023'; END IF;
 LOCK TABLE finance.shopping_payment_policies IN SHARE ROW EXCLUSIVE MODE;
 SELECT * INTO p FROM finance.shopping_payment_policies WHERE request_id=key;
 IF FOUND THEN
  IF p.published_by<>actor OR p.revision<>expected+1 OR p.initial_bps<>bps THEN
   RAISE EXCEPTION 'Policy request changed' USING ERRCODE='PT409'; END IF;
 ELSE
  SELECT * INTO STRICT p FROM finance.shopping_payment_policies ORDER BY revision DESC LIMIT 1;
  IF p.revision IS DISTINCT FROM expected OR expected>=9007199254740991 THEN
   RAISE EXCEPTION 'Policy changed' USING ERRCODE='PT409'; END IF;
  INSERT INTO finance.shopping_payment_policies(revision,initial_bps,published_by,request_id)
  VALUES(expected+1,bps,actor,key) RETURNING * INTO p;
 END IF;
 RETURN jsonb_build_object('revision',p.revision,'initialBps',p.initial_bps,'canPublish',true);
END $$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.publish_shopping_policy(uuid,bigint,integer,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.publish_shopping_policy(uuid,bigint,integer,uuid) TO scope_runtime;

CREATE TABLE finance.shopping_settlement_approvers (
 person_id bigint PRIMARY KEY REFERENCES identity.people(id), enabled boolean NOT NULL DEFAULT false
);
CREATE TABLE finance.shopping_settlements (
 evidence_id bigint PRIMARY KEY REFERENCES fulfillment.shopping_group_events(id),
 request_id bigint NOT NULL UNIQUE REFERENCES shopping.requests(id),
 entry_id bigint NOT NULL UNIQUE REFERENCES finance.journal_entries(id),
 actor_id bigint NOT NULL REFERENCES identity.people(id),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
-- +goose StatementBegin
CREATE FUNCTION finance.clear_shopping_delivery(subject uuid, evidence_id bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog AS $$
DECLARE actor bigint; evidence jsonb; req bigint; q bigint; total bigint; curr text;
 escrow bigint; clearing bigint; balance bigint; dest_balance bigint; entry bigint; prior finance.shopping_settlements;
BEGIN
 SELECT o.person_id INTO actor FROM identity.identity_links l JOIN operators.operators o
 ON o.person_id=l.person_id AND o.state='active' JOIN finance.shopping_settlement_approvers a
 ON a.person_id=o.person_id AND a.enabled WHERE l.provider_subject=subject FOR SHARE OF l,o,a;
 IF NOT FOUND THEN RAISE EXCEPTION 'Settlement permission required' USING ERRCODE='42501'; END IF;
 evidence:=shopping.finance_custody_evidence(evidence_id);
 IF evidence IS NULL OR evidence->>'outcome'<>'delivered' THEN
  RAISE EXCEPTION 'Verified delivery required' USING ERRCODE='PT409'; END IF;
 req:=(evidence->>'requestId')::bigint; q:=(evidence->>'quoteRevision')::bigint;
 PERFORM 1 FROM shopping.requests WHERE id=req FOR UPDATE;
 SELECT * INTO prior FROM finance.shopping_settlements s WHERE s.request_id=req;
 IF FOUND THEN
  IF prior.evidence_id<>clear_shopping_delivery.evidence_id THEN
   RAISE EXCEPTION 'Different settlement evidence' USING ERRCODE='PT409'; END IF;
  RETURN jsonb_build_object('evidenceId',prior.evidence_id,'entryId',prior.entry_id);
 END IF;
 SELECT t.total_minor,qq.currency INTO STRICT total,curr FROM finance.shopping_quote_terms t
 JOIN shopping.quotes qq ON qq.id=t.quote_id WHERE qq.request_id=req AND qq.revision=q;
 IF finance.shopping_paid(req,q)<>total THEN RAISE EXCEPTION 'Full payment required' USING ERRCODE='PT409'; END IF;
 escrow:=finance.ensure_account('platform',0,'escrow',curr);
 clearing:=finance.ensure_account('platform',0,'clearing',curr);
 PERFORM 1 FROM finance.accounts WHERE id IN (escrow,clearing) ORDER BY id FOR UPDATE;
 SELECT balance_minor INTO balance FROM finance.accounts WHERE id=escrow;
 SELECT balance_minor INTO dest_balance FROM finance.accounts WHERE id=clearing;
 IF balance<total OR dest_balance::numeric+total>9007199254740991 THEN
  RAISE EXCEPTION 'Settlement balance unavailable' USING ERRCODE='PT409'; END IF;
 entry:=finance.next_entry('shopping:'||req||':settle','shopping_settle',req,curr,total);
 INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(entry,escrow,-total),(entry,clearing,total);
 UPDATE finance.accounts SET balance_minor=balance_minor-total WHERE id=escrow;
 UPDATE finance.accounts SET balance_minor=balance_minor+total WHERE id=clearing;
 INSERT INTO finance.shopping_settlements(evidence_id,request_id,entry_id,actor_id)
 VALUES(clear_shopping_delivery.evidence_id,req,entry,actor);
 RETURN jsonb_build_object('evidenceId',evidence_id,'entryId',entry);
END $$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.clear_shopping_delivery(uuid,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.clear_shopping_delivery(uuid,bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION shopping.finance_custody_evidence(target_event bigint) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    SET "TimeZone" TO 'UTC'
    AS $$
 SELECT jsonb_build_object(
   'evidenceId',ev.id,'requestId',r.id,'groupId',i.group_id,'itemRevision',i.revision,
   'outcome',i.state,'occurredAt',CASE WHEN i.state='delivered' THEN proof.confirmed_at ELSE ev.recorded_at END,
   'quoteRevision',q.revision,'currency',q.currency,'productMinor',q.product_minor,
   'internationalShipMinor',q.international_ship_minor,'dutiesFeesMinor',q.duties_fees_minor,
   'localDeliveryMinor',q.local_delivery_minor,'purchaseAttemptId',p.id,'hubReceiptId',h.id,
   'settlementState',CASE WHEN i.state='delivered' AND EXISTS(SELECT FROM finance.shopping_settlements s WHERE s.evidence_id=ev.id) THEN 'clearing_recorded' WHEN i.state='delivered' THEN 'policy_required' ELSE 'not_delivered' END)
 FROM fulfillment.shopping_group_events ev
 JOIN fulfillment.shopping_group_items i ON i.group_id=ev.group_id AND i.request_id=ev.request_id
 JOIN shopping.requests r ON r.id=i.request_id
 JOIN shopping.quotes q ON q.request_id=r.id AND q.revision=r.accepted_quote_revision AND q.accepted_at IS NOT NULL
 JOIN shopping.hub_receipts h ON h.request_id=r.id
 JOIN shopping.confirmed_hub_purchases p ON p.request_id=r.id AND p.id=h.purchase_attempt_id
 LEFT JOIN fulfillment.shopping_group_proofs proof ON proof.group_id=i.group_id AND proof.request_id=r.id
 WHERE ev.id=target_event AND (
   (ev.action='confirm_delivery' AND i.state='delivered' AND r.state='delivered' AND proof.confirmed_at IS NOT NULL
     AND proof.confirmed_by=r.customer_person_id)
   OR (ev.action='receive_return' AND i.state='returned' AND ev.condition_note IS NOT NULL))
   AND q.product_minor::numeric+q.international_ship_minor+q.duties_fees_minor+q.local_delivery_minor
       BETWEEN 1 AND 9007199254740991;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION shopping.finance_custody_evidence(bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.list_operator_shopping_evidence_filtered(subject uuid, before_id bigint, policy_only boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result jsonb; next_id bigint;
BEGIN
 PERFORM 1 FROM identity.identity_links l
 JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active'
 WHERE l.provider_subject=subject FOR SHARE OF l,o;
 IF NOT FOUND THEN RAISE EXCEPTION 'Finance access denied' USING ERRCODE='42501'; END IF;
 IF policy_only IS NULL OR (before_id IS NOT NULL AND (before_id<1 OR before_id>9007199254740991)) THEN
  RAISE EXCEPTION 'Invalid evidence filter or cursor' USING ERRCODE='22023'; END IF;
 WITH candidates AS (
  SELECT e.id,shopping.finance_custody_evidence(e.id) AS evidence
  FROM fulfillment.shopping_group_events e
  WHERE e.action IN ('confirm_delivery','receive_return') AND (before_id IS NULL OR e.id<before_id)
    AND (NOT policy_only OR e.action='confirm_delivery')
 ), page AS (
  SELECT id,evidence,row_number() OVER (ORDER BY id DESC) AS n
  FROM candidates WHERE evidence IS NOT NULL AND (NOT policy_only OR evidence->>'settlementState'='policy_required') ORDER BY id DESC LIMIT 51
 )
 SELECT coalesce(jsonb_agg(evidence ORDER BY id DESC) FILTER (WHERE n<=50),'[]'::jsonb),
  CASE WHEN count(*)>50 THEN min(id) FILTER (WHERE n<=50) END
 INTO result,next_id FROM page;
 RETURN jsonb_build_object('items',result,'next',next_id);
END;
$$;
-- +goose StatementEnd

-- Group offers must only contain fully paid requests.
-- +goose StatementBegin
CREATE FUNCTION finance.guard_shopping_group_payment() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog AS $$
DECLARE r shopping.requests; t finance.shopping_quote_terms;
BEGIN
 SELECT * INTO STRICT r FROM shopping.requests WHERE id=NEW.request_id FOR UPDATE;
 SELECT ft.* INTO t FROM finance.shopping_quote_terms ft JOIN shopping.quotes q ON q.id=ft.quote_id
 WHERE q.request_id=r.id AND q.revision=r.accepted_quote_revision;
 IF NOT FOUND OR finance.shopping_paid(r.id,r.accepted_quote_revision)<>t.total_minor THEN
  RAISE EXCEPTION 'Full payment required for grouping' USING ERRCODE='PT409'; END IF;
 RETURN NEW;
END $$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.guard_shopping_group_payment() FROM PUBLIC;
CREATE TRIGGER guard_shopping_group_payment BEFORE INSERT ON fulfillment.shopping_group_items
 FOR EACH ROW EXECUTE FUNCTION finance.guard_shopping_group_payment();

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION fulfillment.list_group_ready_requests(subject uuid, before_id bigint DEFAULT NULL::bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result jsonb; next_id bigint;
BEGIN
 PERFORM fulfillment.lock_group_actor(subject,'group_assign');
 IF before_id IS NOT NULL AND before_id<1 THEN RAISE EXCEPTION 'Invalid cursor' USING ERRCODE='22023'; END IF;
 WITH page AS (
  SELECT r.id,r.revision,r.product_url,r.options_text,r.quantity,d.service_area_name,
   row_number() OVER (ORDER BY r.id DESC) n
  FROM shopping.requests r JOIN shopping.delivery_destinations d ON d.request_id=r.id
  JOIN geography.service_areas a ON a.id=d.service_area_id AND a.city_id=d.city_id AND a.active
  JOIN geography.cities c ON c.id=d.city_id AND c.active
  JOIN shopping.hub_receipts h ON h.request_id=r.id
  JOIN shopping.confirmed_hub_purchases p ON p.id=h.purchase_attempt_id AND p.request_id=r.id
  WHERE r.state='received_hub' AND (before_id IS NULL OR r.id<before_id)
   AND EXISTS(SELECT FROM shopping.quotes q JOIN finance.shopping_quote_terms t ON t.quote_id=q.id
     WHERE q.request_id=r.id AND q.revision=r.accepted_quote_revision
       AND finance.shopping_paid(r.id,q.revision)=t.total_minor)
   AND NOT EXISTS (SELECT FROM fulfillment.shopping_group_items i WHERE i.request_id=r.id
    AND i.state IN ('offered','at_hub','release_pending','in_transit','return_pending'))
  ORDER BY r.id DESC LIMIT 51
 )
 SELECT coalesce(jsonb_agg(jsonb_build_object('id',id,'revision',revision,'productUrl',product_url,
  'optionsText',options_text,'quantity',quantity,'serviceArea',service_area_name) ORDER BY id DESC)
  FILTER (WHERE n<=50),'[]'::jsonb), CASE WHEN count(*)>50 THEN min(id) FILTER (WHERE n<=50) END
 INTO result,next_id FROM page;
 RETURN jsonb_build_object('items',result,'next',next_id);
END;
$$;
-- +goose StatementEnd
