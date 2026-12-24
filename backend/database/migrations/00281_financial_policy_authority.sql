-- +goose Up
-- Legacy preview settings remain readable and keep their captured order terms.
-- Policy publication is separately provisioned per Store. No grant is seeded.
ALTER TABLE finance.store_commissions
  ADD COLUMN revision bigint NOT NULL DEFAULT 1
    CHECK (revision BETWEEN 1 AND 9007199254740991);

CREATE TABLE finance.store_commission_publishers (
  person_id bigint NOT NULL REFERENCES identity.people(id),
  store_id bigint NOT NULL REFERENCES merchants.stores(id),
  enabled boolean NOT NULL DEFAULT true,
  PRIMARY KEY (person_id, store_id)
);

-- An immutable receipt also binds a no-op request to its original intent.
-- Existing settings have no fabricated historical publication receipts.
CREATE TABLE finance.store_commission_policy_receipts (
  request_id uuid PRIMARY KEY CHECK (request_id <> '00000000-0000-0000-0000-000000000000'),
  actor_id bigint NOT NULL REFERENCES identity.people(id),
  store_id bigint NOT NULL REFERENCES merchants.stores(id),
  store_name text NOT NULL,
  expected_revision bigint NOT NULL CHECK (expected_revision BETWEEN 0 AND 9007199254740991),
  commission_bps integer NOT NULL CHECK (commission_bps BETWEEN 0 AND 5000),
  previous_bps integer CHECK (previous_bps BETWEEN 0 AND 5000),
  result_revision bigint NOT NULL CHECK (result_revision BETWEEN 0 AND 9007199254740991),
  changed boolean NOT NULL,
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  CHECK ((changed AND result_revision = expected_revision + 1)
      OR (NOT changed AND result_revision = expected_revision))
);
CREATE INDEX ON finance.store_commission_policy_receipts(store_id, result_revision);
CREATE TRIGGER immutable_store_commission_policy_receipt
  BEFORE UPDATE OR DELETE ON finance.store_commission_policy_receipts
  FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();
REVOKE ALL ON finance.store_commission_publishers, finance.store_commission_policy_receipts
  FROM PUBLIC, scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.store_commission_policy_json(
  target_store bigint, store_name text, bps integer, revision bigint, can_manage boolean
) RETURNS jsonb LANGUAGE sql IMMUTABLE SET search_path=pg_catalog AS $$
  SELECT jsonb_build_object('storeId',$1,'storeName',$2,'commissionBps',$3,
    'revision',$4,'canManage',$5);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.store_commission_policy_json(bigint,text,integer,bigint,boolean)
  FROM PUBLIC, scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.list_operator_store_commission_policies(subject uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; result jsonb;
BEGIN
  SELECT o.person_id INTO actor FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active'
    WHERE l.provider_subject=subject FOR SHARE OF l,o;
  IF NOT FOUND THEN RETURN '403'::jsonb; END IF;
  SELECT coalesce(jsonb_agg(finance.store_commission_policy_json(
      s.id,s.name,coalesce(c.commission_bps,500),coalesce(c.revision,0),
      EXISTS(SELECT FROM finance.store_commission_publishers g
        WHERE g.person_id=actor AND g.store_id=s.id AND g.enabled))
      ORDER BY s.id),'[]'::jsonb)
    INTO result FROM merchants.stores s
    LEFT JOIN finance.store_commissions c ON c.store_id=s.id;
  RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.list_operator_store_commission_policies(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.list_operator_store_commission_policies(uuid) TO scope_runtime;

-- Remove the unversioned mutation. A caller must supply a revision and an
-- operation identity, including callers using an older HTTP or SQL contract.
DROP FUNCTION finance.set_store_commission(uuid,bigint,integer);

-- +goose StatementBegin
CREATE FUNCTION finance.set_store_commission_policy(
  subject uuid, target_store bigint, bps integer, expected_revision bigint, request_id uuid
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE
  actor bigint; current_store_name text; current_bps integer; current_revision bigint;
  receipt finance.store_commission_policy_receipts%ROWTYPE; next_revision bigint;
  changed boolean; previous_bps integer;
BEGIN
  SELECT o.person_id INTO actor FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active'
    WHERE l.provider_subject=subject FOR SHARE OF l,o;
  IF NOT FOUND THEN RETURN '403'::jsonb; END IF;

  IF target_store IS NULL OR target_store NOT BETWEEN 1 AND 9007199254740991
    OR bps IS NULL OR bps NOT BETWEEN 0 AND 5000
    OR expected_revision IS NULL OR expected_revision NOT BETWEEN 0 AND 9007199254740991
    OR request_id IS NULL OR request_id='00000000-0000-0000-0000-000000000000'
  THEN RETURN '400'::jsonb; END IF;

  -- Scope and revocation are checked on every attempt, including replay.
  SELECT s.name INTO current_store_name FROM merchants.stores s
    WHERE s.id=target_store FOR NO KEY UPDATE;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  PERFORM 1 FROM finance.store_commission_publishers g
    WHERE g.person_id=actor AND g.store_id=target_store AND g.enabled FOR SHARE;
  IF NOT FOUND THEN RETURN '403'::jsonb; END IF;

  -- Serialize a request identity even if it is reused for another Store.
  PERFORM pg_advisory_xact_lock(hashtextextended('finance.store-commission:'||request_id::text,0));
  SELECT * INTO receipt FROM finance.store_commission_policy_receipts r WHERE r.request_id=$5;
  IF FOUND THEN
    IF (receipt.actor_id,receipt.store_id,receipt.expected_revision,receipt.commission_bps)
      IS DISTINCT FROM (actor,target_store,expected_revision,bps)
    THEN RETURN '409'::jsonb; END IF;
    RETURN finance.store_commission_policy_json(receipt.store_id,receipt.store_name,
      receipt.commission_bps,receipt.result_revision,true);
  END IF;

  SELECT c.commission_bps,c.revision INTO current_bps,current_revision
    FROM finance.store_commissions c WHERE c.store_id=target_store;
  IF FOUND THEN previous_bps:=current_bps; ELSE current_revision:=0; previous_bps:=NULL; END IF;
  IF current_revision<>expected_revision THEN RETURN '409'::jsonb; END IF;
  changed:=previous_bps IS DISTINCT FROM bps;
  IF changed AND current_revision=9007199254740991 THEN RETURN '409'::jsonb; END IF;
  next_revision:=current_revision+CASE WHEN changed THEN 1 ELSE 0 END;
  IF changed THEN
    INSERT INTO finance.store_commissions(store_id,commission_bps,revision,updated_at)
      VALUES(target_store,bps,next_revision,clock_timestamp())
      ON CONFLICT(store_id) DO UPDATE SET commission_bps=EXCLUDED.commission_bps,
        revision=EXCLUDED.revision,updated_at=EXCLUDED.updated_at;
  END IF;
  INSERT INTO finance.store_commission_policy_receipts
    (request_id,actor_id,store_id,store_name,expected_revision,commission_bps,previous_bps,result_revision,changed)
    VALUES(request_id,actor,target_store,current_store_name,expected_revision,bps,previous_bps,next_revision,changed);
  RETURN finance.store_commission_policy_json(target_store,current_store_name,bps,next_revision,true);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.set_store_commission_policy(uuid,bigint,integer,bigint,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.set_store_commission_policy(uuid,bigint,integer,bigint,uuid) TO scope_runtime;

-- +goose Down
-- Forward recovery preserves policy evidence and denies legacy writes.
