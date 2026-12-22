-- +goose Up
-- Shared synthetic payout lifecycle with role-specific beneficiary evidence.
ALTER TABLE finance.synthetic_merchant_payout_reviews RENAME TO synthetic_payout_reviews;
ALTER TABLE finance.synthetic_merchant_payout_results RENAME TO synthetic_payout_results;

-- Preserve the merchant-only evidence names for existing diagnostics.
CREATE VIEW finance.synthetic_merchant_payout_reviews AS
  SELECT r.* FROM finance.synthetic_payout_reviews r
  JOIN finance.synthetic_merchant_payouts p USING(request_id);
CREATE VIEW finance.synthetic_merchant_payout_results AS
  SELECT r.* FROM finance.synthetic_payout_results r
  JOIN finance.synthetic_merchant_payouts p USING(request_id);
REVOKE ALL ON finance.synthetic_merchant_payout_reviews,finance.synthetic_merchant_payout_results FROM PUBLIC,scope_runtime;

CREATE TABLE finance.synthetic_payout_identities (
  request_id uuid PRIMARY KEY CHECK(request_id<>'00000000-0000-0000-0000-000000000000'),
  role text NOT NULL CHECK(role IN ('merchant','captain'))
);
INSERT INTO finance.synthetic_payout_identities SELECT request_id,'merchant' FROM finance.synthetic_merchant_payouts;
INSERT INTO finance.synthetic_payout_identities SELECT request_id,'merchant' FROM finance.synthetic_merchant_payout_cancellations;
ALTER TABLE finance.synthetic_payout_reviews DROP CONSTRAINT synthetic_merchant_payout_reviews_request_id_fkey;
ALTER TABLE finance.synthetic_payout_results DROP CONSTRAINT synthetic_merchant_payout_results_request_id_fkey;
ALTER TABLE finance.synthetic_payout_reviews ADD FOREIGN KEY(request_id) REFERENCES finance.synthetic_payout_identities(request_id);
ALTER TABLE finance.synthetic_payout_results ADD FOREIGN KEY(request_id) REFERENCES finance.synthetic_payout_identities(request_id);

