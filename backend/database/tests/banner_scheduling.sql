\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE a jsonb; id bigint; rev bigint; rejected boolean:=false; t timestamptz:=statement_timestamp();
BEGIN
 a:=content.operator_create_banner('جدولة اختبارية','','','browse','accent','published',0);
 id:=(a->>'id')::bigint;
 a:=content.schedule_operator_banner(id,1,t+interval '1 hour',t+interval '2 hours');
 rev:=(a->>'revision')::bigint;
 ASSERT rev=2;
 ASSERT NOT EXISTS(SELECT FROM jsonb_array_elements(content.list_published_banners()) b WHERE (b->>'id')::bigint=id);
 BEGIN
  PERFORM content.schedule_operator_banner(id,1,NULL,NULL);
 EXCEPTION WHEN serialization_failure THEN rejected:=true;
 END;
 ASSERT rejected;
 rejected:=false;
 BEGIN
  PERFORM content.schedule_operator_banner(id,rev,t,t);
 EXCEPTION WHEN invalid_parameter_value THEN rejected:=true;
 END;
 ASSERT rejected;
 a:=content.schedule_operator_banner(id,rev,t,t+interval '1 hour');
 rev:=(a->>'revision')::bigint;
 ASSERT EXISTS(SELECT FROM jsonb_array_elements(content.list_published_banners()) b WHERE (b->>'id')::bigint=id);
 a:=content.schedule_operator_banner(id,rev,NULL,t);
 rev:=(a->>'revision')::bigint;
 ASSERT NOT EXISTS(SELECT FROM jsonb_array_elements(content.list_published_banners()) b WHERE (b->>'id')::bigint=id);
 a:=content.schedule_operator_banner(id,rev,NULL,NULL);
 ASSERT a->'startsAt'='null'::jsonb AND a->'endsAt'='null'::jsonb;
 ASSERT EXISTS(SELECT FROM jsonb_array_elements(content.list_published_banners()) b WHERE (b->>'id')::bigint=id);
END;
$$;
ROLLBACK;
