-- +goose Up
-- Synthetic merchant payouts reserve funds until a reviewed provider result.
ALTER TABLE finance.accounts DROP CONSTRAINT accounts_account_kind_check;
ALTER TABLE finance.accounts ADD CONSTRAINT accounts_account_kind_check
  CHECK(account_kind IN ('available','escrow','clearing','revenue','expense','payout_escrow'));
ALTER TABLE finance.journal_entries DROP CONSTRAINT journal_entries_reference_type_check;
ALTER TABLE finance.journal_entries ADD CONSTRAINT journal_entries_reference_type_check
  CHECK(reference_type IN ('topup','order_hold','order_release','order_settle','cod_collect','cod_handover',
    'payout_hold','payout_release','payout_settle'));

CREATE TABLE finance.synthetic_payout_reviewers (
  person_id bigint PRIMARY KEY REFERENCES identity.people(id), enabled boolean NOT NULL DEFAULT true
);
CREATE TABLE finance.synthetic_merchant_payouts (
  request_id uuid PRIMARY KEY CHECK(request_id<>'00000000-0000-0000-0000-000000000000'),
  owner_subject uuid NOT NULL,
  merchant_id bigint NOT NULL,
  person_id bigint NOT NULL,
  provider text NOT NULL CHECK(provider IN ('synthetic-a','synthetic-b')),
  wallet_ref uuid NOT NULL,
  binding_version bigint NOT NULL,
  currency text NOT NULL CHECK(currency ~ '^[A-Z]{3}$'),
  amount bigint NOT NULL CHECK(amount BETWEEN 1 AND 9007199254740991),
  hold_entry_id bigint NOT NULL UNIQUE REFERENCES finance.journal_entries(id),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  FOREIGN KEY(merchant_id,person_id) REFERENCES merchants.merchants(id,person_id),
  FOREIGN KEY(merchant_id,provider,binding_version)
    REFERENCES finance.synthetic_merchant_wallet_versions(merchant_id,provider,version),
  FOREIGN KEY(provider,wallet_ref,person_id,merchant_id)
    REFERENCES finance.synthetic_merchant_wallet_bindings(provider,wallet_ref,person_id,merchant_id)
);
CREATE TABLE finance.synthetic_merchant_payout_reviews (
  request_id uuid PRIMARY KEY REFERENCES finance.synthetic_merchant_payouts(request_id),
  reviewer_person_id bigint NOT NULL REFERENCES identity.people(id),
  decision text NOT NULL CHECK(decision IN ('approved','rejected')),
  reason text NOT NULL CHECK(char_length(reason) BETWEEN 1 AND 500 AND reason=btrim(reason)),
  release_entry_id bigint UNIQUE REFERENCES finance.journal_entries(id),
  reviewed_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  CHECK((decision='rejected')=(release_entry_id IS NOT NULL))
);
CREATE TABLE finance.synthetic_merchant_payout_cancellations (
  request_id uuid PRIMARY KEY CHECK(request_id<>'00000000-0000-0000-0000-000000000000'),
  owner_subject uuid NOT NULL,
  merchant_id bigint NOT NULL,
  person_id bigint NOT NULL,
  canceled_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  FOREIGN KEY(merchant_id,person_id) REFERENCES merchants.merchants(id,person_id)
);
CREATE TABLE finance.synthetic_merchant_payout_results (
  request_id uuid NOT NULL REFERENCES finance.synthetic_merchant_payouts(request_id),
  status text NOT NULL CHECK(status IN ('pending','confirmed','failed')),
  reviewer_person_id bigint NOT NULL REFERENCES identity.people(id),
  settlement_entry_id bigint UNIQUE REFERENCES finance.journal_entries(id),
  observed_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  PRIMARY KEY(request_id,status),
  CHECK((status<>'pending')=(settlement_entry_id IS NOT NULL))
);
CREATE UNIQUE INDEX synthetic_merchant_payout_one_terminal ON finance.synthetic_merchant_payout_results(request_id)
  WHERE status IN ('confirmed','failed');
