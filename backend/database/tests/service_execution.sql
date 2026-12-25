\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (99701),(99702),(99703),(99704);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('99701000-0000-4000-8000-000000000001',99701),
 ('99702000-0000-4000-8000-000000000001',99702),
 ('99703000-0000-4000-8000-000000000001',99703),
 ('99704000-0000-4000-8000-000000000001',99704);
INSERT INTO operators.operators(id,person_id,state) VALUES (99703,99703,'active'),(99704,99704,'active');
DO $$
DECLARE
 customer uuid:='99701000-0000-4000-8000-000000000001';
 other uuid:='99702000-0000-4000-8000-000000000001';
 op uuid:='99703000-0000-4000-8000-000000000001';
 op2 uuid:='99704000-0000-4000-8000-000000000001';
 start_key uuid:=gen_random_uuid(); complete_key uuid:=gen_random_uuid();
 pdf bytea:=convert_to('%PDF-1.7 synthetic %%EOF','UTF8');
 expiry timestamptz:=clock_timestamp()+interval '1 hour';
 r jsonb; first jsonb; result jsonb; replay jsonb; initial_quote jsonb;
 target bigint; second bigint; expiring bigint; expiring_revision bigint; revision bigint;
 quote_revision bigint; prior_quote_revision bigint; doc_id bigint;
