-- +goose Up
-- New receipts bind physical intake to the confirmed purchase. Historical
-- receipts remain readable without claiming evidence they did not capture.
ALTER TABLE shopping.purchase_attempts ADD CONSTRAINT shopping_attempt_request_id UNIQUE (request_id,id);
ALTER TABLE shopping.hub_receipts
  ADD COLUMN purchase_attempt_id bigint,
  ADD COLUMN from_revision bigint,
  ADD CONSTRAINT shopping_receipt_attempt FOREIGN KEY (request_id,purchase_attempt_id)
    REFERENCES shopping.purchase_attempts(request_id,id),
  ADD CONSTRAINT shopping_receipt_binding CHECK (
    (purchase_attempt_id IS NULL AND from_revision IS NULL) OR
    (purchase_attempt_id IS NOT NULL AND from_revision IS NOT NULL AND from_revision>0));

CREATE VIEW shopping.confirmed_hub_purchases AS
  SELECT a.id,a.request_id FROM shopping.purchase_attempts a
  JOIN shopping.purchase_events e ON e.attempt_id=a.id AND e.status='confirmed'
  JOIN shopping.requests r ON r.id=a.request_id
  WHERE a.status='confirmed' AND a.expected_revision IS NOT NULL
    AND a.quote_revision=r.accepted_quote_revision AND a.external_ref=r.purchase_ref
    AND e.external_ref=r.purchase_ref AND e.to_revision<=r.revision;
REVOKE ALL ON shopping.confirmed_hub_purchases FROM PUBLIC,scope_runtime;

-- Lock the grant and operator while recording, so a concurrent revocation
-- cannot race the authorization check. This helper is never exposed to runtime.
-- +goose StatementBegin
CREATE FUNCTION shopping.lock_hub_actor(subject uuid) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint;
BEGIN
  SELECT l.person_id INTO actor FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active'
    JOIN shopping.grants g ON g.person_id=l.person_id AND g.capability='hub_receive' AND g.revoked_at IS NULL
    WHERE l.provider_subject=subject FOR SHARE OF l,o,g;
  IF NOT FOUND THEN RAISE EXCEPTION 'Shopping hub access denied' USING ERRCODE='42501'; END IF;
  RETURN actor;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION shopping.lock_hub_actor(uuid) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION shopping.record_hub_receipt(subject uuid,target_request_id bigint,expected_revision bigint,note text DEFAULT '')
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE
  actor bigint;
  req shopping.requests;
  receipt shopping.hub_receipts;
  attempt_id bigint;
  clean_note text := btrim(note);
BEGIN
  actor:=shopping.lock_hub_actor(subject);
  IF expected_revision IS NULL OR expected_revision<1 OR clean_note IS NULL OR
     char_length(clean_note) NOT BETWEEN 1 AND 500 OR clean_note ~ '[[:cntrl:]]' THEN
    RAISE EXCEPTION 'Receipt revision and condition required' USING ERRCODE='22023';
  END IF;
  SELECT * INTO req FROM shopping.requests WHERE id=target_request_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Shopping request missing' USING ERRCODE='PT409'; END IF;
  SELECT * INTO receipt FROM shopping.hub_receipts WHERE request_id=req.id;
  IF FOUND THEN
    IF receipt.from_revision=expected_revision AND receipt.received_by=actor AND receipt.condition_note=clean_note THEN
      RETURN receipt.from_revision+1;
    END IF;
    RAISE EXCEPTION 'Receipt already recorded with different input' USING ERRCODE='PT409';
  END IF;
  IF req.state<>'purchased' OR req.revision<>expected_revision OR req.purchase_ref IS NULL THEN
    RAISE EXCEPTION 'Confirmed purchase required for receipt' USING ERRCODE='PT409';
  END IF;
  SELECT id INTO attempt_id FROM shopping.confirmed_hub_purchases
    WHERE request_id=req.id ORDER BY id DESC LIMIT 1;
  IF NOT FOUND THEN RAISE EXCEPTION 'Verified purchase evidence required' USING ERRCODE='PT409'; END IF;
  INSERT INTO shopping.hub_receipts(request_id,condition_note,received_by,purchase_attempt_id,from_revision)
    VALUES(req.id,clean_note,actor,attempt_id,req.revision);
  UPDATE shopping.requests SET state='received_hub',revision=revision+1,updated_at=clock_timestamp() WHERE id=req.id;
  RETURN req.revision+1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION shopping.record_hub_receipt(uuid,bigint,bigint,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION shopping.record_hub_receipt(uuid,bigint,bigint,text) TO scope_runtime;

CREATE VIEW shopping.hub_request_projection AS
  SELECT r.id,r.product_url,r.options_text,r.quantity,r.state,r.revision,r.purchase_ref,h.condition_note,h.received_at,h.from_revision,
    EXISTS (SELECT FROM shopping.confirmed_hub_purchases p WHERE p.request_id=r.id) AS purchase_verified
  FROM shopping.requests r
  LEFT JOIN shopping.hub_receipts h ON h.request_id=r.id;
REVOKE ALL ON shopping.hub_request_projection FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION shopping.list_hub_requests(subject uuid,before_id bigint DEFAULT NULL)
RETURNS SETOF shopping.hub_request_projection LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
  IF NOT shopping.has_grant(subject,'hub_receive') THEN
    RAISE EXCEPTION 'Shopping hub access denied' USING ERRCODE='42501';
  END IF;
  RETURN QUERY SELECT p.* FROM shopping.hub_request_projection p
    WHERE (p.state='purchased' OR p.received_at IS NOT NULL) AND (before_id IS NULL OR p.id<before_id)
    ORDER BY p.id DESC LIMIT 50;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION shopping.list_hub_requests(uuid,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION shopping.list_hub_requests(uuid,bigint) TO scope_runtime;