CREATE TRIGGER preserve_synthetic_payout BEFORE UPDATE OR DELETE ON finance.synthetic_merchant_payouts
  FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();
CREATE TRIGGER preserve_synthetic_payout_review BEFORE UPDATE OR DELETE ON finance.synthetic_merchant_payout_reviews
  FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();
CREATE TRIGGER preserve_synthetic_payout_result BEFORE UPDATE OR DELETE ON finance.synthetic_merchant_payout_results
  FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();
CREATE TRIGGER preserve_synthetic_payout_cancellation BEFORE UPDATE OR DELETE ON finance.synthetic_merchant_payout_cancellations
  FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();
REVOKE ALL ON finance.synthetic_payout_reviewers,finance.synthetic_merchant_payouts,
  finance.synthetic_merchant_payout_reviews,finance.synthetic_merchant_payout_results,
  finance.synthetic_merchant_payout_cancellations FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.synthetic_payout_reviewer_person(subject uuid) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint;
BEGIN
  SELECT o.person_id INTO actor FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active'
    JOIN finance.synthetic_payout_reviewers g ON g.person_id=o.person_id AND g.enabled
    WHERE l.provider_subject=$1 FOR SHARE OF l,o,g;
  IF NOT FOUND THEN RAISE EXCEPTION 'payout authority required' USING ERRCODE='42501'; END IF;
  RETURN actor;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.synthetic_payout_reviewer_person(uuid) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.synthetic_payout_post(request_id uuid,merchant_id bigint,currency text,amount bigint,phase text)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE src bigint; dst bigint; entry bigint; balance bigint; dest_balance bigint;
BEGIN
  IF $5='hold' THEN
    src:=finance.ensure_account('merchant',$2,'available',$3);
    dst:=finance.ensure_account('merchant',$2,'payout_escrow',$3);
  ELSIF $5='release' THEN
    src:=finance.ensure_account('merchant',$2,'payout_escrow',$3);
    dst:=finance.ensure_account('merchant',$2,'available',$3);
  ELSIF $5='settle' THEN
    src:=finance.ensure_account('merchant',$2,'payout_escrow',$3);
    dst:=finance.ensure_account('platform',0,'clearing',$3);
  ELSE RAISE EXCEPTION 'invalid payout posting' USING ERRCODE='22023'; END IF;
  PERFORM id FROM finance.accounts WHERE id IN (src,dst) ORDER BY id FOR UPDATE;
  SELECT balance_minor INTO balance FROM finance.accounts WHERE id=src;
  SELECT balance_minor INTO dest_balance FROM finance.accounts WHERE id=dst;
  IF $4 IS NULL OR $4 NOT BETWEEN 1 AND 9007199254740991 OR balance<$4 THEN
    RAISE EXCEPTION 'insufficient payout balance' USING ERRCODE='23505';
  END IF;
  IF dest_balance::numeric+$4>9007199254740991 THEN
    RAISE EXCEPTION 'payout balance exceeds supported range' USING ERRCODE='22003';
  END IF;
  entry:=finance.next_entry('synthetic_payout:'||$1::text||':'||$5,'payout_'||$5,$2,$3,$4);
  INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES (entry,src,-$4),(entry,dst,$4);
  UPDATE finance.accounts SET balance_minor=balance_minor-$4 WHERE id=src;
  UPDATE finance.accounts SET balance_minor=balance_minor+$4 WHERE id=dst;
  RETURN entry;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.synthetic_payout_post(uuid,bigint,text,bigint,text) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE VIEW finance.synthetic_payout_receipt_data AS
  SELECT p.*,r.decision,r.reason,r.reviewed_at,coalesce(t.status,r.decision,'pending') AS status,
    coalesce(t.settlement_entry_id,r.release_entry_id) AS settlement_entry_id
  FROM finance.synthetic_merchant_payouts p
  LEFT JOIN finance.synthetic_merchant_payout_reviews r USING(request_id)
  LEFT JOIN finance.synthetic_merchant_payout_results t ON t.request_id=p.request_id AND t.status IN ('confirmed','failed');