BEGIN
 ASSERT NOT has_table_privilege('scope_runtime','logistics.service_execution_events','SELECT,INSERT,UPDATE,DELETE'),
  'runtime cannot read or mutate execution events directly';
 ASSERT NOT has_function_privilege('scope_runtime','logistics.reject_service_record_mutation()','EXECUTE'),
  'runtime cannot execute internal trigger function';
 EXECUTE 'SET LOCAL ROLE scope_runtime';
 PERFORM logistics.save_service_policy(op,'execution_test',0,'خدمة اختبار',true,false,ARRAY['permit'],'عرض','إلغاء');
 r:=logistics.create_service_request(customer,gen_random_uuid(),'execution_test',1,'طلب أول',NULL,NULL,NULL,NULL,NULL,NULL);
 target:=(r->>'id')::bigint;
 r:=logistics.upload_service_document(customer,target,1,gen_random_uuid(),'permit',pdf);
 doc_id:=(r->'documents'->0->>'id')::bigint;
 r:=logistics.quote_service_request(op,target,2,gen_random_uuid(),100,'YER','نطاق',expiry);
 prior_quote_revision:=(r->>'revision')::bigint;
 r:=logistics.quote_service_request(op,target,prior_quote_revision,gen_random_uuid(),120,'YER','نطاق جديد',expiry);
 quote_revision:=(r->>'revision')::bigint;
 initial_quote:=r->'quote';
 -- Even an owner-side insert during quoting cannot change the quoted
 -- document projection. Roll the synthetic insert back after checking it.
 EXECUTE 'RESET ROLE';
 BEGIN
  INSERT INTO logistics.service_documents(request_id,upload_key,kind,request_revision,content)
   VALUES(target,gen_random_uuid(),'permit',quote_revision,pdf);
  ASSERT (SELECT logistics.service_request_json(s)->'documents'->0->>'id'
   FROM logistics.service_requests s WHERE s.id=target)=doc_id::text,'quote binds its original documents';
  RAISE EXCEPTION 'rollback synthetic insertion' USING ERRCODE='P0002';
 EXCEPTION WHEN no_data_found THEN NULL; END;
 EXECUTE 'SET LOCAL ROLE scope_runtime';
 BEGIN
  PERFORM logistics.record_service_execution(op,target,quote_revision,gen_random_uuid(),'start');
  ASSERT false,'unaccepted quote cannot start';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 r:=logistics.accept_service_quote(customer,target,quote_revision);
 revision:=(r->>'revision')::bigint;
 ASSERT r->>'status'='accepted' AND r->'executionStartedAt'='null'::jsonb
  AND r->'executionCompletedAt'='null'::jsonb,'acceptance does not start execution';
 r:=logistics.create_service_request(other,gen_random_uuid(),'execution_test',1,'طلب ثان',NULL,NULL,NULL,NULL,NULL,NULL);
 second:=(r->>'id')::bigint;
 r:=logistics.upload_service_document(other,second,1,gen_random_uuid(),'permit',pdf);
 r:=logistics.quote_service_request(op,second,2,gen_random_uuid(),100,'YER','نطاق ثان',expiry);
 r:=logistics.accept_service_quote(other,second,(r->>'revision')::bigint);
 BEGIN
  PERFORM logistics.record_service_execution(customer,target,revision,gen_random_uuid(),'start');
  ASSERT false,'customer cannot record execution';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN
  PERFORM logistics.record_service_execution(op,target,revision,gen_random_uuid(),'complete');
  ASSERT false,'completion cannot precede start';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 BEGIN
  PERFORM logistics.record_service_execution(op,target,revision,'00000000-0000-0000-0000-000000000000','start');
  ASSERT false,'nil command rejected';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 -- A failed transaction cannot leave either the event or the new status.
 BEGIN
  PERFORM logistics.record_service_execution(op,target,revision,start_key,'start');
  RAISE EXCEPTION 'rollback synthetic execution' USING ERRCODE='P0002';
 EXCEPTION WHEN no_data_found THEN NULL; END;
 ASSERT logistics.service_request_for_actor(customer,target,false)->>'status'='accepted',
  'rolled back execution leaves the request accepted';
 first:=logistics.record_service_execution(op,target,revision,start_key,'start');
 ASSERT first->'request'->>'status'='in_progress' AND (first->'event'->>'revision')::bigint=revision+1
  AND (first->'event'->>'acceptedQuoteRevision')::bigint=quote_revision,'start records accepted quote';
 ASSERT first->'request'->'quote'=initial_quote AND (first->'request'->'documents'->0->>'id')::bigint=doc_id,
  'start preserves accepted quote and document';
 ASSERT logistics.record_service_execution(op,target,revision,start_key,'start')=first,'identical start replays';
 BEGIN
  PERFORM logistics.record_service_execution(op2,target,revision,start_key,'start');
  ASSERT false,'another operator cannot replay the command';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 BEGIN
  PERFORM logistics.record_service_execution(op,second,revision,start_key,'start');
  ASSERT false,'another request cannot reuse the command';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 BEGIN
  PERFORM logistics.record_service_execution(op,target,revision+1,start_key,'start');
  ASSERT false,'changed revision cannot reuse the command';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 BEGIN
  PERFORM logistics.record_service_execution(op,target,revision,start_key,'complete');
  ASSERT false,'changed action cannot reuse the command';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 result:=logistics.record_service_execution(op,target,revision+1,complete_key,'complete');
 ASSERT result->'request'->>'status'='completed' AND (result->'event'->>'revision')::bigint=revision+2,
  'completion records a single transition';
 replay:=logistics.record_service_execution(op,target,revision,start_key,'start');
 ASSERT replay->'event'=first->'event' AND replay->'request'=result->'request',
  'old command returns original event with current request';
 ASSERT logistics.accept_service_quote(customer,target,quote_revision)=result->'request',
  'original acceptance replays after execution';
 ASSERT logistics.accept_service_quote(other,target,quote_revision) IS NULL,'other customer cannot replay acceptance';
 ASSERT logistics.service_request_for_actor(customer,target,false)=result->'request','owner reads progress';
 ASSERT logistics.service_request_for_actor(other,target,false) IS NULL,'other customer cannot read progress';
 ASSERT result->'request'->'quote'=initial_quote AND (result->'request'->>'acceptedQuoteRevision')::bigint=quote_revision
  AND logistics.read_service_document(customer,target,doc_id,false)=pdf,'completion preserves quote and private document';
 ASSERT NOT (result->'request' ? 'operatorPersonId') AND NOT (result->'event' ? 'commandId'),
  'customer projection omits operator and command identity';
 BEGIN
  PERFORM logistics.record_service_execution(op,target,revision+2,gen_random_uuid(),'complete');
  ASSERT false,'completion cannot be repeated under a new key';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 BEGIN
  PERFORM logistics.cancel_service_request(customer,target,revision+2);
  ASSERT false,'completed request cannot be cancelled';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 -- Expiry governs consent, while the accepted commitment remains executable.
 r:=logistics.create_service_request(customer,gen_random_uuid(),'execution_test',1,'طلب انتهاء العرض',NULL,NULL,NULL,NULL,NULL,NULL);
 expiring:=(r->>'id')::bigint;
 r:=logistics.upload_service_document(customer,expiring,1,gen_random_uuid(),'permit',pdf);
 expiry:=clock_timestamp()+interval '1 second';
 r:=logistics.quote_service_request(op,expiring,2,gen_random_uuid(),100,'YER','نطاق',expiry);
 r:=logistics.accept_service_quote(customer,expiring,(r->>'revision')::bigint);
 expiring_revision:=(r->>'revision')::bigint;
 PERFORM pg_sleep_until(expiry+interval '20 milliseconds');
 r:=logistics.record_service_execution(op,expiring,expiring_revision,gen_random_uuid(),'start');
 ASSERT r->'request'->>'status'='in_progress','accepted quote can start after its expiry';
 EXECUTE 'RESET ROLE';
 ASSERT (SELECT count(*) FROM logistics.service_execution_events WHERE request_id=target)=2,'two immutable events';
 ASSERT (SELECT count(*) FROM logistics.service_execution_events WHERE request_id=second)=0,'other request unchanged';
 BEGIN
  INSERT INTO logistics.service_documents(request_id,upload_key,kind,request_revision,content)
   VALUES(target,gen_random_uuid(),'permit',revision,pdf);
  ASSERT false,'accepted documents cannot be inserted';
 EXCEPTION WHEN SQLSTATE '55000' THEN NULL; END;
 BEGIN
  UPDATE logistics.service_execution_events SET action='complete' WHERE command_key=start_key;
  ASSERT false,'event updates rejected';
 EXCEPTION WHEN SQLSTATE '55000' THEN NULL; END;
 BEGIN
  DELETE FROM logistics.service_execution_events WHERE command_key=start_key;
  ASSERT false,'event deletion rejected';
 EXCEPTION WHEN SQLSTATE '55000' THEN NULL; END;
 BEGIN
  UPDATE logistics.service_quotes AS q SET amount_minor=101 WHERE q.request_id=target AND q.revision=quote_revision;
  ASSERT false,'accepted quote cannot change';
 EXCEPTION WHEN SQLSTATE '55000' THEN NULL; END;
 BEGIN
  DELETE FROM logistics.service_documents WHERE id=doc_id;
  ASSERT false,'accepted document cannot be deleted';
 EXCEPTION WHEN SQLSTATE '55000' THEN NULL; END;
 BEGIN
  UPDATE logistics.service_policy_versions SET name='تغيير' WHERE code='execution_test';
  ASSERT false,'accepted policy cannot change';
 EXCEPTION WHEN SQLSTATE '55000' THEN NULL; END;
 BEGIN
  UPDATE logistics.service_requests SET quote_revision=prior_quote_revision,accepted_quote_revision=prior_quote_revision
   WHERE id=target;
  ASSERT false,'accepted request cannot switch to a historical quote';
 EXCEPTION WHEN SQLSTATE '55000' THEN NULL; END;
 BEGIN
  UPDATE logistics.service_requests SET description='تغيير' WHERE id=target;
  ASSERT false,'accepted request description cannot change';
 EXCEPTION WHEN SQLSTATE '55000' THEN NULL; END;
 BEGIN
  UPDATE logistics.service_requests SET accepted_at=clock_timestamp() WHERE id=target;
  ASSERT false,'acceptance time cannot change';
 EXCEPTION WHEN SQLSTATE '55000' THEN NULL; END;
 BEGIN
  UPDATE logistics.service_requests AS s SET status='in_progress',revision=s.revision+1 WHERE s.id=target;
  ASSERT false,'an execution transition requires its matching event';
 EXCEPTION WHEN SQLSTATE '55000' THEN NULL; END;
 UPDATE operators.operators SET state='suspended' WHERE person_id=99703;
 EXECUTE 'SET LOCAL ROLE scope_runtime';
 BEGIN
  PERFORM logistics.record_service_execution(op,target,revision,start_key,'start');
  ASSERT false,'revoked operator cannot replay';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 EXECUTE 'RESET ROLE';
END;
$$;
ROLLBACK;
