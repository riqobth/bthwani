-- +goose Up
-- Execution is an Operator attestation against the accepted quote. No dispatch,
-- notification or financial operation is performed here.
ALTER TABLE logistics.service_requests
 DROP CONSTRAINT service_requests_status_check,
 DROP CONSTRAINT service_requests_check1,
 DROP CONSTRAINT service_requests_check3,
 ADD CONSTRAINT service_requests_status_check
  CHECK(status IN ('requested','quoted','accepted','in_progress','completed','cancelled')),
 ADD CONSTRAINT service_requests_acceptance_check
  CHECK((status IN ('accepted','in_progress','completed')) =
   (accepted_quote_revision IS NOT NULL AND accepted_at IS NOT NULL)
   AND ((accepted_quote_revision IS NULL) = (accepted_at IS NULL))),
 ADD CONSTRAINT service_requests_quote_check
  CHECK(status NOT IN ('quoted','accepted','in_progress','completed') OR quote_revision IS NOT NULL),
 ADD CONSTRAINT service_requests_accepted_quote_check
  CHECK(status NOT IN ('accepted','in_progress','completed') OR quote_revision=accepted_quote_revision),
 ADD CONSTRAINT service_requests_quote_fk
  FOREIGN KEY(id,quote_revision) REFERENCES logistics.service_quotes(request_id,revision),
 ADD CONSTRAINT service_requests_accepted_quote_fk
  FOREIGN KEY(id,accepted_quote_revision) REFERENCES logistics.service_quotes(request_id,revision);

CREATE TABLE logistics.service_execution_events (
 command_key uuid PRIMARY KEY CHECK(command_key<>'00000000-0000-0000-0000-000000000000'::uuid),
 request_id bigint NOT NULL REFERENCES logistics.service_requests(id),
 operator_person_id bigint NOT NULL REFERENCES identity.people(id),
 expected_revision bigint NOT NULL CHECK(expected_revision BETWEEN 1 AND 9007199254740990),
 resulting_revision bigint NOT NULL CHECK(resulting_revision=expected_revision+1),
 accepted_quote_revision bigint NOT NULL,
 action text NOT NULL CHECK(action IN ('start','complete')),
 occurred_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 FOREIGN KEY(request_id,accepted_quote_revision) REFERENCES logistics.service_quotes(request_id,revision),
 UNIQUE(request_id,action),
 UNIQUE(request_id,resulting_revision)
);
REVOKE ALL ON logistics.service_execution_events FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION logistics.reject_service_record_mutation() RETURNS trigger
LANGUAGE plpgsql SET search_path=pg_catalog AS $$
BEGIN
 RAISE EXCEPTION 'service commitment records are immutable' USING ERRCODE='55000';
END;
$$;
-- +goose StatementEnd
CREATE TRIGGER service_execution_immutable BEFORE UPDATE OR DELETE ON logistics.service_execution_events
 FOR EACH ROW EXECUTE FUNCTION logistics.reject_service_record_mutation();
CREATE TRIGGER service_quotes_immutable BEFORE UPDATE OR DELETE ON logistics.service_quotes
 FOR EACH ROW EXECUTE FUNCTION logistics.reject_service_record_mutation();
CREATE TRIGGER service_documents_immutable BEFORE UPDATE OR DELETE ON logistics.service_documents
 FOR EACH ROW EXECUTE FUNCTION logistics.reject_service_record_mutation();
CREATE TRIGGER service_policies_immutable BEFORE UPDATE OR DELETE ON logistics.service_policy_versions
 FOR EACH ROW EXECUTE FUNCTION logistics.reject_service_record_mutation();
REVOKE ALL ON FUNCTION logistics.reject_service_record_mutation() FROM PUBLIC,scope_runtime;

-- Serialize document insertion against quote acceptance. The upload authority
-- invalidates a quote in the same transaction when its documents change.
-- +goose StatementBegin
CREATE FUNCTION logistics.guard_service_document_insert() RETURNS trigger
LANGUAGE plpgsql SET search_path=pg_catalog AS $$
DECLARE request_status text;
BEGIN
 SELECT status INTO request_status FROM logistics.service_requests WHERE id=NEW.request_id FOR UPDATE;
 IF request_status IS NULL OR request_status NOT IN ('requested','quoted') THEN
  RAISE EXCEPTION 'service documents are closed' USING ERRCODE='55000';
 END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