REVOKE ALL ON finance.synthetic_payout_receipt_data FROM PUBLIC,scope_runtime;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.synthetic_payout_json(target uuid) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
  SELECT jsonb_build_object('requestId',p.request_id,'merchantId',p.merchant_id,'personId',p.person_id,
    'provider',p.provider,'walletReference',p.wallet_ref,'bindingVersion',p.binding_version,
    'currency',p.currency,'amountMinor',p.amount,'status',p.status,'reason',coalesce(p.reason,''),
    'holdEntryId',p.hold_entry_id,'settlementEntryId',p.settlement_entry_id,'reviewedAt',p.reviewed_at)
  FROM finance.synthetic_payout_receipt_data p WHERE p.request_id=$1;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.synthetic_payout_json(uuid) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.request_merchant_synthetic_payout(subject uuid,request_id uuid,provider text,currency text,amount bigint,binding_version bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor record; prior finance.synthetic_merchant_payouts%ROWTYPE; version_id bigint; wallet uuid; entry bigint;
BEGIN
  IF $2 IS NULL OR $2='00000000-0000-0000-0000-000000000000' OR $3 IS NULL
     OR $3 NOT IN ('synthetic-a','synthetic-b') OR $4 IS NULL OR $4 !~ '^[A-Z]{3}$'
     OR $5 IS NULL OR $5 NOT BETWEEN 1 AND 9007199254740991 OR $6 IS NULL OR $6 NOT BETWEEN 0 AND 9007199254740991 THEN
    RAISE EXCEPTION 'invalid payout request' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('finance:synthetic-payout:'||$2::text,0));
  SELECT * INTO actor FROM finance.lock_synthetic_merchant_wallet_actor($1);
  SELECT p.* INTO prior FROM finance.synthetic_merchant_payouts p WHERE p.request_id=$2;
  IF FOUND THEN
    IF prior.owner_subject<>$1 OR prior.merchant_id<>actor.merchant_id OR prior.person_id<>actor.person_id THEN
      RAISE EXCEPTION 'payout request unavailable' USING ERRCODE='42501'; END IF;
    IF prior.provider<>$3 OR prior.currency<>$4 OR prior.amount<>$5 OR prior.binding_version<>$6 THEN
      RAISE EXCEPTION 'conflicting payout request' USING ERRCODE='23505'; END IF;
    RETURN finance.synthetic_payout_json($2);
  END IF;
  IF EXISTS (SELECT FROM finance.synthetic_merchant_payout_cancellations c WHERE c.request_id=$2) THEN
    RAISE EXCEPTION 'payout request canceled' USING ERRCODE='23505'; END IF;
  SELECT v.version,v.wallet_ref INTO version_id,wallet FROM finance.synthetic_merchant_wallet_versions v
    WHERE v.merchant_id=actor.merchant_id AND v.person_id=actor.person_id AND v.provider=$3
    ORDER BY v.version DESC LIMIT 1;
  IF NOT FOUND THEN RAISE EXCEPTION 'approved merchant wallet required' USING ERRCODE='22023'; END IF;
  IF version_id<>$6 THEN RAISE EXCEPTION 'merchant wallet version changed' USING ERRCODE='23505'; END IF;
  entry:=finance.synthetic_payout_post($2,actor.merchant_id,$4,$5,'hold');
  INSERT INTO finance.synthetic_merchant_payouts
    (request_id,owner_subject,merchant_id,person_id,provider,wallet_ref,binding_version,currency,amount,hold_entry_id)
    VALUES($2,$1,actor.merchant_id,actor.person_id,$3,wallet,version_id,$4,$5,entry);
  RETURN finance.synthetic_payout_json($2);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.request_merchant_synthetic_payout(uuid,uuid,text,text,bigint,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.request_merchant_synthetic_payout(uuid,uuid,text,text,bigint,bigint) TO scope_runtime;

-- A cancellation fences a delayed request under the same request lock.
-- If the request already committed, return its receipt without releasing funds.
-- +goose StatementBegin
CREATE FUNCTION finance.cancel_merchant_synthetic_payout(subject uuid,request_id uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor record; p finance.synthetic_merchant_payouts%ROWTYPE;
  c finance.synthetic_merchant_payout_cancellations%ROWTYPE;
BEGIN
  IF $2 IS NULL OR $2='00000000-0000-0000-0000-000000000000' THEN
    RAISE EXCEPTION 'invalid payout request' USING ERRCODE='22023'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('finance:synthetic-payout:'||$2::text,0));
  SELECT * INTO actor FROM finance.lock_synthetic_merchant_wallet_actor($1);
  SELECT x.* INTO p FROM finance.synthetic_merchant_payouts x WHERE x.request_id=$2;
  IF FOUND THEN
    IF p.owner_subject<>$1 OR p.merchant_id<>actor.merchant_id OR p.person_id<>actor.person_id THEN
      RAISE EXCEPTION 'payout request unavailable' USING ERRCODE='42501'; END IF;
    RETURN finance.synthetic_payout_json($2);
  END IF;
  SELECT x.* INTO c FROM finance.synthetic_merchant_payout_cancellations x WHERE x.request_id=$2;
  IF FOUND THEN
    IF c.owner_subject<>$1 OR c.merchant_id<>actor.merchant_id OR c.person_id<>actor.person_id THEN
      RAISE EXCEPTION 'payout request unavailable' USING ERRCODE='42501'; END IF;
    RETURN 'null'::jsonb;
  END IF;
  INSERT INTO finance.synthetic_merchant_payout_cancellations(request_id,owner_subject,merchant_id,person_id)
    VALUES($2,$1,actor.merchant_id,actor.person_id);
  RETURN 'null'::jsonb;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.cancel_merchant_synthetic_payout(uuid,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.cancel_merchant_synthetic_payout(uuid,uuid) TO scope_runtime;

-- A consent screen captures the current destination and version. A request
-- must still match that version under the same Person lock used for changes.
-- +goose StatementBegin
CREATE FUNCTION finance.merchant_synthetic_payout_destinations(subject uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor record; result jsonb;
BEGIN
  SELECT * INTO actor FROM finance.synthetic_merchant_wallet_actor($1);
  SELECT coalesce(jsonb_agg(jsonb_build_object('provider',v.provider,'walletReference',v.wallet_ref,
      'bindingVersion',v.version) ORDER BY v.provider),'[]'::jsonb) INTO result
  FROM (
    SELECT DISTINCT ON (w.provider) w.provider,w.wallet_ref,w.version
    FROM finance.synthetic_merchant_wallet_versions w
    WHERE w.merchant_id=actor.merchant_id AND w.person_id=actor.person_id
    ORDER BY w.provider,w.version DESC
  ) v;
  RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.merchant_synthetic_payout_destinations(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.merchant_synthetic_payout_destinations(uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.merchant_synthetic_payout(subject uuid,request_id uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor record;
BEGIN
  SELECT * INTO actor FROM finance.synthetic_merchant_wallet_actor($1);
  RETURN (SELECT finance.synthetic_payout_json(p.request_id) FROM finance.synthetic_merchant_payouts p
    WHERE p.request_id=$2 AND p.owner_subject=$1 AND p.merchant_id=actor.merchant_id AND p.person_id=actor.person_id);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.merchant_synthetic_payout(uuid,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.merchant_synthetic_payout(uuid,uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.merchant_synthetic_payouts(subject uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor record; result jsonb;
BEGIN
  SELECT * INTO actor FROM finance.synthetic_merchant_wallet_actor($1);
  SELECT coalesce(jsonb_agg(finance.synthetic_payout_json(q.request_id) ORDER BY q.created_at DESC,q.request_id DESC),'[]'::jsonb)
    INTO result FROM (
      SELECT request_id,created_at FROM finance.synthetic_payout_receipt_data
      WHERE owner_subject=$1 AND merchant_id=actor.merchant_id AND person_id=actor.person_id
        AND status IN ('pending','approved')
      UNION ALL
      (SELECT request_id,created_at FROM finance.synthetic_payout_receipt_data
       WHERE owner_subject=$1 AND merchant_id=actor.merchant_id AND person_id=actor.person_id
         AND status IN ('confirmed','failed','rejected') ORDER BY created_at DESC,request_id DESC LIMIT 50)
    ) q;
  RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.merchant_synthetic_payouts(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.merchant_synthetic_payouts(uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.operator_synthetic_payout(operator_subject uuid,request_id uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
  PERFORM finance.synthetic_payout_reviewer_person($1);
  RETURN finance.synthetic_payout_json($2);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.operator_synthetic_payout(uuid,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.operator_synthetic_payout(uuid,uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.list_synthetic_payouts(operator_subject uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE result jsonb;
BEGIN
  PERFORM finance.synthetic_payout_reviewer_person($1);
  SELECT coalesce(jsonb_agg(finance.synthetic_payout_json(q.request_id) ORDER BY q.created_at DESC,q.request_id DESC),'[]'::jsonb)
    INTO result FROM (
      SELECT request_id,created_at FROM finance.synthetic_payout_receipt_data WHERE status IN ('pending','approved')
      UNION ALL
      (SELECT request_id,created_at FROM finance.synthetic_payout_receipt_data
       WHERE status IN ('confirmed','failed','rejected') ORDER BY created_at DESC,request_id DESC LIMIT 50)
    ) q;
  RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.list_synthetic_payouts(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.list_synthetic_payouts(uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.review_synthetic_payout(operator_subject uuid,request_id uuid,decision text,reason text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE reviewer bigint; p finance.synthetic_merchant_payouts%ROWTYPE;
  prior finance.synthetic_merchant_payout_reviews%ROWTYPE; actor record; release_id bigint;
BEGIN
  reviewer:=finance.synthetic_payout_reviewer_person($1);
  IF $2 IS NULL OR $2='00000000-0000-0000-0000-000000000000' OR $3 IS NULL OR $3 NOT IN ('approved','rejected')
     OR $4 IS NULL OR char_length($4) NOT BETWEEN 1 AND 500 OR $4<>btrim($4) OR $4 ~ '[[:cntrl:]]' THEN
    RAISE EXCEPTION 'invalid payout review' USING ERRCODE='22023'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('finance:synthetic-payout:'||$2::text,0));
  SELECT x.* INTO p FROM finance.synthetic_merchant_payouts x WHERE x.request_id=$2;
  IF NOT FOUND THEN RETURN NULL; END IF;
  IF reviewer=p.person_id THEN RAISE EXCEPTION 'self review forbidden' USING ERRCODE='42501'; END IF;
  PERFORM 1 FROM identity.people WHERE id=p.person_id FOR NO KEY UPDATE;
  SELECT r.* INTO prior FROM finance.synthetic_merchant_payout_reviews r WHERE r.request_id=$2;
  IF FOUND THEN
    IF prior.decision<>$3 OR prior.reason<>$4 THEN RAISE EXCEPTION 'conflicting payout review' USING ERRCODE='23505'; END IF;
    RETURN finance.synthetic_payout_json($2);
  END IF;
  IF $3='approved' THEN
    SELECT * INTO actor FROM finance.lock_synthetic_merchant_wallet_actor(p.owner_subject);
    IF actor.person_id<>p.person_id OR actor.merchant_id<>p.merchant_id THEN
      RAISE EXCEPTION 'merchant ownership changed' USING ERRCODE='23505'; END IF;
  ELSE
    release_id:=finance.synthetic_payout_post($2,p.merchant_id,p.currency,p.amount,'release');
  END IF;
  INSERT INTO finance.synthetic_merchant_payout_reviews(request_id,reviewer_person_id,decision,reason,release_entry_id)
    VALUES($2,reviewer,$3,$4,release_id);
  RETURN finance.synthetic_payout_json($2);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.review_synthetic_payout(uuid,uuid,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.review_synthetic_payout(uuid,uuid,text,text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.synthetic_payout_dispatch(operator_subject uuid,request_id uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE result jsonb; reviewer bigint; beneficiary bigint;
BEGIN
  reviewer:=finance.synthetic_payout_reviewer_person($1);
  SELECT p.person_id INTO beneficiary FROM finance.synthetic_merchant_payouts p WHERE p.request_id=$2;
  IF FOUND AND reviewer=beneficiary THEN RAISE EXCEPTION 'self review forbidden' USING ERRCODE='42501'; END IF;
  SELECT jsonb_build_object('requestId',p.request_id,'ownerSubject',p.owner_subject,'provider',p.provider,
    'walletReference',p.wallet_ref,'currency',p.currency,'amountMinor',p.amount,'status',p.status)
    INTO result FROM finance.synthetic_payout_receipt_data p WHERE p.request_id=$2;
  RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.synthetic_payout_dispatch(uuid,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.synthetic_payout_dispatch(uuid,uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.apply_synthetic_payout_result(operator_subject uuid,request_id uuid,provider text,
  wallet_ref uuid,owner_subject uuid,currency text,amount bigint,status text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE reviewer bigint; p finance.synthetic_merchant_payouts%ROWTYPE; current_status text; entry bigint;
BEGIN
  reviewer:=finance.synthetic_payout_reviewer_person($1);
  IF $2 IS NULL OR $2='00000000-0000-0000-0000-000000000000' OR $3 IS NULL OR $3 NOT IN ('synthetic-a','synthetic-b')
     OR $4 IS NULL OR $5 IS NULL OR $6 IS NULL OR $6 !~ '^[A-Z]{3}$'
     OR $7 IS NULL OR $7 NOT BETWEEN 1 AND 9007199254740991 OR $8 IS NULL OR $8 NOT IN ('pending','confirmed','failed') THEN
    RAISE EXCEPTION 'invalid payout evidence' USING ERRCODE='22023'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('finance:synthetic-payout:'||$2::text,0));
  SELECT x.* INTO p FROM finance.synthetic_merchant_payouts x WHERE x.request_id=$2;
  IF NOT FOUND THEN RETURN NULL; END IF;
  IF reviewer=p.person_id THEN RAISE EXCEPTION 'self review forbidden' USING ERRCODE='42501'; END IF;
  IF p.provider<>$3 OR p.wallet_ref<>$4 OR p.owner_subject<>$5 OR p.currency<>$6 OR p.amount<>$7 THEN
    RAISE EXCEPTION 'conflicting payout evidence' USING ERRCODE='23505'; END IF;
  SELECT r.status INTO current_status FROM finance.synthetic_payout_receipt_data r WHERE r.request_id=$2;
  IF current_status IN ('confirmed','failed') THEN
    IF current_status<>$8 THEN RAISE EXCEPTION 'conflicting terminal payout' USING ERRCODE='23505'; END IF;
    RETURN finance.synthetic_payout_json($2);
  END IF;
  IF current_status<>'approved' THEN RAISE EXCEPTION 'payout is not approved' USING ERRCODE='23505'; END IF;
  PERFORM 1 FROM identity.people WHERE id=p.person_id FOR NO KEY UPDATE;
  IF $8='confirmed' THEN entry:=finance.synthetic_payout_post($2,p.merchant_id,p.currency,p.amount,'settle');
  ELSIF $8='failed' THEN entry:=finance.synthetic_payout_post($2,p.merchant_id,p.currency,p.amount,'release');
  END IF;
  INSERT INTO finance.synthetic_merchant_payout_results(request_id,status,reviewer_person_id,settlement_entry_id)
    VALUES($2,$8,reviewer,entry) ON CONFLICT DO NOTHING;
  RETURN finance.synthetic_payout_json($2);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.apply_synthetic_payout_result(uuid,uuid,text,uuid,uuid,text,bigint,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.apply_synthetic_payout_result(uuid,uuid,text,uuid,uuid,text,bigint,text) TO scope_runtime;

-- +goose Down
-- Preserve payout obligations and ledger history during forward recovery.
