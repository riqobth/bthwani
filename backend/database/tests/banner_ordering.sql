\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE a jsonb; b jsonb; c jsonb; result jsonb; stale boolean:=false; old_revision bigint;
BEGIN
 a:=content.operator_create_banner('لافتة أ','','','browse','accent','published',0);
 b:=content.operator_create_banner('لافتة ب','','','browse','accent','published',0);
 c:=content.operator_create_banner('لافتة ج','','','browse','accent','published',0);
 ASSERT (content.operator_list_banners()->0->>'id')::bigint=(c->>'id')::bigint;
 result:=content.move_operator_banner((a->>'id')::bigint,1,(b->>'id')::bigint,1,'up');
 ASSERT (result->0->>'id')::bigint=(c->>'id')::bigint;
 ASSERT (result->1->>'id')::bigint=(a->>'id')::bigint;
 ASSERT (result->2->>'id')::bigint=(b->>'id')::bigint;
 ASSERT (content.list_published_banners()->1->>'id')::bigint=(a->>'id')::bigint;
 ASSERT result->1->>'title'=a->>'title' AND result->1->>'status'='published';
 BEGIN
  PERFORM content.move_operator_banner((a->>'id')::bigint,1,(b->>'id')::bigint,1,'up');
 EXCEPTION WHEN serialization_failure THEN stale:=true;
 END;
 ASSERT stale;
 old_revision:=(result->1->>'revision')::bigint;
 result:=content.move_operator_banner((a->>'id')::bigint,old_revision,(result->2->>'id')::bigint,
  (result->2->>'revision')::bigint,'down');
 ASSERT (result->1->>'id')::bigint=(b->>'id')::bigint;
 ASSERT (result->2->>'id')::bigint=(a->>'id')::bigint;
 ASSERT (content.list_published_banners()->2->>'id')::bigint=(a->>'id')::bigint;
END;
$$;
ROLLBACK;