CREATE TRIGGER service_document_open BEFORE INSERT ON logistics.service_documents
 FOR EACH ROW EXECUTE FUNCTION logistics.guard_service_document_insert();
REVOKE ALL ON FUNCTION logistics.guard_service_document_insert() FROM PUBLIC,scope_runtime;

-- Once accepted, the request snapshot can change only through a matching
-- execution event. This also protects historical quote and document pointers.
-- +goose StatementBegin
CREATE FUNCTION logistics.guard_accepted_service_request() RETURNS trigger
LANGUAGE plpgsql SET search_path=pg_catalog AS $$
DECLARE required_action text;
BEGIN
 IF OLD.status NOT IN ('accepted','in_progress','completed') THEN RETURN NEW; END IF;
 required_action:=CASE WHEN OLD.status='accepted' AND NEW.status='in_progress' THEN 'start'
  WHEN OLD.status='in_progress' AND NEW.status='completed' THEN 'complete' ELSE NULL END;
 IF required_action IS NULL OR NEW.revision<>OLD.revision+1 OR
    (to_jsonb(NEW)-ARRAY['status','revision','updated_at']) IS DISTINCT FROM
    (to_jsonb(OLD)-ARRAY['status','revision','updated_at']) OR
    NOT EXISTS(SELECT 1 FROM logistics.service_execution_events e
     WHERE e.request_id=OLD.id AND e.action=required_action
      AND e.expected_revision=OLD.revision AND e.resulting_revision=NEW.revision
      AND e.accepted_quote_revision=OLD.accepted_quote_revision AND e.occurred_at=NEW.updated_at) THEN
  RAISE EXCEPTION 'accepted service snapshot is immutable' USING ERRCODE='55000';
 END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
CREATE TRIGGER service_accepted_snapshot BEFORE UPDATE ON logistics.service_requests
 FOR EACH ROW EXECUTE FUNCTION logistics.guard_accepted_service_request();