CREATE TABLE finance.synthetic_captain_payouts (
  request_id uuid PRIMARY KEY REFERENCES finance.synthetic_payout_identities(request_id),
  owner_subject uuid NOT NULL,
  person_id bigint NOT NULL REFERENCES fulfillment.captains(person_id),
  provider text NOT NULL CHECK(provider IN ('synthetic-a','synthetic-b')),
  wallet_ref uuid NOT NULL,
  binding_version bigint NOT NULL,
  currency text NOT NULL CHECK(currency ~ '^[A-Z]{3}$'),
  amount bigint NOT NULL CHECK(amount BETWEEN 1 AND 9007199254740991),
  hold_entry_id bigint NOT NULL UNIQUE REFERENCES finance.journal_entries(id),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  FOREIGN KEY(person_id,provider,binding_version)
    REFERENCES finance.synthetic_captain_wallet_versions(person_id,provider,version),
  FOREIGN KEY(provider,wallet_ref,person_id)
    REFERENCES finance.synthetic_captain_wallet_bindings(provider,wallet_ref,person_id)
);
CREATE TABLE finance.synthetic_captain_payout_cancellations (
  request_id uuid PRIMARY KEY REFERENCES finance.synthetic_payout_identities(request_id),
  owner_subject uuid NOT NULL,
  person_id bigint NOT NULL REFERENCES fulfillment.captains(person_id),
  canceled_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE TRIGGER preserve_captain_payout BEFORE UPDATE OR DELETE ON finance.synthetic_captain_payouts
  FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();
CREATE TRIGGER preserve_captain_payout_cancellation BEFORE UPDATE OR DELETE ON finance.synthetic_captain_payout_cancellations
  FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();
CREATE TRIGGER preserve_payout_identity BEFORE UPDATE OR DELETE ON finance.synthetic_payout_identities
  FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();
REVOKE ALL ON finance.synthetic_payout_identities,finance.synthetic_captain_payouts,
  finance.synthetic_captain_payout_cancellations,finance.synthetic_payout_reviews,finance.synthetic_payout_results
  FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.register_payout_identity() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
  INSERT INTO finance.synthetic_payout_identities(request_id,role) VALUES(NEW.request_id,TG_ARGV[0]);
  RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.register_payout_identity() FROM PUBLIC,scope_runtime;
CREATE TRIGGER register_merchant_payout BEFORE INSERT ON finance.synthetic_merchant_payouts
  FOR EACH ROW EXECUTE FUNCTION finance.register_payout_identity('merchant');
CREATE TRIGGER register_merchant_payout_cancel BEFORE INSERT ON finance.synthetic_merchant_payout_cancellations
  FOR EACH ROW EXECUTE FUNCTION finance.register_payout_identity('merchant');
CREATE TRIGGER register_captain_payout BEFORE INSERT ON finance.synthetic_captain_payouts
  FOR EACH ROW EXECUTE FUNCTION finance.register_payout_identity('captain');
CREATE TRIGGER register_captain_payout_cancel BEFORE INSERT ON finance.synthetic_captain_payout_cancellations
  FOR EACH ROW EXECUTE FUNCTION finance.register_payout_identity('captain');

-- Capacity includes payout escrow to guarantee that a later release can
-- restore earned rights even after concurrent funding. COD uses earned only.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.track_captain_coverage_total() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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

-- +goose StatementBegin
CREATE FUNCTION finance.payout_post(request_id uuid,role text,owner_id bigint,currency text,amount bigint,phase text)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE src bigint; dst bigint; entry bigint; balance bigint; dest_balance bigint; source_kind text;
BEGIN
  IF $2 NOT IN ('merchant','captain') OR $2 IS NULL OR $3 IS NULL OR $3<1
     OR $5 IS NULL OR $5 NOT BETWEEN 1 AND 9007199254740991 THEN
    RAISE EXCEPTION 'invalid payout posting' USING ERRCODE='22023'; END IF;
  source_kind:=CASE WHEN $2='captain' THEN 'earned' ELSE 'available' END;
  IF $6='hold' THEN
    src:=finance.ensure_account($2,$3,source_kind,$4);
    dst:=finance.ensure_account($2,$3,'payout_escrow',$4);
  ELSIF $6='release' THEN
    src:=finance.ensure_account($2,$3,'payout_escrow',$4);
    dst:=finance.ensure_account($2,$3,source_kind,$4);
  ELSIF $6='settle' THEN
    src:=finance.ensure_account($2,$3,'payout_escrow',$4);
    dst:=finance.ensure_account('platform',0,'clearing',$4);
  ELSE RAISE EXCEPTION 'invalid payout phase' USING ERRCODE='22023'; END IF;
  PERFORM id FROM finance.accounts WHERE id IN (src,dst) ORDER BY id FOR UPDATE;
  SELECT balance_minor INTO balance FROM finance.accounts WHERE id=src;
  SELECT balance_minor INTO dest_balance FROM finance.accounts WHERE id=dst;
  IF $2='captain' AND $6='hold' THEN balance:=balance-finance.cod_reserved_minor(src); END IF;
  IF balance<$5 THEN RAISE EXCEPTION 'insufficient payout balance' USING ERRCODE='23505'; END IF;
  IF dest_balance::numeric+$5>9007199254740991 THEN
    RAISE EXCEPTION 'payout balance exceeds supported range' USING ERRCODE='22003'; END IF;
  entry:=finance.next_entry('synthetic_payout:'||$1::text||':'||$6,'payout_'||$6,$3,$4,$5);
  INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(entry,src,-$5),(entry,dst,$5);
  UPDATE finance.accounts SET balance_minor=balance_minor-$5 WHERE id=src;
  UPDATE finance.accounts SET balance_minor=balance_minor+$5 WHERE id=dst;
  RETURN entry;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.payout_post(uuid,text,bigint,text,bigint,text) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.synthetic_payout_post(request_id uuid,merchant_id bigint,currency text,amount bigint,phase text)
RETURNS bigint LANGUAGE sql SECURITY DEFINER SET search_path=pg_catalog AS $$
  SELECT finance.payout_post($1,'merchant',$2,$3,$4,$5);
$$;
-- +goose StatementEnd

CREATE VIEW finance.synthetic_all_payouts AS
 SELECT p.request_id,p.owner_subject,'merchant'::text AS role,p.merchant_id,NULL::bigint AS captain_id,
   p.person_id,p.provider,p.wallet_ref,p.binding_version,p.currency,p.amount,p.hold_entry_id,p.created_at
 FROM finance.synthetic_merchant_payouts p
 UNION ALL
 SELECT p.request_id,p.owner_subject,'captain'::text,NULL::bigint,p.person_id,
   p.person_id,p.provider,p.wallet_ref,p.binding_version,p.currency,p.amount,p.hold_entry_id,p.created_at
 FROM finance.synthetic_captain_payouts p;
CREATE VIEW finance.synthetic_all_payout_receipts AS
 SELECT p.*,r.decision,r.reason,r.reviewed_at,coalesce(t.status,r.decision,'pending') AS status,
   coalesce(t.settlement_entry_id,r.release_entry_id) AS settlement_entry_id
 FROM finance.synthetic_all_payouts p
 LEFT JOIN finance.synthetic_payout_reviews r USING(request_id)
 LEFT JOIN finance.synthetic_payout_results t ON t.request_id=p.request_id AND t.status IN ('confirmed','failed');
REVOKE ALL ON finance.synthetic_all_payouts,finance.synthetic_all_payout_receipts FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.synthetic_payout_json(target uuid) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT jsonb_build_object('requestId',p.request_id,'personId',p.person_id,
   'provider',p.provider,'walletReference',p.wallet_ref,'bindingVersion',p.binding_version,
   'currency',p.currency,'amountMinor',p.amount,'status',p.status,'reason',coalesce(p.reason,''),
   'holdEntryId',p.hold_entry_id,'settlementEntryId',p.settlement_entry_id,'reviewedAt',p.reviewed_at)
   || CASE WHEN p.role='merchant' THEN jsonb_build_object('merchantId',p.merchant_id)
           ELSE jsonb_build_object('captainId',p.captain_id) END
 FROM finance.synthetic_all_payout_receipts p WHERE p.request_id=$1;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.request_captain_synthetic_payout(subject uuid,request_id uuid,provider text,currency text,
 amount bigint,binding_version bigint) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; prior finance.synthetic_captain_payouts%ROWTYPE;
  canceled finance.synthetic_captain_payout_cancellations%ROWTYPE; v bigint; wallet uuid; entry bigint;
BEGIN
  IF $2 IS NULL OR $2='00000000-0000-0000-0000-000000000000' OR $3 IS NULL
     OR $3 NOT IN ('synthetic-a','synthetic-b') OR $4 IS NULL OR $4 !~ '^[A-Z]{3}$'
     OR $5 IS NULL OR $5 NOT BETWEEN 1 AND 9007199254740991 OR $6 IS NULL OR $6 NOT BETWEEN 0 AND 9007199254740991
  THEN RAISE EXCEPTION 'invalid payout request' USING ERRCODE='22023'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('finance:synthetic-payout:'||$2::text,0));
  actor:=finance.synthetic_captain_wallet_actor($1,true);
  SELECT * INTO prior FROM finance.synthetic_captain_payouts p WHERE p.request_id=$2;
  IF FOUND THEN
    IF prior.owner_subject<>$1 OR prior.person_id<>actor THEN
      RAISE EXCEPTION 'payout request unavailable' USING ERRCODE='42501'; END IF;
    IF prior.provider<>$3 OR prior.currency<>$4 OR prior.amount<>$5 OR prior.binding_version<>$6 THEN
      RAISE EXCEPTION 'conflicting payout request' USING ERRCODE='23505'; END IF;
    RETURN finance.synthetic_payout_json($2);
  END IF;
  SELECT * INTO canceled FROM finance.synthetic_captain_payout_cancellations c WHERE c.request_id=$2;
  IF FOUND THEN
    IF canceled.owner_subject<>$1 OR canceled.person_id<>actor THEN
      RAISE EXCEPTION 'payout request unavailable' USING ERRCODE='42501'; END IF;
    RAISE EXCEPTION 'payout request canceled' USING ERRCODE='23505';
  END IF;
  IF EXISTS(SELECT FROM finance.synthetic_payout_identities i WHERE i.request_id=$2) THEN
    RAISE EXCEPTION 'payout request unavailable' USING ERRCODE='42501'; END IF;
  SELECT w.version,w.wallet_ref INTO v,wallet FROM finance.synthetic_captain_wallet_versions w
    WHERE w.person_id=actor AND w.provider=$3 ORDER BY w.version DESC LIMIT 1;
  IF NOT FOUND THEN RAISE EXCEPTION 'approved captain wallet required' USING ERRCODE='22023'; END IF;
  IF v<>$6 THEN RAISE EXCEPTION 'captain wallet version changed' USING ERRCODE='23505'; END IF;
  entry:=finance.payout_post($2,'captain',actor,$4,$5,'hold');
  INSERT INTO finance.synthetic_captain_payouts(request_id,owner_subject,person_id,provider,wallet_ref,
    binding_version,currency,amount,hold_entry_id) VALUES($2,$1,actor,$3,wallet,v,$4,$5,entry);
  RETURN finance.synthetic_payout_json($2);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.request_captain_synthetic_payout(uuid,uuid,text,text,bigint,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.request_captain_synthetic_payout(uuid,uuid,text,text,bigint,bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.cancel_captain_synthetic_payout(subject uuid,request_id uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; p finance.synthetic_captain_payouts%ROWTYPE; c finance.synthetic_captain_payout_cancellations%ROWTYPE;
BEGIN
  IF $2 IS NULL OR $2='00000000-0000-0000-0000-000000000000' THEN
    RAISE EXCEPTION 'invalid payout request' USING ERRCODE='22023'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('finance:synthetic-payout:'||$2::text,0));
  actor:=finance.synthetic_captain_wallet_actor($1,true);
  SELECT * INTO p FROM finance.synthetic_captain_payouts x WHERE x.request_id=$2;
  IF FOUND THEN
    IF p.owner_subject<>$1 OR p.person_id<>actor THEN RAISE EXCEPTION 'payout request unavailable' USING ERRCODE='42501'; END IF;
    RETURN finance.synthetic_payout_json($2);
  END IF;
  SELECT * INTO c FROM finance.synthetic_captain_payout_cancellations x WHERE x.request_id=$2;
  IF FOUND THEN
    IF c.owner_subject<>$1 OR c.person_id<>actor THEN RAISE EXCEPTION 'payout request unavailable' USING ERRCODE='42501'; END IF;
    RETURN 'null'::jsonb;
  END IF;
  IF EXISTS(SELECT FROM finance.synthetic_payout_identities i WHERE i.request_id=$2) THEN
    RAISE EXCEPTION 'payout request unavailable' USING ERRCODE='42501'; END IF;
  INSERT INTO finance.synthetic_captain_payout_cancellations(request_id,owner_subject,person_id) VALUES($2,$1,actor);
  RETURN 'null'::jsonb;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.cancel_captain_synthetic_payout(uuid,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.cancel_captain_synthetic_payout(uuid,uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.captain_synthetic_payout_destinations(subject uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; result jsonb;
BEGIN
  actor:=finance.synthetic_captain_wallet_actor($1,false);
  SELECT coalesce(jsonb_agg(jsonb_build_object('provider',v.provider,'walletReference',v.wallet_ref,
    'bindingVersion',v.version) ORDER BY v.provider),'[]'::jsonb) INTO result FROM (
    SELECT DISTINCT ON (w.provider) w.provider,w.wallet_ref,w.version
    FROM finance.synthetic_captain_wallet_versions w WHERE w.person_id=actor
    ORDER BY w.provider,w.version DESC) v;
  RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.captain_synthetic_payout_destinations(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.captain_synthetic_payout_destinations(uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.captain_synthetic_payout(subject uuid,request_id uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint;
BEGIN
  actor:=finance.synthetic_captain_wallet_actor($1,false);
  RETURN (SELECT finance.synthetic_payout_json(p.request_id) FROM finance.synthetic_captain_payouts p
    WHERE p.request_id=$2 AND p.owner_subject=$1 AND p.person_id=actor);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.captain_synthetic_payout(uuid,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.captain_synthetic_payout(uuid,uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.captain_synthetic_payouts(subject uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; result jsonb;
BEGIN
  actor:=finance.synthetic_captain_wallet_actor($1,false);
  SELECT coalesce(jsonb_agg(finance.synthetic_payout_json(q.request_id) ORDER BY q.created_at DESC,q.request_id DESC),
    '[]'::jsonb) INTO result FROM (
    SELECT request_id,created_at FROM finance.synthetic_all_payout_receipts
    WHERE owner_subject=$1 AND role='captain' AND person_id=actor AND status IN ('pending','approved')
    UNION ALL
    (SELECT request_id,created_at FROM finance.synthetic_all_payout_receipts
     WHERE owner_subject=$1 AND role='captain' AND person_id=actor AND status IN ('confirmed','failed','rejected')
     ORDER BY created_at DESC,request_id DESC LIMIT 50)
  ) q;
  RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.captain_synthetic_payouts(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.captain_synthetic_payouts(uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.payouts_for_role(operator_subject uuid,role_name text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE result jsonb;
BEGIN
  PERFORM finance.synthetic_payout_reviewer_person($1);
  SELECT coalesce(jsonb_agg(finance.synthetic_payout_json(q.request_id) ORDER BY q.created_at DESC,q.request_id DESC),'[]'::jsonb)
    INTO result FROM (
      SELECT request_id,created_at FROM finance.synthetic_all_payout_receipts WHERE role=$2 AND status IN ('pending','approved')
      UNION ALL
      (SELECT request_id,created_at FROM finance.synthetic_all_payout_receipts
       WHERE role=$2 AND status IN ('confirmed','failed','rejected') ORDER BY created_at DESC,request_id DESC LIMIT 50)
    ) q;
  RETURN result;
END;
$$;
-- +goose StatementEnd

REVOKE ALL ON FUNCTION finance.payouts_for_role(uuid,text) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.list_synthetic_payouts(operator_subject uuid) RETURNS jsonb
LANGUAGE sql SECURITY DEFINER SET search_path=pg_catalog AS $$
  SELECT finance.payouts_for_role($1,'merchant');
$$;
-- +goose StatementEnd

REVOKE ALL ON FUNCTION finance.list_synthetic_payouts(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.list_synthetic_payouts(uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.list_captain_synthetic_payouts(operator_subject uuid) RETURNS jsonb
LANGUAGE sql SECURITY DEFINER SET search_path=pg_catalog AS $$
  SELECT finance.payouts_for_role($1,'captain');
$$;
-- +goose StatementEnd

REVOKE ALL ON FUNCTION finance.list_captain_synthetic_payouts(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.list_captain_synthetic_payouts(uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.payout_for_role(operator_subject uuid,request_id uuid,role_name text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
  PERFORM finance.synthetic_payout_reviewer_person($1);
  RETURN (SELECT finance.synthetic_payout_json(p.request_id) FROM finance.synthetic_all_payouts p WHERE p.request_id=$2 AND p.role=$3);
END;
$$;
-- +goose StatementEnd

REVOKE ALL ON FUNCTION finance.payout_for_role(uuid,uuid,text) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.operator_synthetic_payout(operator_subject uuid,request_id uuid) RETURNS jsonb
LANGUAGE sql SECURITY DEFINER SET search_path=pg_catalog AS $$
  SELECT finance.payout_for_role($1,$2,'merchant');
$$;
-- +goose StatementEnd

REVOKE ALL ON FUNCTION finance.operator_synthetic_payout(uuid,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.operator_synthetic_payout(uuid,uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.operator_captain_synthetic_payout(operator_subject uuid,request_id uuid) RETURNS jsonb
LANGUAGE sql SECURITY DEFINER SET search_path=pg_catalog AS $$
  SELECT finance.payout_for_role($1,$2,'captain');
$$;
-- +goose StatementEnd

REVOKE ALL ON FUNCTION finance.operator_captain_synthetic_payout(uuid,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.operator_captain_synthetic_payout(uuid,uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.review_payout_for_role(operator_subject uuid,request_id uuid,decision text,reason text,role_name text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE reviewer bigint; p finance.synthetic_all_payouts%ROWTYPE;
  prior finance.synthetic_payout_reviews%ROWTYPE; actor record; release_id bigint;
BEGIN
  reviewer:=finance.synthetic_payout_reviewer_person($1);
  IF $2 IS NULL OR $2='00000000-0000-0000-0000-000000000000' OR $3 IS NULL OR $3 NOT IN ('approved','rejected')
     OR $4 IS NULL OR char_length($4) NOT BETWEEN 1 AND 500 OR $4<>btrim($4) OR $4 ~ '[[:cntrl:]]' THEN
    RAISE EXCEPTION 'invalid payout review' USING ERRCODE='22023'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('finance:synthetic-payout:'||$2::text,0));
  SELECT x.* INTO p FROM finance.synthetic_all_payouts x WHERE x.request_id=$2 AND x.role=$5;
  IF NOT FOUND THEN RETURN NULL; END IF;
  IF reviewer=p.person_id THEN RAISE EXCEPTION 'self review forbidden' USING ERRCODE='42501'; END IF;
  PERFORM 1 FROM identity.people WHERE id=p.person_id FOR NO KEY UPDATE;
  SELECT r.* INTO prior FROM finance.synthetic_payout_reviews r WHERE r.request_id=$2;
  IF FOUND THEN
    IF prior.decision<>$3 OR prior.reason<>$4 THEN RAISE EXCEPTION 'conflicting payout review' USING ERRCODE='23505'; END IF;
    RETURN finance.synthetic_payout_json($2);
  END IF;
  IF $3='approved' THEN
    IF p.role='merchant' THEN
      SELECT * INTO actor FROM finance.lock_synthetic_merchant_wallet_actor(p.owner_subject);
      IF actor.person_id<>p.person_id OR actor.merchant_id<>p.merchant_id THEN
        RAISE EXCEPTION 'merchant ownership changed' USING ERRCODE='23505'; END IF;
    ELSE
      IF finance.synthetic_captain_wallet_actor(p.owner_subject,true)<>p.person_id THEN
        RAISE EXCEPTION 'captain ownership changed' USING ERRCODE='23505'; END IF;
    END IF;
  ELSE
    release_id:=finance.payout_post($2,p.role,(CASE WHEN p.role='merchant' THEN p.merchant_id ELSE p.captain_id END),p.currency,p.amount,'release');
  END IF;
  INSERT INTO finance.synthetic_payout_reviews(request_id,reviewer_person_id,decision,reason,release_entry_id)
    VALUES($2,reviewer,$3,$4,release_id);
  RETURN finance.synthetic_payout_json($2);
END;
$$;
-- +goose StatementEnd

REVOKE ALL ON FUNCTION finance.review_payout_for_role(uuid,uuid,text,text,text) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.review_synthetic_payout(operator_subject uuid,request_id uuid,decision text,reason text) RETURNS jsonb
LANGUAGE sql SECURITY DEFINER SET search_path=pg_catalog AS $$
  SELECT finance.review_payout_for_role($1,$2,$3,$4,'merchant');
$$;
-- +goose StatementEnd

REVOKE ALL ON FUNCTION finance.review_synthetic_payout(uuid,uuid,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.review_synthetic_payout(uuid,uuid,text,text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.review_captain_synthetic_payout(operator_subject uuid,request_id uuid,decision text,reason text) RETURNS jsonb
LANGUAGE sql SECURITY DEFINER SET search_path=pg_catalog AS $$
  SELECT finance.review_payout_for_role($1,$2,$3,$4,'captain');
$$;
-- +goose StatementEnd

REVOKE ALL ON FUNCTION finance.review_captain_synthetic_payout(uuid,uuid,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.review_captain_synthetic_payout(uuid,uuid,text,text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.payout_dispatch_for_role(operator_subject uuid,request_id uuid,role_name text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE result jsonb; reviewer bigint; beneficiary bigint;
BEGIN
  reviewer:=finance.synthetic_payout_reviewer_person($1);
  SELECT p.person_id INTO beneficiary FROM finance.synthetic_all_payouts p WHERE p.request_id=$2 AND p.role=$3;
  IF FOUND AND reviewer=beneficiary THEN RAISE EXCEPTION 'self review forbidden' USING ERRCODE='42501'; END IF;
  SELECT jsonb_build_object('requestId',p.request_id,'ownerSubject',p.owner_subject,'provider',p.provider,
    'walletReference',p.wallet_ref,'currency',p.currency,'amountMinor',p.amount,'status',p.status)
    INTO result FROM finance.synthetic_all_payout_receipts p WHERE p.request_id=$2 AND p.role=$3;
  RETURN result;
END;
$$;
-- +goose StatementEnd

REVOKE ALL ON FUNCTION finance.payout_dispatch_for_role(uuid,uuid,text) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.synthetic_payout_dispatch(operator_subject uuid,request_id uuid) RETURNS jsonb
LANGUAGE sql SECURITY DEFINER SET search_path=pg_catalog AS $$
  SELECT finance.payout_dispatch_for_role($1,$2,'merchant');
$$;
-- +goose StatementEnd

REVOKE ALL ON FUNCTION finance.synthetic_payout_dispatch(uuid,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.synthetic_payout_dispatch(uuid,uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.captain_synthetic_payout_dispatch(operator_subject uuid,request_id uuid) RETURNS jsonb
LANGUAGE sql SECURITY DEFINER SET search_path=pg_catalog AS $$
  SELECT finance.payout_dispatch_for_role($1,$2,'captain');
$$;
-- +goose StatementEnd

REVOKE ALL ON FUNCTION finance.captain_synthetic_payout_dispatch(uuid,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.captain_synthetic_payout_dispatch(uuid,uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.apply_payout_result_for_role(operator_subject uuid,request_id uuid,provider text,
  wallet_ref uuid,owner_subject uuid,currency text,amount bigint,status text,role_name text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE reviewer bigint; p finance.synthetic_all_payouts%ROWTYPE; current_status text; entry bigint;
BEGIN
  reviewer:=finance.synthetic_payout_reviewer_person($1);
  IF $2 IS NULL OR $2='00000000-0000-0000-0000-000000000000' OR $3 IS NULL OR $3 NOT IN ('synthetic-a','synthetic-b')
     OR $4 IS NULL OR $5 IS NULL OR $6 IS NULL OR $6 !~ '^[A-Z]{3}$'
     OR $7 IS NULL OR $7 NOT BETWEEN 1 AND 9007199254740991 OR $8 IS NULL OR $8 NOT IN ('pending','confirmed','failed') THEN
    RAISE EXCEPTION 'invalid payout evidence' USING ERRCODE='22023'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('finance:synthetic-payout:'||$2::text,0));
  SELECT x.* INTO p FROM finance.synthetic_all_payouts x WHERE x.request_id=$2 AND x.role=$9;
  IF NOT FOUND THEN RETURN NULL; END IF;
  IF reviewer=p.person_id THEN RAISE EXCEPTION 'self review forbidden' USING ERRCODE='42501'; END IF;
  IF p.provider<>$3 OR p.wallet_ref<>$4 OR p.owner_subject<>$5 OR p.currency<>$6 OR p.amount<>$7 THEN
    RAISE EXCEPTION 'conflicting payout evidence' USING ERRCODE='23505'; END IF;
  SELECT r.status INTO current_status FROM finance.synthetic_all_payout_receipts r WHERE r.request_id=$2;
  IF current_status IN ('confirmed','failed') THEN
    IF current_status<>$8 THEN RAISE EXCEPTION 'conflicting terminal payout' USING ERRCODE='23505'; END IF;
    RETURN finance.synthetic_payout_json($2);
  END IF;
  IF current_status<>'approved' THEN RAISE EXCEPTION 'payout is not approved' USING ERRCODE='23505'; END IF;
  PERFORM 1 FROM identity.people WHERE id=p.person_id FOR NO KEY UPDATE;
  IF $8='confirmed' THEN entry:=finance.payout_post($2,p.role,(CASE WHEN p.role='merchant' THEN p.merchant_id ELSE p.captain_id END),p.currency,p.amount,'settle');
  ELSIF $8='failed' THEN entry:=finance.payout_post($2,p.role,(CASE WHEN p.role='merchant' THEN p.merchant_id ELSE p.captain_id END),p.currency,p.amount,'release');
  END IF;
  INSERT INTO finance.synthetic_payout_results(request_id,status,reviewer_person_id,settlement_entry_id)
    VALUES($2,$8,reviewer,entry) ON CONFLICT DO NOTHING;
  RETURN finance.synthetic_payout_json($2);
END;
$$;
-- +goose StatementEnd

REVOKE ALL ON FUNCTION finance.apply_payout_result_for_role(uuid,uuid,text,uuid,uuid,text,bigint,text,text) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.apply_synthetic_payout_result(operator_subject uuid,request_id uuid,provider text,wallet_ref uuid,owner_subject uuid,currency text,amount bigint,status text) RETURNS jsonb
LANGUAGE sql SECURITY DEFINER SET search_path=pg_catalog AS $$
  SELECT finance.apply_payout_result_for_role($1,$2,$3,$4,$5,$6,$7,$8,'merchant');
$$;
-- +goose StatementEnd

REVOKE ALL ON FUNCTION finance.apply_synthetic_payout_result(uuid,uuid,text,uuid,uuid,text,bigint,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.apply_synthetic_payout_result(uuid,uuid,text,uuid,uuid,text,bigint,text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.apply_captain_synthetic_payout_result(operator_subject uuid,request_id uuid,provider text,wallet_ref uuid,owner_subject uuid,currency text,amount bigint,status text) RETURNS jsonb
LANGUAGE sql SECURITY DEFINER SET search_path=pg_catalog AS $$
  SELECT finance.apply_payout_result_for_role($1,$2,$3,$4,$5,$6,$7,$8,'captain');
$$;
-- +goose StatementEnd

REVOKE ALL ON FUNCTION finance.apply_captain_synthetic_payout_result(uuid,uuid,text,uuid,uuid,text,bigint,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.apply_captain_synthetic_payout_result(uuid,uuid,text,uuid,uuid,text,bigint,text) TO scope_runtime;

-- +goose Down
-- Preserve financial evidence during forward recovery.
