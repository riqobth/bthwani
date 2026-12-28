-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION shopping.begin_purchase(subject uuid, target_request_id bigint, expected_revision bigint, target_command_id uuid) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor_id bigint;
    req shopping.requests;
    attempt shopping.purchase_attempts;
    quote shopping.quotes;
BEGIN
    IF NOT shopping.has_grant(subject,'sourcing_manage') THEN
        RAISE EXCEPTION 'Shopping sourcing access denied' USING ERRCODE='42501';
    END IF;
    IF target_command_id IS NULL OR target_command_id='00000000-0000-0000-0000-000000000000'::uuid
       OR expected_revision IS NULL OR expected_revision<1 THEN
        RAISE EXCEPTION 'Purchase command and revision required' USING ERRCODE='22023';
    END IF;
    SELECT person_id INTO actor_id FROM identity.identity_links WHERE provider_subject=subject;
    SELECT * INTO req FROM shopping.requests WHERE id=target_request_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Shopping request missing' USING ERRCODE='PT409'; END IF;
    SELECT * INTO attempt FROM shopping.purchase_attempts WHERE command_id=target_command_id;
    IF FOUND THEN
        IF attempt.request_id=target_request_id AND attempt.expected_revision=begin_purchase.expected_revision
           AND attempt.created_by=actor_id THEN RETURN attempt.expected_revision+1; END IF;
        RAISE EXCEPTION 'Purchase command has different input' USING ERRCODE='PT409';
    END IF;
    IF req.revision<>expected_revision OR req.state<>'accepted' OR req.accepted_quote_revision IS NULL
       OR EXISTS (SELECT FROM shopping.purchase_attempts a WHERE a.request_id=req.id AND a.status IN ('pending','unknown')) THEN
        RAISE EXCEPTION 'Purchase requires an accepted quote without an unresolved attempt' USING ERRCODE='PT409';
    END IF;
    SELECT * INTO quote FROM shopping.quotes q WHERE q.request_id=req.id AND q.revision=req.accepted_quote_revision;
    IF NOT FOUND OR quote.accepted_at IS NULL OR quote.expires_at<=clock_timestamp()
       OR quote.destination_request_id IS DISTINCT FROM req.id OR quote.estimated_delivery_at IS NULL OR quote.estimated_delivery_at<=clock_timestamp()
       OR EXISTS (SELECT FROM shopping.quotes newer WHERE newer.request_id=req.id AND newer.revision>quote.revision) THEN
        RAISE EXCEPTION 'Accepted quote expired or incomplete' USING ERRCODE='PT409';
    END IF;
    PERFORM shopping.require_active_destination(req.id);
    INSERT INTO shopping.purchase_attempts(request_id,command_id,status,created_by,expected_revision,quote_revision)
    VALUES(req.id,target_command_id,'pending',actor_id,req.revision,quote.revision)
    ON CONFLICT (command_id) DO NOTHING RETURNING * INTO attempt;
    IF NOT FOUND THEN
        SELECT * INTO STRICT attempt FROM shopping.purchase_attempts WHERE command_id=target_command_id;
        IF attempt.request_id=target_request_id AND attempt.expected_revision=begin_purchase.expected_revision
           AND attempt.created_by=actor_id THEN RETURN attempt.expected_revision+1; END IF;
        RAISE EXCEPTION 'Purchase command has different input' USING ERRCODE='PT409';
    END IF;
    UPDATE shopping.requests SET state='purchasing',revision=revision+1,updated_at=clock_timestamp()
    WHERE id=req.id;
    RETURN req.revision+1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION shopping.begin_purchase(subject uuid, target_request_id bigint, expected_revision bigint, target_command_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.begin_purchase(subject uuid, target_request_id bigint, expected_revision bigint, target_command_id uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION shopping.finance_custody_evidence(target_event bigint) RETURNS jsonb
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
   'settlementState',CASE WHEN i.state='delivered' THEN 'policy_required' ELSE 'not_delivered' END)
 FROM fulfillment.shopping_group_events ev
 JOIN fulfillment.shopping_group_items i ON i.group_id=ev.group_id AND i.request_id=ev.request_id
 JOIN shopping.requests r ON r.id=i.request_id
 JOIN shopping.quotes q ON q.request_id=r.id AND q.revision=r.accepted_quote_revision AND q.accepted_at IS NOT NULL
 JOIN shopping.hub_receipts h ON h.request_id=r.id
 JOIN shopping.confirmed_hub_purchases p ON p.request_id=r.id AND p.id=h.purchase_attempt_id
 LEFT JOIN fulfillment.shopping_group_proofs proof ON proof.group_id=i.group_id AND proof.request_id=r.id
 WHERE ev.id=target_event AND (
   (ev.action='confirm_delivery' AND i.state='delivered' AND proof.confirmed_at IS NOT NULL
     AND proof.confirmed_by=r.customer_person_id)
   OR (ev.action='receive_return' AND i.state='returned' AND ev.condition_note IS NOT NULL))
   AND q.product_minor::numeric+q.international_ship_minor+q.duties_fees_minor+q.local_delivery_minor
       BETWEEN 1 AND 9007199254740991;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION shopping.finance_custody_evidence(target_event bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION shopping.lock_hub_actor(subject uuid) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION shopping.lock_hub_actor(subject uuid) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION shopping.operator_purchase(subject uuid, target_request_id bigint) RETURNS TABLE(command_id uuid, status text, external_ref text, diagnostic_code text)
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    IF NOT shopping.has_grant(subject,'sourcing_manage') THEN
        RAISE EXCEPTION 'Shopping sourcing access denied' USING ERRCODE='42501';
    END IF;
    RETURN QUERY SELECT a.command_id,a.status,a.external_ref,a.diagnostic_code
      FROM shopping.purchase_attempts a WHERE a.request_id=target_request_id AND a.expected_revision IS NOT NULL
      ORDER BY a.id DESC LIMIT 1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION shopping.operator_purchase(subject uuid, target_request_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.operator_purchase(subject uuid, target_request_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION shopping.record_hub_receipt(subject uuid, target_request_id bigint, expected_revision bigint, note text DEFAULT ''::text) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION shopping.record_hub_receipt(subject uuid, target_request_id bigint, expected_revision bigint, note text) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.record_hub_receipt(subject uuid, target_request_id bigint, expected_revision bigint, note text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION shopping.record_purchase_outcome(subject uuid, target_request_id bigint, expected_revision bigint, target_command_id uuid, outcome text, ext_ref text DEFAULT NULL::text, diag text DEFAULT NULL::text) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor_id bigint;
    req shopping.requests;
    attempt shopping.purchase_attempts;
    event shopping.purchase_events;
    next_state text;
    clean_ref text := nullif(btrim(ext_ref),'');
    clean_diag text := nullif(btrim(diag),'');
BEGIN
    IF NOT shopping.has_grant(subject,'sourcing_manage') THEN
        RAISE EXCEPTION 'Shopping sourcing access denied' USING ERRCODE='42501';
    END IF;
    IF outcome IS NULL OR outcome NOT IN ('confirmed','failed','unknown')
       OR (outcome='confirmed' AND (clean_ref IS NULL OR char_length(clean_ref)>128))
       OR (outcome<>'confirmed' AND (clean_ref IS NOT NULL OR clean_diag IS NULL))
       OR (clean_diag IS NOT NULL AND char_length(clean_diag)>256) THEN
        RAISE EXCEPTION 'Valid purchase outcome evidence required' USING ERRCODE='22023';
    END IF;
    SELECT person_id INTO actor_id FROM identity.identity_links WHERE provider_subject=subject;
    SELECT * INTO req FROM shopping.requests WHERE id=target_request_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Shopping request missing' USING ERRCODE='PT409'; END IF;
    SELECT * INTO attempt FROM shopping.purchase_attempts
      WHERE command_id=target_command_id AND request_id=req.id FOR UPDATE;
    IF NOT FOUND OR attempt.expected_revision IS NULL THEN
        RAISE EXCEPTION 'Purchase intent required' USING ERRCODE='PT409';
    END IF;
    SELECT * INTO event FROM shopping.purchase_events WHERE attempt_id=attempt.id AND status=outcome;
    IF FOUND THEN
        IF event.from_revision=expected_revision AND event.recorded_by=actor_id
           AND event.external_ref IS NOT DISTINCT FROM clean_ref AND event.diagnostic_code IS NOT DISTINCT FROM clean_diag THEN
            RETURN event.to_revision;
        END IF;
        RAISE EXCEPTION 'Purchase outcome has different input' USING ERRCODE='PT409';
    END IF;
    IF req.revision IS DISTINCT FROM expected_revision
       OR NOT ((req.state='purchasing' AND attempt.status='pending')
             OR (req.state='purchase_unknown' AND attempt.status='unknown' AND outcome<>'unknown')) THEN
        RAISE EXCEPTION 'Purchase outcome cannot be recorded' USING ERRCODE='PT409';
    END IF;
    next_state := CASE outcome WHEN 'confirmed' THEN 'purchased' WHEN 'failed' THEN 'accepted' ELSE 'purchase_unknown' END;
    INSERT INTO shopping.purchase_events(attempt_id,status,from_revision,to_revision,external_ref,diagnostic_code,recorded_by)
    VALUES(attempt.id,outcome,req.revision,req.revision+1,clean_ref,clean_diag,actor_id);
    UPDATE shopping.purchase_attempts SET status=outcome,external_ref=clean_ref,diagnostic_code=clean_diag,
      updated_at=clock_timestamp() WHERE id=attempt.id;
    UPDATE shopping.requests SET state=next_state,
      purchase_ref=CASE WHEN outcome='confirmed' THEN clean_ref ELSE NULL END,
      revision=revision+1,updated_at=clock_timestamp() WHERE id=req.id;
    RETURN req.revision+1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION shopping.record_purchase_outcome(subject uuid, target_request_id bigint, expected_revision bigint, target_command_id uuid, outcome text, ext_ref text, diag text) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.record_purchase_outcome(subject uuid, target_request_id bigint, expected_revision bigint, target_command_id uuid, outcome text, ext_ref text, diag text) TO scope_runtime;