REVOKE ALL ON FUNCTION logistics.guard_accepted_service_request() FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION logistics.service_request_json(r logistics.service_requests) RETURNS jsonb
LANGUAGE sql STABLE SET search_path=pg_catalog AS $$
 SELECT jsonb_build_object(
 'id',r.id,'customerPersonId',r.customer_person_id,'revision',r.revision,'status',r.status,
 'description',r.description,'pickupAddress',r.pickup_address,'pickupLatitude',r.pickup_latitude,
 'pickupLongitude',r.pickup_longitude,'dropoffAddress',r.dropoff_address,
 'dropoffLatitude',r.dropoff_latitude,'dropoffLongitude',r.dropoff_longitude,
 'policy',(SELECT logistics.service_policy_json(p) FROM logistics.service_policy_versions p
           WHERE p.code=r.policy_code AND p.revision=r.policy_revision),
 'documents',coalesce((SELECT jsonb_agg(jsonb_build_object('id',d.id,'kind',d.kind,'createdAt',d.created_at) ORDER BY d.kind)
  FROM (SELECT DISTINCT ON(kind) id,kind,created_at FROM logistics.service_documents
        WHERE request_id=r.id AND (r.quote_revision IS NULL OR id IN
         (SELECT unnest(q.document_ids) FROM logistics.service_quotes q
          WHERE q.request_id=r.id AND q.revision=r.quote_revision))
        ORDER BY kind,id DESC) d),'[]'::jsonb),
 'quote',(SELECT jsonb_build_object('revision',q.revision,'amountMinor',q.amount_minor,'currency',q.currency,
   'scope',q.scope,'expiresAt',q.expires_at,'createdAt',q.created_at)
  FROM logistics.service_quotes q WHERE q.request_id=r.id AND q.revision=r.quote_revision),
 'acceptedQuoteRevision',r.accepted_quote_revision,'acceptedAt',r.accepted_at,
 'executionStartedAt',(SELECT e.occurred_at FROM logistics.service_execution_events e
   WHERE e.request_id=r.id AND e.action='start'),
 'executionCompletedAt',(SELECT e.occurred_at FROM logistics.service_execution_events e
   WHERE e.request_id=r.id AND e.action='complete'),
 'createdAt',r.created_at,'updatedAt',r.updated_at);
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION logistics.accept_service_quote(subject uuid,target bigint,expected bigint) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; r logistics.service_requests; q logistics.service_quotes;
BEGIN
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 IF actor IS NULL THEN RETURN NULL; END IF;
 SELECT * INTO r FROM logistics.service_requests WHERE id=target AND customer_person_id=actor FOR UPDATE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 IF expected IS NULL OR expected<1 THEN RAISE EXCEPTION 'invalid quote revision' USING ERRCODE='22023'; END IF;
 IF r.status IN ('accepted','in_progress','completed') AND r.accepted_quote_revision=expected THEN
  RETURN logistics.service_request_json(r);
 END IF;
 SELECT * INTO q FROM logistics.service_quotes WHERE request_id=target AND revision=expected;
 IF r.status<>'quoted' OR r.revision<>expected OR r.quote_revision<>expected OR q.revision IS NULL
    OR q.expires_at<=clock_timestamp() THEN
  RAISE EXCEPTION 'service quote changed or expired' USING ERRCODE='40001';
 END IF;
 UPDATE logistics.service_requests SET status='accepted',accepted_quote_revision=expected,accepted_at=clock_timestamp(),
  revision=revision+1,updated_at=clock_timestamp() WHERE id=target RETURNING * INTO r;
 RETURN logistics.service_request_json(r);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION logistics.record_service_execution(subject uuid,target bigint,expected bigint,
 command_key uuid,action_value text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; r logistics.service_requests; e logistics.service_execution_events;
 next_status text;
BEGIN
 actor:=logistics.service_operator(subject);
 IF actor IS NULL THEN RAISE EXCEPTION 'operator required' USING ERRCODE='42501'; END IF;
 IF target IS NULL OR target<1 OR expected IS NULL OR expected NOT BETWEEN 1 AND 9007199254740990
    OR command_key IS NULL OR command_key='00000000-0000-0000-0000-000000000000'::uuid
    OR action_value IS NULL OR action_value NOT IN ('start','complete') THEN
  RAISE EXCEPTION 'invalid service execution command' USING ERRCODE='22023';
 END IF;
 -- One command identity is bound globally to its request, actor and intent.
 -- Lock it before the request so cross-request races cannot reuse the key.
 PERFORM pg_advisory_xact_lock(81094,hashtext(command_key::text));
 SELECT * INTO e FROM logistics.service_execution_events WHERE service_execution_events.command_key=record_service_execution.command_key;
 IF FOUND THEN
  IF (e.request_id,e.operator_person_id,e.expected_revision,e.action)
     IS DISTINCT FROM (target,actor,expected,action_value) THEN
   RAISE EXCEPTION 'execution command key reused' USING ERRCODE='23505';
  END IF;
  SELECT * INTO r FROM logistics.service_requests WHERE id=target FOR SHARE;
 ELSE
  SELECT * INTO r FROM logistics.service_requests WHERE id=target FOR UPDATE;
  IF NOT FOUND THEN RETURN NULL; END IF;
  IF r.revision<>expected OR (action_value='start' AND r.status<>'accepted')
     OR (action_value='complete' AND r.status<>'in_progress') THEN
   RAISE EXCEPTION 'service execution changed' USING ERRCODE='40001';
  END IF;
  next_status:=CASE action_value WHEN 'start' THEN 'in_progress' ELSE 'completed' END;
  INSERT INTO logistics.service_execution_events(command_key,request_id,operator_person_id,expected_revision,
   resulting_revision,accepted_quote_revision,action)
  VALUES(command_key,target,actor,expected,expected+1,r.accepted_quote_revision,action_value) RETURNING * INTO e;
  UPDATE logistics.service_requests SET status=next_status,revision=expected+1,updated_at=e.occurred_at
   WHERE id=target RETURNING * INTO r;
 END IF;
 RETURN jsonb_build_object('request',logistics.service_request_json(r),
  'event',jsonb_build_object('action',e.action,'revision',e.resulting_revision,
    'acceptedQuoteRevision',e.accepted_quote_revision,'occurredAt',e.occurred_at));
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.record_service_execution(uuid,bigint,bigint,uuid,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION logistics.record_service_execution(uuid,bigint,bigint,uuid,text) TO scope_runtime;

-- +goose Down
-- Forward recovery preserves execution evidence and accepted commitments.
